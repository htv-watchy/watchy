import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'account.dart';
import 'auth.dart';
import 'models.dart';
import 'remote_key.dart' show RemoteKeys;

export 'auth.dart' show ApiException, AuthException, AuthCancelled, PendingDevice;

/// Holds the signed-in state: the device token (OS secure store), the stream base, secret and
/// feed URLs (prefs). Never stores the password, except a v1 server's (no token) in the secure
/// store. No key is built into the app.
class Api {
  static const _token = 'device_token', _legacy = 'legacy_password';

  final SharedPreferences prefs;
  final Secrets secrets;
  final AuthClient auth;
  String? _tok, _pass;
  Api(this.prefs, {Secrets? secrets, AuthClient? auth}) : secrets = secrets ?? MemorySecrets(), auth = auth ?? AuthClient();

  /// The account's synced profile and preferences (display name, avatar, favourite team, …).
  late final AccountSync account = AccountSync(prefs: prefs, token: () => _tok, username: () => username, client: auth.client);

  /// Reads the secure store and moves a v1 plaintext password out of prefs.
  static Future<Api> load(SharedPreferences prefs, {Secrets? secrets, AuthClient? auth}) async {
    final api = Api(prefs, secrets: secrets ?? OsSecrets(), auth: auth);
    api._tok = await api.secrets.read(_token);
    api._pass = await api.secrets.read(_legacy);
    final v1 = prefs.getString('password');
    if (v1 != null) {
      if (api._tok == null) { api._pass = v1; await api.secrets.write(_legacy, v1); }
      await prefs.remove('password');
    }
    return api;
  }

  String get secret => prefs.getString('secret') ?? '';
  String get base => (prefs.getString('base') ?? '').replaceAll(RegExp(r'/+$'), '');
  String get username => prefs.getString('username') ?? '';
  String? get token => _tok;
  bool get signedIn => secret.isNotEmpty && base.isNotEmpty && (_tok != null || _pass != null);

  /// Revokes this device on the server (best effort) and forgets everything but the username.
  Future<void> signOut() async {
    await account.clear();
    final t = _tok;
    _tok = null;
    _pass = null;
    for (final k in ['secret', 'playlist', 'guide', 'password']) { await prefs.remove(k); }
    await secrets.delete(_token);
    await secrets.delete(_legacy);
    await secrets.delete(RemoteKeys.storeKey);
    if (t != null) await auth.signOut(t);
  }

  Future<void> _save(StreamInfo i, {String? password}) async {
    if (i.username.isNotEmpty) await prefs.setString('username', i.username);
    await prefs.setString('secret', i.secret);
    await prefs.setString('base', i.base);
    for (final (k, v) in [('playlist', i.playlist), ('guide', i.guide)]) {
      v == null ? await prefs.remove(k) : await prefs.setString(k, v);
    }
    if (i.token != null) {
      _tok = i.token;
      await secrets.write(_token, i.token!);
      _pass = null;
      await secrets.delete(_legacy);
    } else if (password != null) {
      // v1 server only: it has no tokens, so keep the password (secure store) to sign in again.
      _pass = password;
      await secrets.write(_legacy, password);
    }
  }

  /// TV sign-in approval needs this phone's device token; a v1 server has none.
  static const approveInBrowser = 'Approve this TV in your browser.';

  Future<PendingDevice> lookupDevice(String code) async {
    final t = _tok;
    if (t == null) throw ApiException(approveInBrowser);
    return auth.deviceLookup(t, code);
  }

  Future<void> approveDevice(String code, bool approve) async {
    final t = _tok;
    if (t == null) throw ApiException(approveInBrowser);
    return auth.deviceApprove(t, code, approve);
  }

  /// Saves the result of any sign-in (password, passkey, browser handoff).
  Future<void> signedInWith(StreamInfo i) => _save(i);

  /// Password fallback, with this device.
  Future<void> login(String user, String pass) async {
    final i = await auth.password(user, pass);
    await _save(i.username.isEmpty ? (base: i.base, secret: i.secret, username: user, token: i.token, playlist: i.playlist, guide: i.guide) : i, password: pass);
  }

  /// Re-checks the sign-in on launch and when the stream host refuses the key.
  /// AuthException: revoked, expired or removed (sign out). A saved v1 password is swapped for a
  /// token once, then deleted.
  Future<void> refresh() async {
    final t = _tok, p = _pass;
    if (t != null) return _save(await auth.refresh(t));
    if (p != null) return login(username, p);
    throw AuthException('Signed out');
  }

