import 'dart:async';
import 'package:flutter/foundation.dart';
import 'auth.dart' show AuthException;
import 'remote_key.dart';
import 'remote_lan.dart';
import 'remote_link.dart';
import 'remote_proto.dart';

export 'remote_link.dart' show RemotePath;

/// Controller side of `watchy/docs/remote-control.md`: one list of this account's receivers
/// (mDNS plus relay presence) and, per receiver, a [RemoteSession] that goes direct first and
/// falls back to the relay. No UI here.

/// How a receiver can be reached right now: "On Wi-Fi", "Via internet" or "Offline".
enum ReceiverReach { wifi, internet, offline }

class RemoteReceiver {
  final String id;
  String name, kind;
  String? platform;

  /// From mDNS (this LAN), then from the relay's `presence.lan`.
  List<String> mdnsAddrs = const [], relayAddrs = const [];
  int? mdnsPort, relayPort;
  bool onRelay = false;
  RemoteReceiver(this.id, {this.name = '', this.kind = 'tv'});

  bool get onLan => mdnsAddrs.isNotEmpty && mdnsPort != null;
  ReceiverReach get reach => onLan ? ReceiverReach.wifi : onRelay ? ReceiverReach.internet : ReceiverReach.offline;

  /// Direct candidates in order, each tried once.
  List<({String host, int port})> get directTargets => [
        if (mdnsPort != null) for (final a in mdnsAddrs) (host: a, port: mdnsPort!),
        if (relayPort != null)
          for (final a in orderAddrs(relayAddrs))
            if (!(mdnsPort == relayPort && mdnsAddrs.contains(a))) (host: a, port: relayPort!),
      ];
}

/// Opens a direct link; replaced in tests.
typedef DirectConnect = Future<RemoteLink> Function({required String host, required int port, required RemoteKey key, String? receiverId});

Future<RemoteLink> _directConnect({required String host, required int port, required RemoteKey key, String? receiverId}) =>
    DirectLink.connect(host: host, port: port, key: key, receiverId: receiverId);

/// The receivers of this account and the sessions to them.
class RemoteHub extends ChangeNotifier {
  final RemoteKeys keys;
  final RelayClient relay;
  final LanBrowser? lan;
  final DirectConnect direct;

  /// How often a session on the relay tries direct again.
  final Duration directRetry;

  final _byId = <String, RemoteReceiver>{};
  List<LanService> _lan = const [];
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _keyTimer;
  bool _started = false;

  RemoteHub({required this.keys, required this.relay, this.lan, DirectConnect? direct, this.directRetry = const Duration(seconds: 60)})
      : direct = direct ?? _directConnect;

  /// Known receivers, reachable ones first, then by name.
  List<RemoteReceiver> get receivers {
    final l = _byId.values.toList();
    l.sort((a, b) {
      final r = a.reach.index.compareTo(b.reach.index);
      return r != 0 ? r : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return l;
  }

  RemoteReceiver? receiver(String id) => _byId[id];

  /// Fetches the key, browses the LAN and joins the relay. The key refreshes every 6 hours.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    _subs.add(relay.presence.listen((_) => _merge()));
    _subs.add(relay.readyChanges.listen((_) => notifyListeners()));
    if (lan != null) _subs.add(lan!.services.listen((s) { _lan = s; _merge(); }));
    relay.start();
    try { await keys.get(); } on AuthException { /* relay 4401 signs out */ }
    _merge();
    _keyTimer = Timer.periodic(RemoteKeys.refreshEvery, (_) => refreshKey());
    await lan?.start();
  }

  Future<void> stop() async {
    _started = false;
    _keyTimer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await lan?.stop();
    await relay.stop();
  }

  /// Refetches the key (after `key_mismatch`, or every 6 hours). The tag may change.
  Future<RemoteKey?> refreshKey() async {
    RemoteKey? k;
    try { k = await keys.get(force: true); } on AuthException { k = null; }
    _merge();
    return k;
  }

  /// The phone's network changed: rejoin the relay if it dropped, and let sessions retry direct.
  void networkChanged() {
    relay.kick();
    _netChanges.add(null);
  }

  final _netChanges = StreamController<void>.broadcast();
  Stream<void> get networkChanges => _netChanges.stream;

  void _merge() {
    final tag = keys.tag;
    final self = keys.current?.deviceId ?? relay.deviceId;
    for (final r in _byId.values) {
      r.mdnsAddrs = const [];
      r.mdnsPort = null;
      r.onRelay = false;
    }
    for (final p in relay.receivers) {
      if (p.deviceId == self) continue;
      final r = _byId.putIfAbsent(p.deviceId, () => RemoteReceiver(p.deviceId));
      if (p.name.isNotEmpty) r.name = p.name;
      r.kind = p.kind;
      r.platform = p.platform ?? r.platform;
      r.relayAddrs = p.lanAddrs;
      r.relayPort = p.lanPort;
      r.onRelay = true;
    }
    if (tag != null) {
      for (final s in _lan) {
        final t = parseLanTxt(s.txt);
        if (t == null || t.acct != tag || t.id == self || s.addrs.isEmpty) continue;
        final r = _byId.putIfAbsent(t.id, () => RemoteReceiver(t.id, name: s.name, kind: t.kind));
        if (r.name.isEmpty) r.name = s.name;
        r.mdnsAddrs = s.addrs;
        r.mdnsPort = s.port;
      }
    }
    notifyListeners();
  }

  /// A session to [receiverId]. Connects right away.
  RemoteSession open(String receiverId) => RemoteSession._(this, receiverId).._connect();

  @override
  void dispose() {
    stop();
    _netChanges.close();
    super.dispose();
  }
}

/// Where a session stands. The UI shows [direct] as "On Wi-Fi", [relay] as "Via internet",
/// and [unreachable] as "Can't reach `<TV>`" with [RemoteSession.failure].
enum RemoteStatus { connecting, direct, relay, unreachable, closed }

/// Why a receiver can't be reached, when known.
enum RemoteFailure { offline, signedOut, network }

typedef RemoteAck = ({bool ok, String? error});

/// One controller connection to one receiver. Commands and `state` go through the same API
/// whatever the path. While on the relay it retries direct on network change and every 60 s,
/// and switches without dropping commands (acks are matched by id on both links).
class RemoteSession extends ChangeNotifier {
  static const ackTimeout = Duration(seconds: 5);

