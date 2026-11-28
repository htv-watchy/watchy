import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'updater.dart' show appVersion;

/// Sign-in v2 on the key backend (`watchy/docs/pi-auth-service.md`).
/// `AUTH_ORIGIN` (default https://key.zuxi.me) serves every route; a build that only sets the
/// v1 `AUTH_URL` gets that URL's origin. `AUTH_URL` stays the v1 `/auth/key` call, used only
/// when the server has no v2 routes yet.
const _originDefine = String.fromEnvironment('AUTH_ORIGIN');
const _urlDefine = String.fromEnvironment('AUTH_URL');
final authOrigin = (_originDefine.isNotEmpty ? _originDefine : _urlDefine.isNotEmpty ? Uri.parse(_urlDefine).origin : 'https://key.zuxi.me').replaceAll(RegExp(r'/+$'), '');
final legacyAuthUrl = _urlDefine.isNotEmpty ? _urlDefine : '$authOrigin/auth/key';

/// The custom-scheme redirect registered on macOS, iOS and Android.
const appRedirect = 'watchy://auth/callback';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  bool get badKey => message.startsWith('Access key');
  @override
  String toString() => message;
}

/// The account or device token is no longer valid: sign out.
class AuthException extends ApiException {
  AuthException(super.message);
}

/// The person cancelled (system passkey sheet, browser, Cancel button). Not an error to show.
class AuthCancelled extends ApiException {
  AuthCancelled() : super('Cancelled');
}

/// The server has no v2 route (404/405): fall back to the v1 call.
class _NoV2 implements Exception {}

/// What a successful sign-in or refresh hands back.
typedef StreamInfo = ({String base, String secret, String username, String? token, String? playlist, String? guide});

StreamInfo parseStreamInfo(Map<String, dynamic> j) {
  final feeds = j['feeds'] is Map ? j['feeds'] as Map : const {};
  final secret = (j['secret'] as String? ?? '').replaceAll(RegExp(r'^/+|/+$'), '');
  final base = (j['base'] as String? ?? '').replaceAll(RegExp(r'/+$'), '');
  if (secret.isEmpty || base.isEmpty) throw ApiException('Server did not return a key');
  return (base: base, secret: secret, username: j['username'] as String? ?? '', token: j['token'] as String?, playlist: feeds['playlist'] as String?, guide: feeds['guide'] as String?);
}

/// `platform` in the device object.
String devicePlatform() {
  if (kIsWeb) return 'web';
  if (Platform.isIOS) return 'ios';
  if (Platform.isAndroid) return 'android';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isWindows) return 'windows';
  return 'linux';
}

/// Phones use the OS passkey sheet (Face ID, fingerprint); everything else uses the browser handoff.
/// iOS passkeys need iOS 16 (the app still installs on iOS 15, which uses the browser).
bool nativePasskeys() {
  if (kIsWeb) return false;
  if (Platform.isAndroid) return true;
  if (!Platform.isIOS) return false;
  final major = int.tryParse(RegExp(r'(\d+)').firstMatch(Platform.operatingSystemVersion)?[1] ?? '');
  return major != null && major >= 16;
}

String deviceName() {
  const names = {'ios': 'iPhone', 'android': 'Android phone', 'macos': 'Mac', 'windows': 'Windows PC', 'linux': 'Linux PC'};
  final p = devicePlatform();
  var host = '';
  try { if (!kIsWeb && !nativePasskeys()) host = Platform.localHostname.replaceAll(RegExp(r'\.local$'), ''); } catch (_) {}
  return host.isEmpty ? 'Watchy on ${names[p] ?? p}' : 'Watchy on $host';
}

Map<String, Object> deviceInfo() => {'kind': 'app', 'name': deviceName(), 'platform': devicePlatform(), 'version': appVersion};

/// PKCE (RFC 7636): a 64-char verifier, its S256 challenge and a random state.
typedef Pkce = ({String verifier, String challenge, String state});

String _rand(int bytes, Random r) => base64Url.encode(List<int>.generate(bytes, (_) => r.nextInt(256))).replaceAll('=', '');

Pkce newPkce([Random? random]) {
  final r = random ?? Random.secure();
  final verifier = _rand(48, r);
  return (verifier: verifier, challenge: pkceChallenge(verifier), state: _rand(24, r));
}

String pkceChallenge(String verifier) => base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');

Uri authorizeUrl(Pkce p, String redirectUri) => Uri.parse('$authOrigin/authorize').replace(queryParameters: {
      'redirect_uri': redirectUri,
      'code_challenge': p.challenge,
      'code_challenge_method': 'S256',
      'state': p.state,
      'device_name': deviceName(),
      'platform': devicePlatform(),
    });

/// Reads the handoff result `<redirect>?code=…&state=…` (or `error=…`). Returns the code.
String handoffCode(String result, String state) {
  final q = Uri.parse(result).queryParameters;
  if (q['state'] != state) throw ApiException('Sign-in failed. Try again.');
  if (q['error'] == 'access_denied') throw AuthCancelled();
  final code = q['code'];
  if (q['error'] != null || code == null || code.isEmpty) throw ApiException('Sign-in failed. Try again.');
  return code;
}

