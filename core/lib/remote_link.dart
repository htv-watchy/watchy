import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'auth.dart' show authOrigin;
import 'remote_key.dart';
import 'remote_proto.dart';

/// The two paths to a receiver (`watchy/docs/remote-control.md` → Choosing the path).
enum RemotePath { direct, relay }

/// One open path to one receiver. Carries the app messages (`state`, `ack`, commands) the
/// same way whatever the path.
abstract class RemoteLink {
  RemotePath get path;

  /// App messages from the receiver.
  Stream<Map<String, dynamic>> get messages;

  /// Completes when the link can no longer carry messages.
  Future<void> get done;

  /// Sends one app message. Returns false when the link is closed.
  bool send(Map<String, dynamic> msg);

  Future<void> close();
}

/// The receiver's key differs from ours (`key_mismatch`): refetch the key once, then retry.
class KeyMismatch implements Exception {
  const KeyMismatch();
}

/// The direct handshake failed (timeout, `bad_mac`, wrong device, closed).
class HandshakeFailed implements Exception {
  final String reason;
  const HandshakeFailed(this.reason);
  @override
  String toString() => 'HandshakeFailed($reason)';
}

/// Direct LAN link: `ws://<host>:<port>/remote`, the hello/auth/auth_ok handshake, then
/// signed frames ([FrameCodec]).
class DirectLink implements RemoteLink {
  static const handshakeTimeout = Duration(milliseconds: 1500);

  final WebSocket _ws;
  final _msgs = StreamController<Map<String, dynamic>>.broadcast();
  final _done = Completer<void>();
  final _hs = <String>[];
  Completer<void>? _hsWake;
  FrameCodec? _codec;

  DirectLink._(this._ws) {
    _ws.pingInterval = const Duration(seconds: 20);
    _ws.listen(_onData, onDone: _finish, onError: (_) => _finish(), cancelOnError: true);
  }

  @override
  RemotePath get path => RemotePath.direct;
  @override
  Stream<Map<String, dynamic>> get messages => _msgs.stream;
  @override
  Future<void> get done => _done.future;

  /// Connects and runs the controller side of the handshake within [timeout] (1.5 s).
  /// Throws [KeyMismatch] or [HandshakeFailed].
  static Future<DirectLink> connect({
    required String host,
    required int port,
    required RemoteKey key,
    String? receiverId,
    String? name,
    Duration timeout = handshakeTimeout,
    Random? random,
  }) async {
    final sw = Stopwatch()..start();
    final url = Uri(scheme: 'ws', host: host, port: port, path: '/remote').toString();
    WebSocket ws;
    try {
      ws = await WebSocket.connect(url, customClient: HttpClient()..connectionTimeout = timeout).timeout(timeout);
    } catch (_) {
      throw const HandshakeFailed('connect');
    }
    final link = DirectLink._(ws);
    try {
      final left = timeout - sw.elapsed;
      await link._handshake(key, receiverId, random, name).timeout(left.isNegative ? Duration.zero : left);
      return link;
    } on TimeoutException {
      await link.close();
      throw const HandshakeFailed('timeout');
    } catch (_) {
      await link.close();
      rethrow;
    }
  }

  Future<void> _handshake(RemoteKey key, String? receiverId, Random? random, [String? name]) async {
    final hello = await _next();
    final nr = hello['nonce'], r = hello['device_id'];
    if (hello['type'] != 'hello' || hello['v'] != 1 || nr is! String || r is! String) throw const HandshakeFailed('bad_hello');
    if (receiverId != null && r != receiverId) throw const HandshakeFailed('wrong_device');
    if (hello['key_id'] != key.keyId) throw const KeyMismatch();
    final nc = newNonce(random);
    _ws.add(jsonEncode({'type': 'auth', 'device_id': key.deviceId, 'key_id': key.keyId, 'nonce': nc, 'mac': controllerMac(key.key, nr, nc, r),
      // Optional: the receiver shows it in its "Connected to <name>" toast.
      if (name != null && name.isNotEmpty) 'name': name,
    }));
    final ok = await _next();
    final m2 = ok['mac'];
    if (ok['type'] != 'auth_ok' || m2 is! String || !macEquals(m2, receiverMac(key.key, nr, nc, key.deviceId))) {
      throw const HandshakeFailed('bad_mac');
    }
    _codec = FrameCodec(sessionKey(key.key, nr, nc));
    // Frames that arrived with auth_ok are signed already.
    while (_hs.isNotEmpty) {
      _onFrame(_hs.removeAt(0));
    }
  }