  final RemoteHub _hub;
  final String receiverId;
  RemoteLink? _link;
  final _old = <RemoteLink>[];
  final _linkSubs = <RemoteLink, StreamSubscription<Map<String, dynamic>>>{};
  final _pending = <String, Completer<RemoteAck>>{};
  final _hubSubs = <StreamSubscription<Object?>>[];
  final _states = StreamController<Map<String, dynamic>>.broadcast();
  Timer? _retry;
  bool _busy = false, _closed = false;

  RemoteStatus status = RemoteStatus.connecting;
  RemoteFailure? failure;

  /// The last `state` from the receiver.
  Map<String, dynamic>? state;

  RemoteSession._(this._hub, this.receiverId) {
    _hubSubs.add(_hub.networkChanges.listen((_) => _onNetworkChange()));
    _hubSubs.add(_hub.relay.offline.listen((id) {
      if (id == receiverId && _link?.path == RemotePath.relay) _setUnreachable(RemoteFailure.offline);
    }));
    _hub.addListener(_onHub);
  }

  RemotePath? get path => _link?.path;
  Stream<Map<String, dynamic>> get states => _states.stream;

  // Commands (controller → receiver).
  Future<RemoteAck> getState() => command('get_state');
  Future<RemoteAck> openChannel(String channel) => command('open', {'channel': channel});
  Future<RemoteAck> play() => command('play');
  Future<RemoteAck> pause() => command('pause');
  Future<RemoteAck> stopPlayback() => command('stop');
  Future<RemoteAck> setVolume(int level) => command('volume', {'level': level.clamp(0, 100)});
  Future<RemoteAck> volumeStep(int delta) => command('volume_step', {'delta': delta.clamp(-10, 10)});
  Future<RemoteAck> mute(bool on) => command('mute', {'on': on});

  /// Sends one command and waits for its `ack`. Local errors: `unreachable`, `timeout`,
  /// `offline`, `closed`.
  Future<RemoteAck> command(String type, [Map<String, Object?> args = const {}]) async {
    final l = _link;
    if (_closed) return (ok: false, error: 'closed');
    if (l == null) return (ok: false, error: 'unreachable');
    final id = newCommandId();
    final c = _pending[id] = Completer<RemoteAck>();
    if (!l.send({'type': type, 'id': id, ...args})) {
      _pending.remove(id);
      return (ok: false, error: 'unreachable');
    }
    return c.future.timeout(ackTimeout, onTimeout: () => (ok: false, error: 'timeout')).whenComplete(() => _pending.remove(id));
  }

  void _onMessage(Map<String, dynamic> m) {
    switch (m['type']) {
      case 'ack':
        final id = m['id'];
        final c = id is String ? _pending.remove(id) : null;
        if (c != null && !c.isCompleted) c.complete((ok: m['ok'] == true, error: m['error'] as String?));
      case 'state':
        state = m;
        _states.add(m);
        notifyListeners();
    }
  }

