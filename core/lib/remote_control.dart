import 'dart:async';
import 'package:flutter/foundation.dart';
import 'api.dart';
import 'auth.dart' show devicePlatform;
import 'models.dart';
import 'remote.dart';
import 'remote_key.dart';
import 'remote_lan.dart';
import 'remote_link.dart' show RelayClient;

/// A receiver's `state` message (`watchy/docs/remote-control.md` → Receiver → controller),
/// read defensively: off the player screen `channel`, `title` and `feed` are null.
class TvState {
  final String screen;
  final bool playing, buffering, canVolume;
  final String? channel, title, feed;
  final int? volume;
  final bool? muted;
  const TvState({this.screen = 'home', this.playing = false, this.buffering = false, this.canVolume = false, this.channel, this.title, this.feed, this.volume, this.muted});

  /// The TV is on its player (playing, paused or buffering).
  bool get onPlayer => screen == 'player';

  static String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v : null;

  static TvState parse(Map<String, dynamic> m) {
    final v = m['volume'];
    return TvState(
      screen: _text(m['screen']) ?? 'home',
      playing: m['playing'] == true,
      buffering: m['buffering'] == true,
      canVolume: m['can_volume'] == true,
      channel: _text(m['channel']),
      title: _text(m['title']),
      feed: _text(m['feed']),
      volume: v is num ? v.round().clamp(0, 100) : null,
      muted: m['muted'] is bool ? m['muted'] as bool : null,
    );
  }
}

/// "On Wi-Fi", "Via internet" or "Offline" for the device picker.
String reachLabel(ReceiverReach r) => switch (r) { ReceiverReach.wifi => 'On Wi-Fi', ReceiverReach.internet => 'Via internet', ReceiverReach.offline => 'Offline' };

/// The name this phone gives the relay and the TV ("Connected to marcus's iPhone").
String controllerName(String username, [String? platform]) {
  const kinds = {'ios': 'iPhone', 'android': 'Android phone', 'macos': 'Mac', 'windows': 'Windows PC', 'linux': 'Linux PC'};
  final p = platform ?? devicePlatform();
  final kind = kinds[p] ?? p;
  final u = username.trim();
  return u.isEmpty ? 'Watchy on $kind' : "$u's $kind";
}

/// What the phone's remote control UI works with: the account's TVs, the TV being controlled
/// and its last state. One TV at a time. Commands report failures through [error].
class RemoteControl extends ChangeNotifier {
  static const connectTimeout = Duration(seconds: 10);

  final RemoteHub hub;
  RemoteSession? _session;
  StreamSubscription<Map<String, dynamic>>? _states;
  String? _name;

  /// The last `state` of the TV being controlled, and when it arrived (this phone's clock).
  TvState? tv;
  DateTime? updatedAt;

  /// The last command's failure, in words; null after one that worked.
  String? error;

  /// The games the app lists now, for the artwork and "Change broadcast". Set by the shell.
  List<Game> games = const [];

  RemoteControl(this.hub) {
    hub.addListener(notifyListeners);
  }

  /// The real thing for a signed-in phone. [onSignedOut]: the relay refused the device token.
  factory RemoteControl.forApi(Api api, {VoidCallback? onSignedOut}) => RemoteControl(RemoteHub(
        keys: RemoteKeys(token: () => api.token, secrets: api.secrets),
        relay: RelayClient(token: () => api.token, name: controllerName(api.username), onSignedOut: (_) => onSignedOut?.call()),
        lan: BonsoirLanBrowser(),
      ));

  Future<void> start() => hub.start();

  /// Call on app resume: rejoins the relay and retries the direct path.
  void networkChanged() => hub.networkChanged();

  /// This account's TVs, reachable ones first.
  List<RemoteReceiver> get receivers => hub.receivers;

  /// True while a TV is picked (connected or not).
  bool get active => _session != null;
  String? get targetId => _session?.receiverId;
  String get targetName => _name ?? 'TV';
  RemoteStatus? get status => _session?.status;
  RemoteFailure? get failure => _session?.failure;