  Future<String> _get(String file, String? url) async {
    final uri = Uri.tryParse(url ?? '$base/$secret/$file');
    if (uri == null) throw ApiException('Access key not accepted');
    http.Response r;
    try {
      r = await http.get(uri).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ApiException("Can't reach the stream server");
    }
    if (r.statusCode == 401 || r.statusCode == 403 || r.statusCode == 404) {
      throw ApiException('Access key not accepted (${r.statusCode})');
    }
    if (r.statusCode >= 300) throw ApiException('Stream server error ${r.statusCode}');
    // The server sends no charset; the files are UTF-8 (" · " separators).
    return utf8.decode(r.bodyBytes, allowMalformed: true);
  }

  Future<String> _playlist() => _get('playlist.m3u', prefs.getString('playlist'));

  Future<List<Channel>> channels() async {
    try {
      return parseM3U(await _playlist());
    } on ApiException catch (e) {
      if (!e.badKey) rethrow;
      await refresh(); // key rotated on the server: refresh, retry once
      return parseM3U(await _playlist());
    }
  }
  /// Game descriptions from the key backend; empty without a device token or on any failure.
  Future<List<Preview>> previews() async {
    final t = _tok;
    return t == null ? const [] : auth.previews(t);
  }

  Future<List<Programme>> guide() async => parseXmltv(await _get('guide.xml', prefs.getString('guide')));
}

const _sep = ' · ';

List<Channel> parseM3U(String text) {
  final out = <Channel>[];
  final lines = text.split(RegExp(r'\r?\n'));
  final attrRe = RegExp(r'([\w-]+)="([^"]*)"');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (!line.startsWith('#EXTINF:')) continue;
    final attrs = {for (final m in attrRe.allMatches(line)) m[1]!: m[2]!};
    final title = line.replaceAll(RegExp(r'"[^"]*"'), '""').split(',').skip(1).join(',').trim();
    var url = '';
    for (var j = i + 1; j < lines.length; j++) {
      final l = lines[j].trim();
      if (l.isEmpty) continue;
      if (!l.startsWith('#')) url = l;
      break;
    }
    final id = attrs['tvg-id'];
    if (url.isEmpty || id == null || id.isEmpty) continue;
    var name = attrs['tvg-name'] ?? '';
    if (name.isEmpty) name = title.isNotEmpty ? title : id;
    final k = name.indexOf(_sep);
    final game = k == -1 ? name : name.substring(0, k);
    final teams = RegExp(r'^(\S+)\s+@\s+(\S+)$').firstMatch(game);
    out.add(Channel(id: id, name: name, game: game, provider: k == -1 ? 'Main feed' : name.substring(k + _sep.length), url: url, away: teams?[1], home: teams?[2]));
  }
  return out;
}

DateTime? parseXmltvTime(String v) {
  final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})?\s*([+-]\d{4})?$').firstMatch(v.trim());
  if (m == null) return null;
  final tz = m[7] ?? '+0000';
  final off = (tz[0] == '-' ? -1 : 1) * (int.parse(tz.substring(1, 3)) * 60 + int.parse(tz.substring(3, 5)));
  return DateTime.utc(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!), int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6] ?? '0'))
      .subtract(Duration(minutes: off))
      .toLocal();
}

String _unescape(String s) => s.replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"').replaceAll('&apos;', "'").replaceAll('&amp;', '&');

List<Programme> parseXmltv(String xml) {
  final out = <Programme>[];
  String? tag(String block, String name) {
    final m = RegExp('<$name[^>]*>([\\s\\S]*?)</$name>').firstMatch(block);
    return m == null ? null : _unescape(m[1]!.replaceAll(RegExp(r'\s+'), ' ').trim());
  }
  final soonRe = RegExp(r'\s*\(starting soon\)\s*$', caseSensitive: false);
  for (final m in RegExp(r'<programme\s+([^>]*)>([\s\S]*?)</programme>').allMatches(xml)) {
    final attrs = {for (final a in RegExp(r'([\w-]+)="([^"]*)"').allMatches(m[1]!)) a[1]!: a[2]!};
    final s = parseXmltvTime(attrs['start'] ?? ''), e = parseXmltvTime(attrs['stop'] ?? '');
    var t = tag(m[2]!, 'title');
    final c = attrs['channel'];
    if (c == null || t == null || t.isEmpty || s == null || e == null) continue;
    final soon = soonRe.hasMatch(t);
    if (soon) t = t.replaceAll(soonRe, '');
    out.add(Programme(c: c, s: s, e: e, t: t, d: tag(m[2]!, 'desc'), soon: soon));
  }
  return out;
}
