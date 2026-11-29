import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// Wire helpers for the remote control contract (`watchy/docs/remote-control.md`):
/// base64url, the HMACs of the LAN handshake, the account tag and the signed frames of the
/// direct path. Pure functions, no I/O. Never log a key or a session key.

const remoteServiceType = '_watchy._tcp';
const remoteDefaultPort = 47800;
const _ctx = 'watchy-remote-v1|';

/// base64url without padding (what every side sends).
String b64u(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

/// Reads base64url with or without padding.
Uint8List b64uDecode(String s) => base64Url.decode(base64Url.normalize(s));

List<int> hmacBytes(List<int> key, String msg) => Hmac(sha256, key).convert(utf8.encode(msg)).bytes;
String hmacB64(List<int> key, String msg) => b64u(hmacBytes(key, msg));

/// `first 8 bytes of HMAC-SHA256(remote key, "watchy-acct") as hex`: the mDNS `acct` TXT value.
String accountTag(List<int> key) =>
    hmacBytes(key, 'watchy-acct').take(8).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// 16 random bytes, base64url.
String newNonce([Random? random]) {
  final r = random ?? Random.secure();
  return b64u(List<int>.generate(16, (_) => r.nextInt(256)));
}

/// `M1`, sent by the controller in `auth`.
String controllerMac(List<int> key, String nr, String nc, String receiverId) => hmacB64(key, '${_ctx}controller|$nr|$nc|$receiverId');

/// `M2`, sent by the receiver in `auth_ok`.
String receiverMac(List<int> key, String nr, String nc, String controllerId) => hmacB64(key, '${_ctx}receiver|$nr|$nc|$controllerId');

/// `S`: the per-connection key. Used as the raw 32 HMAC bytes (not its base64url text).
List<int> sessionKey(List<int> key, String nr, String nc) => hmacBytes(key, '${_ctx}session|$nr|$nc');

/// Constant-time compare of two MAC strings.
bool macEquals(String a, String b) {
  if (a.length != b.length) return false;
  var d = 0;
  for (var i = 0; i < a.length; i++) {
    d |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return d == 0;
}

/// A socket closed (or to close) with a contract code, e.g. 4401 `bad_mac`.
class RemoteClosed implements Exception {
  final int code;
  final String reason;
  const RemoteClosed(this.code, this.reason);
  @override
  String toString() => 'RemoteClosed($code, $reason)';
}

/// Signs and checks the frames of the direct path after the handshake: `<mac>.<json>`, where
/// `mac = base64url(HMAC(S, json))` and the JSON carries a `seq` that starts at 1 and
/// increases per direction.
class FrameCodec {
  final List<int> _s;
  int _out = 0, _in = 0;
  FrameCodec(this._s);

  String encode(Map<String, dynamic> msg) {
    final j = jsonEncode({...msg, 'seq': ++_out});
    return '${hmacB64(_s, j)}.$j';
  }

  /// The message, or throws [RemoteClosed] (4401 `bad_mac` / `replay`).
  Map<String, dynamic> decode(String frame) {
    const bad = RemoteClosed(4401, 'bad_mac');
    final i = frame.indexOf('.');
    if (i <= 0) throw bad;
    final j = frame.substring(i + 1);
    if (!macEquals(frame.substring(0, i), hmacB64(_s, j))) throw bad;
    Object? m;
    try { m = jsonDecode(j); } catch (_) { throw bad; }
    if (m is! Map<String, dynamic>) throw bad;
    final seq = m['seq'];
    if (seq is! int || seq <= _in) throw const RemoteClosed(4401, 'replay');
    _in = seq;
    return m;
  }
}

/// A short random command id.
String newCommandId([Random? random]) {
  final r = random ?? Random.secure();
  return b64u(List<int>.generate(6, (_) => r.nextInt(256)));
}

/// Parses a JSON text frame into an object, or null.
Map<String, dynamic>? parseJsonObject(Object? data) {
  if (data is! String) return null;
  try {
    final m = jsonDecode(data);
    return m is Map<String, dynamic> ? m : null;
  } catch (_) {
    return null;
  }
}
