import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'assets.dart' show isTeam;
import 'auth.dart';

/// The account's profile and preferences, synced through the key backend
/// (`watchy/docs/pi-auth-service.md` → Profile, avatar and preferences).
///
/// Synced (the server is the source of truth, last write wins): display name, avatar,
/// favourite team(s), time format and start view. The app keeps a copy in prefs for the first paint
/// and offline use: `favouriteTeam` (first of `favourite_teams`), `timeFormat`, `startView`.
/// Local to this device: theme, stream format, remote pairing, window, update state.
///
/// Sync runs on launch, on sign-in and when the app comes back to the foreground. A change is saved
/// here at once and sent to the server; one that can't reach the server stays pending and goes first
/// at the next sync. The first sync of an account on this device sends the favourite team picked
/// here before syncing existed, when the account has none yet.

const avatarIcons = ['hockey', 'trophy', 'star', 'lightning', 'fire', 'snowflake', 'rocket', 'crown', 'ghost', 'cat', 'dog', 'bird', 'smiley', 'popcorn', 'game-controller', 'heart'];
const displayNameMax = 40;

/// `{"kind":"letter"}`, `{"kind":"icon","icon"}` or `{"kind":"image","url"}`.
@immutable
class Avatar {
  final String kind;
  final String? icon, url;
  const Avatar.letter() : kind = 'letter', icon = null, url = null;
  const Avatar.icon(String this.icon) : kind = 'icon', url = null;
  const Avatar.image(String this.url) : kind = 'image', icon = null;

  static Avatar parse(Object? v) {
    if (v is Map) {
      final icon = v['icon'], url = v['url'];
      if (v['kind'] == 'icon' && icon is String && avatarIcons.contains(icon)) return Avatar.icon(icon);
      if (v['kind'] == 'image' && url is String && RegExp(r'^/api/me/avatar\?v=[0-9a-f]{16}$').hasMatch(url)) return Avatar.image(url);
    }
    return const Avatar.letter();
  }

  Map<String, Object> toJson() => {'kind': kind, if (icon != null) 'icon': icon!, if (url != null) 'url': url!};
  @override
  bool operator ==(Object other) => other is Avatar && other.kind == kind && other.icon == icon && other.url == url;
  @override
  int get hashCode => Object.hash(kind, icon, url);
}

@immutable
class Profile {
  final String? displayName;
  final Avatar avatar;
  const Profile({this.displayName, this.avatar = const Avatar.letter()});
  static Profile parse(Object? v) {
    final m = v is Map ? v : const {};
    final n = m['display_name'];
    return Profile(displayName: n is String && n.trim().isNotEmpty ? n : null, avatar: Avatar.parse(m['avatar']));
  }

  Map<String, Object?> toJson() => {'display_name': displayName, 'avatar': avatar.toJson()};
}

/// The name to show: the display name when set, else the username.
String shownName(Profile? p, String username) => p?.displayName ?? username;

/// The letter avatar: the first character of the shown name, upper-cased ("?" when empty).
String avatarLetter(String name) {
  final s = name.trim();
  return s.isEmpty ? '?' : String.fromCharCode(s.runes.first).toUpperCase();
}

/// Letter-avatar background, picked from the username like watchy-web `avatarTone` (white text is 4.5:1 on each).
const avatarTones = [0xFF0B6BC4, 0xFF7A3FC2, 0xFFB3261E, 0xFF0A7A5A, 0xFFA34A00, 0xFF3D5A80];
int avatarTone(String username) {
  var h = 0;
  for (final u in username.codeUnits) {
    h = (h * 31 + u) & 0xFFFFFFFF;
  }
  return avatarTones[h % avatarTones.length];
}