  /// The next handshake message (unsigned JSON).
  Future<Map<String, dynamic>> _next() async {
    while (_hs.isEmpty) {
      if (_done.isCompleted) {
        final reason = _ws.closeReason ?? '';
        if (_ws.closeCode == 4401 && reason == 'key_mismatch') throw const KeyMismatch();
        throw HandshakeFailed(reason.isEmpty ? 'closed' : reason);
      }
      await (_hsWake = Completer<void>()).future;
    }
    final m = parseJsonObject(_hs.removeAt(0));
    if (m == null) throw const HandshakeFailed('bad_hello');
    return m;
  }

  void _wake() {
    final w = _hsWake;
    _hsWake = null;
    if (w != null && !w.isCompleted) w.complete();
  }

  void _onData(Object? data) {
    if (data is! String || _msgs.isClosed) return;
    if (_codec == null) {
      _hs.add(data);
      _wake();
    } else {
      _onFrame(data);
    }
  }

  void _onFrame(String frame) {
    if (_msgs.isClosed) return;
    try {
      _msgs.add(_codec!.decode(frame));
    } on RemoteClosed catch (e) {
      _ws.close(e.code, e.reason);
      _finish();
    }
  }

  void _finish() {
    if (!_done.isCompleted) _done.complete();
    _wake();
  }

  @override
  bool send(Map<String, dynamic> msg) {
    final c = _codec;
    if (c == null || _done.isCompleted) return false;
    _ws.add(c.encode(msg));
    return true;
  }

  @override
  Future<void> close() async {
    _finish();
    try { await _ws.close(1000).timeout(const Duration(seconds: 1)); } catch (_) {}
    await _msgs.close();
  }
}

/// A receiver as the relay's `presence` lists it.
typedef RelayReceiver = ({String deviceId, String name, String kind, String? platform, List<String> lanAddrs, int? lanPort});

/// Why the relay socket is down.
enum RelayDown { connecting, network, signedOut, replaced, stopped }

/// The relay (`wss://watchy.zuxi.me/api/remote/ws`), joined as a controller. One socket for the
/// device; [linkTo] gives the per-receiver view. Reconnects with backoff unless the token is
/// refused (4401: [onSignedOut]) or another socket of this device replaced it (4409).
class RelayClient {
  final String? Function() token;
  final String name;
  final Uri url;
  final void Function(String reason)? onSignedOut;
  final Duration Function(int attempt) backoff;

  WebSocket? _ws;
  Timer? _retry, _joinTimer;
  int _attempt = 0;
  bool _stopped = true, _ready = false;
  RelayDown _down = RelayDown.stopped;
  String? _deviceId;
  List<RelayReceiver> _receivers = const [];
  final _presence = StreamController<List<RelayReceiver>>.broadcast();
  final _incoming = StreamController<({String from, Map<String, dynamic> msg})>.broadcast();
  final _offline = StreamController<String>.broadcast();
  final _status = StreamController<bool>.broadcast();

  RelayClient({required this.token, required this.name, Uri? url, this.onSignedOut, Duration Function(int attempt)? backoff})
      : url = url ?? relayUrl(),
        backoff = backoff ?? _backoff;

  static Duration _backoff(int attempt) => Duration(seconds: min(30, 1 << min(attempt, 5)));

  /// `wss://<auth origin>/api/remote/ws` (`ws://` for an http origin, as in tests).
  static Uri relayUrl([String? origin]) {
    final o = Uri.parse(origin ?? authOrigin);
    return o.replace(scheme: o.scheme == 'http' ? 'ws' : 'wss', path: '/api/remote/ws');
  }

  bool get ready => _ready;
  RelayDown get down => _down;
  String? get deviceId => _deviceId;
  List<RelayReceiver> get receivers => _receivers;
  Stream<List<RelayReceiver>> get presence => _presence.stream;
  Stream<({String from, Map<String, dynamic> msg})> get incoming => _incoming.stream;

  /// Device ids the relay answered `offline` for.
  Stream<String> get offline => _offline.stream;

  /// Emits whenever [ready] changes.
  Stream<bool> get readyChanges => _status.stream;

  void start() {
    if (!_stopped) return;
    _stopped = false;
    _attempt = 0;
    _connect();
  }

  Future<void> stop() async {
    _stopped = true;
    _retry?.cancel();
    _joinTimer?.cancel();
    final ws = _ws;
    _ws = null;
    _setReady(false, RelayDown.stopped);
    if (ws != null) {
      try { await ws.close(1000).timeout(const Duration(seconds: 1)); } catch (_) {}
    }
  }

  /// Reconnects now if the socket is down (for example after a network change).
  void kick() {
    if (_stopped || _ws != null) return;
    _retry?.cancel();
    _attempt = 0;
    _connect();
  }

  /// Waits up to [timeout] for [ready].
  Future<bool> waitReady([Duration timeout = const Duration(seconds: 5)]) async {
    if (_ready) return true;
    if (_stopped) return false;
    try {
      return await readyChanges.firstWhere((r) => r || _stopped).timeout(timeout);
    } catch (_) {
      return _ready;
    }
  }