  /// The listed game the TV is playing, when this phone knows the channel.
  Game? get game {
    final id = tv?.channel;
    if (id == null) return null;
    for (final g in games) {
      if (g.feeds.any((f) => f.id == id)) return g;
    }
    return null;
  }

  /// Connects to [r] (unless it's the TV already picked) without sending anything.
  void connect(RemoteReceiver r) {
    if (_session?.receiverId == r.id) return;
    _close();
    _name = r.name.trim().isEmpty ? 'TV' : r.name.trim();
    final s = _session = hub.open(r.id);
    s.addListener(_onSession);
    _states = s.states.listen((_) => updatedAt = DateTime.now());
    notifyListeners();
  }

  /// "Watch on…": connects to [r] and opens [c] there.
  Future<void> watch(RemoteReceiver r, Channel c) async {
    connect(r);
    final s = _session!;
    error = null;
    notifyListeners();
    if (!await _connected(s)) {
      if (_session == s) {
        error = "Can't reach $targetName.";
        notifyListeners();
      }
      return;
    }
    await _run((s) => s.openChannel(c.id));
  }

  /// Changes the broadcast on the TV being controlled.
  Future<void> open(Channel c) => _run((s) => s.openChannel(c.id));
  Future<void> play() => _run((s) => s.play());
  Future<void> pause() => _run((s) => s.pause());
  Future<void> stop() => _run((s) => s.stopPlayback());
  Future<void> setVolume(int level) => _run((s) => s.setVolume(level));
  Future<void> volumeStep(int delta) => _run((s) => s.volumeStep(delta));
  Future<void> mute(bool on) => _run((s) => s.mute(on));

  /// Lets go of the TV. It keeps playing.
  void disconnect() {
    if (_session == null) return;
    _close();
    notifyListeners();
  }

  Future<void> _run(Future<RemoteAck> Function(RemoteSession) cmd) async {
    final s = _session;
    if (s == null) return;
    final ack = await cmd(s);
    if (_session != s) return;
    error = ack.ok ? null : ackMessage(ack.error, targetName);
    notifyListeners();
  }

  /// Waits for the session's first link (or for it to give up).
  Future<bool> _connected(RemoteSession s) {
    bool up() => s.status == RemoteStatus.direct || s.status == RemoteStatus.relay;
    if (up()) return Future.value(true);
    final c = Completer<bool>();
    void check() {
      if (c.isCompleted) return;
      if (up()) c.complete(true);
      if (s.status == RemoteStatus.unreachable || s.status == RemoteStatus.closed) c.complete(false);
    }
    s.addListener(check);
    return c.future.timeout(connectTimeout, onTimeout: () => false).whenComplete(() => s.removeListener(check));
  }

  void _onSession() {
    final st = _session?.state;
    if (st != null) tv = TvState.parse(st);
    notifyListeners();
  }

  void _close() {
    final s = _session;
    _session = null;
    _states?.cancel();
    _states = null;
    s?.removeListener(_onSession);
    s?.close();
    _name = null;
    tv = null;
    updatedAt = null;
    error = null;
  }

  @override
  void dispose() {
    hub.removeListener(notifyListeners);
    _close();
    hub.dispose();
    super.dispose();
  }
}

/// A failed command in words: the receiver's `ack` codes plus the local ones.
String ackMessage(String? code, String tv) => switch (code) {
      'unknown_channel' => "That broadcast isn't available on $tv.",
      'not_playing' => 'Nothing is playing on $tv.',
      'signed_out' => '$tv is signed out. Sign in on the TV first.',
      'unsupported' => "$tv can't do that.",
      'busy' => '$tv is busy. Try again.',
      'timeout' || 'unreachable' || 'offline' || 'closed' => "Can't reach $tv.",
      _ => "That didn't work. Try again.",
    };