/// Cleans a display name like the server: control characters become spaces, whitespace folds, trimmed.
String cleanDisplayName(String v) => v.replaceAll(RegExp(r'[\u0000-\u001f\u007f-\u009f  ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

/// The time format the app shows (`time_format`): true for 24-hour. Read by `fmtTime`.
bool clock24 = false;

class AccountSync extends ChangeNotifier {
  static const favouriteKey = 'favouriteTeam', timeKey = 'timeFormat', startKey = 'startView';
  static const _profileKey = 'account.profile', _teamsKey = 'account.teams', _pendingKey = 'account.pending', _avatarKey = 'account.avatar', _migratedKey = 'account.migrated.';

  final SharedPreferences prefs;
  final String? Function() token;
  final String Function() username;
  final http.Client _http;
  Future<void>? _syncing;
  /// Bumped by sign-out: answers to calls started before it are dropped.
  int _epoch = 0;
  /// Bumped by each local change: a GET sent before it must not overwrite it.
  int _prefsGen = 0, _profileGen = 0;
  Uint8List? _image;
  String? _imageUrl;

  AccountSync({required this.prefs, required this.token, required this.username, http.Client? client}) : _http = client ?? http.Client() {
    clock24 = timeFormat == '24h';
    final a = _readJson(_avatarKey);
    if (a is Map && a['url'] is String && a['b64'] is String) {
      try { _image = base64Decode(a['b64'] as String); _imageUrl = a['url'] as String; } catch (_) {}
    }
  }

  // ---- what the app shows (the saved copy) ----

  Profile? get profile {
    final j = _readJson(_profileKey);
    return j == null ? null : Profile.parse(j);
  }

  /// The favourite team on this device's Home: the first of the account's `favourite_teams`.
  String? get favouriteTeam {
    final t = prefs.getString(favouriteKey);
    return isTeam(t) ? t : null;
  }

  String get timeFormat => prefs.getString(timeKey) == '24h' ? '24h' : '12h';

  /// `home`, `schedule` or `guide`; the app has no Schedule, so that opens Home.
  String get startView => switch (prefs.getString(startKey)) { 'guide' => 'guide', 'schedule' => 'schedule', _ => 'home' };

  /// The uploaded avatar's bytes, once fetched (null for letter and icon avatars).
  Uint8List? get avatarImage {
    final p = profile;
    return p != null && p.avatar.kind == 'image' && p.avatar.url == _imageUrl ? _image : null;
  }

  // ---- sync ----

  /// Sends pending changes, migrates once per account, then loads the profile and prefs.
  /// Never throws except [AuthException] (the token is no longer valid).
  Future<void> sync() => _syncing ??= _sync().whenComplete(() => _syncing = null);

  Future<void> _sync() async {
    if (token() == null) return;
    final e = _epoch;
    final pending = _pending();
    if (pending.isNotEmpty) {
      final r = await _send('PATCH', '/api/me/prefs', pending);
      if (e != _epoch) return;
      // 200: sent. 400: the server refuses them, so drop them and take its values. Else: try next time.
      if (r != null && (r.statusCode == 200 || r.statusCode == 400)) await _clearPending(pending);
    }
    final pg = _profileGen;
    final pr = await _send('GET', '/api/me/profile');
    if (e != _epoch) return;
    if (pr != null && pr.statusCode == 200 && pg == _profileGen) await _applyProfile(_json(pr), e);
    final g = _prefsGen;
    final r = await _send('GET', '/api/me/prefs');
    if (e != _epoch || r == null || r.statusCode != 200) return;
    var j = _json(r);
    final migrated = _migratedKey + username();
    if (prefs.getBool(migrated) != true) {
      final local = favouriteTeam, server = j?['favourite_teams'];
      if (local != null && server is List && server.isEmpty) {
        final m = await _send('PATCH', '/api/me/prefs', {'favourite_teams': [local]});
        if (e != _epoch || m == null || m.statusCode >= 500) return; // try again next time
        if (m.statusCode == 200) j = _json(m);
      }
      await prefs.setBool(migrated, true);
    }
    // Changes made while this sync ran win; changes still waiting go over the answer.
    if (g == _prefsGen) await _applyPrefs({...?j, ..._pending()});
  }

  /// Changes preferences (`favourite_teams`, `time_format`, `start_view`, …). Saved here at once, then
  /// sent to the account in the background ([lastSave]); offline, the change waits for the next sync.
  /// A change the server refuses is undone by the sync that follows.
  Future<void> setPrefs(Map<String, Object?> patch) async {
    _prefsGen++;
    await _applyPrefs(patch);
    await prefs.setString(_pendingKey, jsonEncode({..._pending(), ...patch}));
    lastSave = _push(patch);
  }

  /// The background save of the last [setPrefs]: null when it worked or waits for the next sync, else the error.
  Future<String?>? lastSave;

  Future<String?> _push(Map<String, Object?> patch) async {
    final e = _epoch, g = _prefsGen;
    http.Response? r;
    try {
      r = await _send('PATCH', '/api/me/prefs', patch);
    } on AuthException catch (x) {
      return x.message;
    }
    if (e != _epoch || r == null || r.statusCode >= 500) return null; // server away: sent at the next sync
    await _clearPending(patch);
    if (r.statusCode == 200) {
      // Later changes still waiting go over the answer; a later change applied since stays.
      if (g == _prefsGen) await _applyPrefs({...?_json(r), ..._pending()});
      return null;
    }
    try { await sync(); } on AuthException catch (_) {}
    return _error(r);
  }

  /// Picks a favourite team for this device's Home. The account's other favourites stay, after it;
  /// null clears them all.
  Future<void> setFavouriteTeam(String? team) {
    final others = [for (final t in _teams()) if (t != team) t];
    return setPrefs({'favourite_teams': team == null ? <String>[] : [team, ...others].take(12).toList()});
  }

  /// Display name (null or empty clears it) and/or a letter or icon avatar. Needs the server.
  Future<String?> updateProfile({String? displayName, bool setName = false, Avatar? avatar}) async {
    final body = <String, Object?>{
      if (setName) 'display_name': (displayName == null || cleanDisplayName(displayName).isEmpty) ? null : cleanDisplayName(displayName),
      if (avatar != null) 'avatar': avatar.toJson(),
    };
    return _profileChange(() => _send('PATCH', '/api/me/profile', body));
  }

  Future<String?> removeAvatarImage() => _profileChange(() => _send('DELETE', '/api/me/avatar'));

  Future<String?> _profileChange(Future<http.Response?> Function() call) async {
    final e = _epoch;
    _profileGen++;
    http.Response? r;
    try {
      r = await call();
    } on AuthException catch (x) {
      return x.message;
    }
    if (e != _epoch) return null;
    if (r == null) return "Can\u2019t reach the Watchy server. Try again when you\u2019re online.";
    if (r.statusCode != 200) return _error(r);
    await _applyProfile(_json(r), e);
    return null;
  }

  /// Sign-out: forgets this account's copy. Synced values go too, so the next account starts clean;
  /// they are on the server.
  Future<void> clear() async {
    _epoch++;
    _syncing = null;
    lastSave = null;
    final synced = prefs.getBool(_migratedKey + username()) == true;
    // A team picked here before the first sync is the account's too once picked through this class.
    final teamSet = prefs.containsKey(_teamsKey) || _pending().containsKey('favourite_teams');
    for (final k in [_profileKey, _teamsKey, _pendingKey, _avatarKey, if (synced || teamSet) favouriteKey, if (synced) ...[timeKey, startKey]]) {
      await prefs.remove(k);
    }
    _image = null;
    _imageUrl = null;
    clock24 = timeFormat == '24h';
    notifyListeners();
  }

  // ---- internals ----

  Future<void> _applyProfile(Map<String, dynamic>? j, int epoch) async {
    if (j == null || epoch != _epoch) return;
    final p = Profile.parse(j);
    await prefs.setString(_profileKey, jsonEncode(p.toJson()));
    if (p.avatar.kind == 'image' && p.avatar.url != _imageUrl) await _fetchImage(p.avatar.url!, epoch);
    if (p.avatar.kind != 'image' && _imageUrl != null) {
      _image = null;
      _imageUrl = null;
      await prefs.remove(_avatarKey);
    }
    notifyListeners();
  }

  Future<void> _fetchImage(String url, int epoch) async {
    http.Response? r;
    try {
      r = await _send('GET', url);
    } on AuthException {
      return;
    }
    if (epoch != _epoch || r == null || r.statusCode != 200 || r.bodyBytes.isEmpty) return;
    _image = r.bodyBytes;
    _imageUrl = url;
    await prefs.setString(_avatarKey, jsonEncode({'url': url, 'b64': base64Encode(r.bodyBytes)}));
  }

  /// Saves the copy of each key in [j]; a null value is the default (the copy is removed).
  Future<void> _applyPrefs(Map<String, dynamic>? j) async {
    if (j == null) return;
    if (j.containsKey('favourite_teams')) {
      final teams = j['favourite_teams'];
      // The whole list is kept (the website may know teams this app doesn't); Home gets the first known one.
      final list = teams is List ? [for (final t in teams) if (t is String && RegExp(r'^[A-Z]{2,4}$').hasMatch(t)) t] : <String>[];
      await prefs.setString(_teamsKey, jsonEncode(list));
      final first = list.where(isTeam).firstOrNull;
      first == null ? await prefs.remove(favouriteKey) : await prefs.setString(favouriteKey, first);
    }
    for (final (key, local, ok) in [('time_format', timeKey, const ['12h', '24h']), ('start_view', startKey, const ['home', 'schedule', 'guide'])]) {
      if (!j.containsKey(key)) continue;
      final v = j[key];
      ok.contains(v) ? await prefs.setString(local, v as String) : await prefs.remove(local);
    }
    clock24 = timeFormat == '24h';
    notifyListeners();
  }

  List<String> _teams() {
    final j = _readJson(_teamsKey);
    final list = j is List ? [for (final t in j) if (t is String) t] : <String>[];
    final f = favouriteTeam;
    if (f != null && !list.contains(f)) list.insert(0, f);
    return list;
  }

  Map<String, Object?> _pending() {
    final j = _readJson(_pendingKey);
    return j is Map ? j.cast<String, Object?>() : {};
  }

  /// Drops the pending keys that [sent] covered, unless they changed again since.
  Future<void> _clearPending(Map<String, Object?> sent) async {
    final p = _pending();
    for (final e in sent.entries) {
      if (p.containsKey(e.key) && jsonEncode(p[e.key]) == jsonEncode(e.value)) p.remove(e.key);
    }
    p.isEmpty ? await prefs.remove(_pendingKey) : await prefs.setString(_pendingKey, jsonEncode(p));
  }

  Object? _readJson(String key) {
    final s = prefs.getString(key);
    if (s == null) return null;
    try { return jsonDecode(s); } catch (_) { return null; }
  }

  /// One call with the device token. Null when the server can't be reached; 401 throws [AuthException].
  Future<http.Response?> _send(String method, String path, [Object? body]) async {
    final t = token();
    if (t == null) return null;
    final req = http.Request(method, Uri.parse('$authOrigin$path'))..headers['Authorization'] = 'Bearer $t';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    http.Response r;
    try {
      r = await (() async => http.Response.fromStream(await _http.send(req)))().timeout(const Duration(seconds: 20));
    } catch (_) {
      return null;
    }
    if (r.statusCode == 401) throw AuthException('Your session ended. Sign in again.');
    return r;
  }

  static Map<String, dynamic>? _json(http.Response r) {
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes, allowMalformed: true));
      return j is Map<String, dynamic> ? j : null;
    } catch (_) {
      return null;
    }
  }

  static String _error(http.Response r) {
    final e = _json(r)?['error'];
    return e is String && e.isNotEmpty ? e : 'Couldn’t save that (${r.statusCode}). Try again.';
  }
}