/// The OS secure store (Keychain, Android Keystore, Windows Credential Manager, libsecret).
/// Tests use [MemorySecrets].
abstract class Secrets {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class OsSecrets implements Secrets {
  // macOS: the legacy keychain needs no Keychain Sharing entitlement (the app isn't sandboxed).
  final _s = const FlutterSecureStorage(mOptions: MacOsOptions(usesDataProtectionKeychain: false));
  @override
  Future<String?> read(String key) async { try { return await _s.read(key: key); } catch (_) { return null; } }
  @override
  // A Linux desktop without a keyring can't store it: the session then lasts until the app quits.
  Future<void> write(String key, String value) async { try { await _s.write(key: key, value: value); } catch (_) {} }
  @override
  Future<void> delete(String key) async { try { await _s.delete(key: key); } catch (_) {} }
}

class MemorySecrets implements Secrets {
  final Map<String, String> values;
  MemorySecrets([Map<String, String>? v]) : values = v ?? {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// HTTP calls to the key backend. Never logs bodies, tokens or the secret.
class AuthClient {
  final http.Client _http;
  AuthClient([http.Client? client]) : _http = client ?? http.Client();

  Future<Map<String, dynamic>> _post(String path, Map<String, Object?> body, {String? token, bool v2 = true}) async {
    http.Response r;
    try {
      r = await _http
          .post(Uri.parse(path.startsWith('http') ? path : '$authOrigin$path'),
              headers: {'Content-Type': 'application/json', if (token != null) 'Authorization': 'Bearer $token'}, body: jsonEncode(body))
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ApiException("Can't reach the Watchy server");
    }
    Map<String, dynamic>? j;
    try { j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>; } catch (_) {}
    final err = j?['error'] is String ? j!['error'] as String : null;
    if (v2 && (r.statusCode == 404 || r.statusCode == 405)) throw _NoV2();
    if (r.statusCode == 401) throw AuthException(err ?? 'Invalid username or password.');
    if (r.statusCode == 204) return const {};
    if (r.statusCode != 200) throw ApiException(err == 'invalid_grant' ? 'That sign-in link expired. Try again.' : err ?? 'Sign-in failed (${r.statusCode})');
    return j ?? const {};
  }

  /// Password sign-in with a device: the app success body (with a token).
  /// On a server without v2 routes, falls back to the v1 call (no token).
  Future<StreamInfo> password(String user, String pass) async {
    try {
      return parseStreamInfo(await _post('/api/password', {'username': user, 'password': pass, 'device': deviceInfo()}));
    } on _NoV2 {
      final j = await _post(legacyAuthUrl, {'username': user, 'password': pass}, v2: false);
      return parseStreamInfo({...j, 'base': j['base'] ?? legacyAuthUrl.split('/auth/').first, 'username': user});
    }
  }

  Future<StreamInfo> exchange(String code, String verifier, String redirectUri) async {
    try {
      return parseStreamInfo(await _post('/api/token', {'grant_type': 'authorization_code', 'code': code, 'code_verifier': verifier, 'redirect_uri': redirectUri, 'device': deviceInfo()}));
    } on _NoV2 {
      throw ApiException('Passkeys need a newer Watchy server.');
    }
  }

  Future<StreamInfo> refresh(String token) async {
    try {
      return parseStreamInfo(await _post('/api/refresh', {'device': deviceInfo()}, token: token));
    } on _NoV2 {
      throw ApiException("Can't reach the Watchy server");
    }
  }

  Future<void> signOut(String token) async {
    try { await _post('/api/signout', const {}, token: token); } catch (_) {}
  }

  /// Native passkeys (phone): options for the OS sheet, then verify its result.
  Future<Map<String, dynamic>> passkeyOptions() async {
    try {
      return await _post('/api/passkey/native/options', const {});
    } on _NoV2 {
      throw ApiException('Passkeys need a newer Watchy server.');
    }
  }

  Future<StreamInfo> passkeyVerify(String challengeId, Map<String, dynamic> credential) async {
    try {
      return parseStreamInfo(await _post('/api/passkey/native/verify', {'challenge_id': challengeId, 'credential': credential, 'device': deviceInfo()}));
    } on _NoV2 {
      throw ApiException('Passkeys need a newer Watchy server.');
    }
  }

  Future<Map<String, dynamic>> passkeyRegisterOptions(String token) async {
    try {
      return await _post('/api/passkey/native/register/options', const {}, token: token);
    } on _NoV2 {
      throw ApiException('Passkeys need a newer Watchy server.');
    }
  }

  Future<void> passkeyRegisterVerify(String token, String challengeId, Map<String, dynamic> credential) async {
    try {
      await _post('/api/passkey/native/register/verify', {'challenge_id': challengeId, 'credential': credential}, token: token);
    } on _NoV2 {
      throw ApiException('Passkeys need a newer Watchy server.');
    }
  }
}
