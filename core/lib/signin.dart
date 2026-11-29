import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:passkeys/authenticator.dart';
import 'package:passkeys/types.dart';
import 'api.dart';
import 'auth.dart';

/// The OS side of passkey sign-in: the system passkey sheet on phones (Face ID, Touch ID,
/// fingerprint) and the browser handoff with PKCE everywhere else, and as the phone fallback.
class PasskeySignIn {
  final Api api;
  /// Tests pass a fake OS passkey sheet.
  PasskeySignIn(this.api, {PasskeyAuthenticator? authenticator}) : _authenticator = authenticator;

  final PasskeyAuthenticator? _authenticator;
  late final _passkeys = _authenticator ?? PasskeyAuthenticator();

  /// Signs in with a passkey. [onBrowser] runs when the browser handoff starts, so the screen can
  /// show "Waiting for your browser…". Throws [AuthCancelled] when the person cancels.
  /// Returns true when the person signed in with an old key.zuxi.me passkey and has no
  /// watchy.zuxi.me one yet (`passkey_upgrade`): the screen then offers a one-tap re-add.
  Future<bool> signIn({VoidCallback? onBrowser}) async {
    if (nativePasskeys()) {
      try {
        final r = await nativeSignIn();
        await api.signedInWith(r.info);
        return r.upgrade;
      } on _UseBrowser {
        // No passkey on this phone yet, or the app isn't tied to the account host: use the browser.
      }
    }
    onBrowser?.call();
    await api.signedInWith(await _handoff());
    return false;
  }

  /// The Cancel button. The screen ignores the flow's result from here on; a loopback server left
  /// waiting closes on its 5-minute timeout or when the next handoff starts.
  Future<void> cancel() async {
    if (nativePasskeys()) { try { await _passkeys.cancelCurrentAuthenticatorOperation(); } catch (_) {} }
  }

  /// watchy.zuxi.me passkeys first. When the OS finds none (or the app isn't tied to
  /// watchy.zuxi.me yet), asks again with `{"legacy": true}` for passkeys made on key.zuxi.me
  /// before the move (pi-auth-service.md → Moving to watchy.zuxi.me).
  @visibleForTesting
  Future<({StreamInfo info, bool upgrade})> nativeSignIn() async {
    String? first;
    try {
      return await _nativeWith(legacy: false, onRpId: (id) => first = id);
    } on _NoneFound {
      try {
        // A server before the move ignores `legacy` and sends the same RP ID: don't ask the OS twice.
        return await _nativeWith(legacy: true, skipRpId: first);
      } on _NoneFound {
        throw _UseBrowser();
      }
    }
  }

  Future<({StreamInfo info, bool upgrade})> _nativeWith({required bool legacy, void Function(String rpId)? onRpId, String? skipRpId}) async {
    final opts = await api.auth.passkeyOptions(legacy: legacy);
    final rpId = opts['rpId'] as String? ?? '';
    if (skipRpId != null && rpId == skipRpId) throw _NoneFound();
    onRpId?.call(rpId);
    final id = opts['challenge_id'] as String?;
    if (id == null) throw ApiException('Sign-in failed. Try again.');
    try {
      final r = await _passkeys.authenticate(AuthenticateRequestType.fromJson(opts, preferImmediatelyAvailableCredentials: false));
      return await api.auth.passkeyVerify(id, r.toJson());
    } on PasskeyAuthCancelledException {
      throw AuthCancelled();
    } on NoCredentialsAvailableException {
      throw _NoneFound();
    } on DomainNotAssociatedException {
      throw _NoneFound();
    } on DeviceNotSupportedException {
      throw _UseBrowser();
    } on PasskeyUnsupportedException {
      throw _UseBrowser();
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException("Couldn't use your passkey. Try again.");
    }
  }

  Future<StreamInfo> _handoff() async {
    final p = newPkce();
    // Linux and Windows: loopback redirect in the default browser. Elsewhere watchy://auth/callback
    // (ASWebAuthenticationSession on iOS and macOS, Custom Tabs on Android).
    final loopback = !kIsWeb && (Platform.isLinux || Platform.isWindows);
    final port = loopback ? await _freePort() : 0;
    final redirect = loopback ? 'http://127.0.0.1:$port/callback' : appRedirect;
    String result;
    try {
      result = await FlutterWebAuth2.authenticate(
        url: authorizeUrl(p, redirect).toString(),
        callbackUrlScheme: loopback ? 'http://127.0.0.1:$port' : 'watchy',
        options: const FlutterWebAuth2Options(useWebview: false, landingPageHtml: _landing),
      );
    } on PlatformException catch (e) {
      if (e.code == 'CANCELED' || e.code == 'CANCELLED') throw AuthCancelled();
      throw ApiException("Couldn't open your browser.");
    } catch (_) {
      throw ApiException("Couldn't open your browser.");
    }
    return api.auth.exchange(handoffCode(result, p.state), p.verifier, redirect);
  }

  /// "Use Face ID next time?" after a password sign-in on a phone, and the one-tap re-add after an
  /// old key.zuxi.me passkey: adds a passkey for this account (for the RP ID the server gives).
  Future<void> addPasskey() async {
    final token = api.token;
    if (token == null) throw AuthException('Signed out');
    final opts = await api.auth.passkeyRegisterOptions(token);
    final id = opts['challenge_id'] as String?;
    if (id == null) throw ApiException("That passkey couldn't be added. Try again.");
    try {
      final r = await _passkeys.register(RegisterRequestType.fromJson(opts));
      await api.auth.passkeyRegisterVerify(token, id, r.toJson());
    } on PasskeyAuthCancelledException {
      throw AuthCancelled();
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException("That passkey couldn't be added. Try again.");
    }
  }

  /// Whether this phone can make a passkey (Credential Manager / iOS 16+).
  Future<bool> canAddPasskey() async {
    if (!nativePasskeys() || api.token == null) return false;
    // ignore: deprecated_member_use
    try { return await _passkeys.canAuthenticate(); } catch (_) { return false; }
  }
}

class _UseBrowser implements Exception {}

/// The OS found no passkey for this RP ID (or the app isn't tied to its domain).
class _NoneFound implements Exception {}

Future<int> _freePort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = s.port;
  await s.close();
  return port;
}

const _landing = '<!doctype html><meta charset="utf-8"><title>Watchy</title>'
    '<body style="font-family:sans-serif;background:#0b0f16;color:#e8eef7;display:grid;place-items:center;height:100vh;margin:0">'
    '<p>You\'re signed in. You can close this tab and go back to Watchy.</p>';
