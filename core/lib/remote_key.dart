import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'auth.dart';
import 'remote_proto.dart';

/// The account's remote key (`GET /api/remote/key`), which proves on the LAN that two devices
/// belong to the same account. Kept in the OS secure store, never logged.
typedef RemoteKey = ({List<int> key, String keyId, String deviceId, DateTime fetchedAt});

/// Fetches, stores and refreshes the remote key: at launch ([get]), every 6 hours, and when a
/// handshake fails with `key_mismatch` (`get(force: true)`).
class RemoteKeys {
  static const storeKey = 'remote_key';
  static const refreshEvery = Duration(hours: 6);

  /// The device token (`wdt_…`), or null when signed out.
  final String? Function() token;
  final Secrets secrets;
  final http.Client _http;
  final DateTime Function() _now;
  RemoteKey? _key;
  String? _tag;
  Future<RemoteKey?>? _inFlight;
  bool _loaded = false;

  RemoteKeys({required this.token, required this.secrets, http.Client? client, DateTime Function()? now})
      : _http = client ?? http.Client(),
        _now = now ?? DateTime.now;

  RemoteKey? get current => _key;

  /// This account's mDNS `acct` tag, or null before the key is known.
  String? get tag => _tag;

  bool get stale => _key == null || _now().difference(_key!.fetchedAt) >= refreshEvery;

  /// The key: the stored one while fresh, else a new fetch. [force] always fetches.
  /// A failed fetch keeps a stored key; a 401 throws [AuthException] and forgets it.
  Future<RemoteKey?> get({bool force = false}) async {
    if (!_loaded) await _load();
    if (!force && !stale) return _key;
    return _inFlight ??= _refresh().whenComplete(() => _inFlight = null);
  }

  Future<RemoteKey?> _refresh() async {
    try {
      return await fetch();
    } on AuthException {
      await clear();
      rethrow;
    } on ApiException {
      return _key;
    }
  }

  /// One `GET /api/remote/key`, stored on success.
  Future<RemoteKey> fetch() async {
    final t = token();
    if (t == null) throw AuthException('Your session ended. Sign in again.');
    http.Response r;
    try {
      r = await _http.get(Uri.parse('$authOrigin/api/remote/key'), headers: {'Authorization': 'Bearer $t'}).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ApiException("Can't reach the Watchy server");
    }
    if (r.statusCode == 401) throw AuthException('Your session ended. Sign in again.');
    if (r.statusCode != 200) throw ApiException('Remote key failed (${r.statusCode})');
    final k = _parse(parseJsonObject(utf8.decode(r.bodyBytes, allowMalformed: true)), _now());
    if (k == null) throw ApiException('Remote key failed');
    _set(k);
    await secrets.write(storeKey, jsonEncode(_toJson(k)));
    return k;
  }

  /// Forgets the key (sign-out).
  Future<void> clear() async {
    _key = null;
    _tag = null;
    _loaded = true;
    await secrets.delete(storeKey);
  }

  Future<void> _load() async {
    _loaded = true;
    final raw = await secrets.read(storeKey);
    final j = parseJsonObject(raw);
    final at = j?['at'];
    final k = _parse(j, at is int ? DateTime.fromMillisecondsSinceEpoch(at) : DateTime(0));
    if (k != null) _set(k);
  }

  void _set(RemoteKey k) {
    _key = k;
    _tag = accountTag(k.key);
  }

  static RemoteKey? _parse(Map<String, dynamic>? j, DateTime at) {
    final key = j?['key'], kid = j?['key_id'], dev = j?['device_id'];
    if (key is! String || kid is! String || dev is! String || kid.isEmpty || dev.isEmpty) return null;
    try {
      final bytes = b64uDecode(key);
      if (bytes.length != 32) return null;
      return (key: bytes, keyId: kid, deviceId: dev, fetchedAt: at);
    } catch (_) {
      return null;
    }
  }

  static Map<String, Object> _toJson(RemoteKey k) =>
      {'key': b64u(k.key), 'key_id': k.keyId, 'device_id': k.deviceId, 'at': k.fetchedAt.millisecondsSinceEpoch};
}