  Future<void> _connect() async {
    final t = token();
    if (t == null) {
      _setReady(false, RelayDown.signedOut);
      return;
    }
    _setReady(false, RelayDown.connecting);
    WebSocket ws;
    try {
      ws = await WebSocket.connect(url.toString()).timeout(const Duration(seconds: 10));
    } catch (_) {
      _setReady(false, RelayDown.network);
      _schedule();
      return;
    }
    if (_stopped) {
      ws.close(1000);
      return;
    }
    _ws = ws;
    ws.add(jsonEncode({'type': 'join', 'token': t, 'role': 'controller', 'name': name}));
    _joinTimer = Timer(const Duration(seconds: 10), () {
      if (!_ready && _ws == ws) ws.close(4400, 'join_timeout');
    });
    ws.listen(_onData, onDone: () => _onDone(ws), onError: (_) => _onDone(ws), cancelOnError: true);
  }

  void _onData(Object? data) {
    final m = parseJsonObject(data);
    if (m == null) return;
    switch (m['type']) {
      case 'ready':
        _deviceId = m['device_id'] as String?;
        _attempt = 0;
        _joinTimer?.cancel();
        _setReady(true, RelayDown.connecting);
      case 'presence':
        _receivers = parsePresence(m);
        _presence.add(_receivers);
      case 'msg':
        final from = m['from'], msg = m['msg'];
        if (from is String && msg is Map<String, dynamic>) _incoming.add((from: from, msg: msg));
      case 'error':
        final to = m['to'];
        if (m['code'] == 'offline' && to is String) _offline.add(to);
    }
  }

  void _onDone(WebSocket ws) {
    if (_ws != ws) return;
    _ws = null;
    _joinTimer?.cancel();
    final code = ws.closeCode;
    if (_receivers.isNotEmpty) {
      _receivers = const [];
      _presence.add(_receivers);
    }
    if (code == 4401) {
      _stopped = true;
      _setReady(false, RelayDown.signedOut);
      onSignedOut?.call(ws.closeReason ?? 'bad_token');
    } else if (code == 4409) {
      _stopped = true;
      _setReady(false, RelayDown.replaced);
    } else {
      _setReady(false, RelayDown.network);
      _schedule();
    }
  }

  void _schedule() {
    if (_stopped) return;
    _retry?.cancel();
    _retry = Timer(backoff(_attempt++), _connect);
  }

  void _setReady(bool r, RelayDown down) {
    _down = r ? _down : down;
    if (_ready == r) return;
    _ready = r;
    _status.add(r);
  }

  /// Sends `{"type":"send","to","msg"}`. False when not joined.
  bool send(String to, Map<String, dynamic> msg) {
    final ws = _ws;
    if (ws == null || !_ready) return false;
    ws.add(jsonEncode({'type': 'send', 'to': to, 'msg': msg}));
    return true;
  }

  /// The per-receiver link over this socket. Ends when the relay socket drops.
  RemoteLink? linkTo(String deviceId) => _ready ? _RelayLink(this, deviceId) : null;

  static List<RelayReceiver> parsePresence(Map<String, dynamic> m) {
    final out = <RelayReceiver>[];
    final list = m['receivers'];
    if (list is! List) return out;
    for (final r in list) {
      if (r is! Map) continue;
      final id = r['device_id'];
      if (id is! String || id.isEmpty) continue;
      final lan = r['lan'];
      final addrs = lan is Map && lan['addrs'] is List ? [for (final a in lan['addrs'] as List) if (a is String) a] : <String>[];
      final port = lan is Map && lan['port'] is int ? lan['port'] as int : null;
      out.add((
        deviceId: id,
        name: r['name'] is String ? r['name'] as String : '',
        kind: r['kind'] is String ? r['kind'] as String : 'tv',
        platform: r['platform'] is String ? r['platform'] as String : null,
        lanAddrs: addrs,
        lanPort: port,
      ));
    }
    return out;
  }
}

class _RelayLink implements RemoteLink {
  final RelayClient _c;
  final String _to;
  final _done = Completer<void>();
  late final StreamSubscription<bool> _sub;

  _RelayLink(this._c, this._to) {
    _sub = _c.readyChanges.listen((r) {
      if (!r) _finish();
    });
  }

  void _finish() {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  RemotePath get path => RemotePath.relay;
  @override
  Stream<Map<String, dynamic>> get messages => _c.incoming.where((e) => e.from == _to).map((e) => e.msg);
  @override
  Future<void> get done => _done.future;
  @override
  bool send(Map<String, dynamic> msg) => !_done.isCompleted && _c.send(_to, msg);
  @override
  Future<void> close() async {
    _finish();
    await _sub.cancel();
  }
}