  void _attach(RemoteLink l) {
    final prev = _link;
    _link = l;
    _linkSubs[l] = l.messages.listen(_onMessage);
    l.done.then((_) => _onLinkDone(l));
    if (prev != null) {
      // Keep listening briefly so acks already in flight on the old path still land.
      _old.add(prev);
      Timer(ackTimeout, () => _drop(prev));
    }
    status = l.path == RemotePath.direct ? RemoteStatus.direct : RemoteStatus.relay;
    failure = null;
    _retry?.cancel();
    if (l.path == RemotePath.relay) _retry = Timer.periodic(_hub.directRetry, (_) => _upgrade());
    notifyListeners();
    getState();
  }

  void _drop(RemoteLink l) {
    _old.remove(l);
    _linkSubs.remove(l)?.cancel();
    l.close();
  }

  void _onLinkDone(RemoteLink l) {
    if (_link != l || _closed) return;
    _link = null;
    _linkSubs.remove(l)?.cancel();
    _connect();
  }

  /// Direct first (each address once, 1.5 s each), then the relay.
  Future<void> _connect() async {
    if (_busy || _closed) return;
    _busy = true;
    status = RemoteStatus.connecting;
    notifyListeners();
    try {
      final d = await _tryDirect();
      if (_closed) { await d?.close(); return; }
      if (d != null) { _attach(d); return; }
      final r = await _tryRelay();
      if (_closed) return;
      if (r != null) { _attach(r); return; }
      final rec = _hub.receiver(receiverId);
      _setUnreachable(_hub.relay.down == RelayDown.signedOut
          ? RemoteFailure.signedOut
          : !_hub.relay.ready
              ? RemoteFailure.network
              : rec == null || !rec.onRelay
                  ? RemoteFailure.offline
                  : RemoteFailure.network);
    } finally {
      _busy = false;
    }
  }

  Future<RemoteLink?> _tryDirect() async {
    final rec = _hub.receiver(receiverId);
    if (rec == null) return null;
    var key = await _key();
    if (key == null) return null;
    var refetched = false;
    for (final t in rec.directTargets) {
      if (_closed) return null;
      try {
        return await _hub.direct(host: t.host, port: t.port, key: key!, receiverId: receiverId);
      } on KeyMismatch {
        if (refetched) continue;
        refetched = true;
        key = await _hub.refreshKey();
        if (key == null) return null;
        try {
          return await _hub.direct(host: t.host, port: t.port, key: key, receiverId: receiverId);
        } catch (_) {}
      } catch (_) {}
    }
    return null;
  }

  Future<RemoteKey?> _key() async {
    try { return await _hub.keys.get(); } catch (_) { return null; }
  }

  Future<RemoteLink?> _tryRelay() async {
    final relay = _hub.relay;
    if (!await relay.waitReady()) return null;
    final rec = _hub.receiver(receiverId);
    if (rec == null || !rec.onRelay) return null;
    return relay.linkTo(receiverId);
  }

  /// While on the relay (or unreachable): try direct again.
  Future<void> _upgrade() async {
    if (_busy || _closed) return;
    if (_link == null) { await _connect(); return; }
    if (_link!.path != RemotePath.relay) return;
    _busy = true;
    try {
      final d = await _tryDirect();
      if (d == null) return;
      if (_closed) { await d.close(); return; }
      _attach(d);
    } finally {
      _busy = false;
    }
  }

  void _onNetworkChange() {
    if (_link?.path == RemotePath.direct) return;
    _upgrade();
  }

  void _onHub() {
    // A receiver that was out of reach showed up again.
    if (status != RemoteStatus.unreachable || _busy) return;
    final rec = _hub.receiver(receiverId);
    if (rec != null && rec.reach != ReceiverReach.offline) _connect();
  }

  void _setUnreachable(RemoteFailure f) {
    final l = _link;
    _link = null;
    if (l != null) _drop(l);
    for (final c in _pending.values) {
      if (!c.isCompleted) c.complete((ok: false, error: f == RemoteFailure.offline ? 'offline' : 'unreachable'));
    }
    _pending.clear();
    status = RemoteStatus.unreachable;
    failure = f;
    _retry?.cancel();
    _retry = Timer.periodic(_hub.directRetry, (_) => _upgrade());
    notifyListeners();
  }

  /// Closes the session and its links.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _retry?.cancel();
    _hub.removeListener(_onHub);
    for (final s in _hubSubs) {
      await s.cancel();
    }
    for (final l in [..._old, if (_link != null) _link!]) {
      _drop(l);
    }
    _link = null;
    for (final c in _pending.values) {
      if (!c.isCompleted) c.complete((ok: false, error: 'closed'));
    }
    _pending.clear();
    status = RemoteStatus.closed;
    notifyListeners();
    await _states.close();
  }

  @override
  void dispose() {
    close();
    super.dispose();
  }
}
