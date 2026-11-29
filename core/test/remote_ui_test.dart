import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchy_mac/api.dart';
import 'package:watchy_mac/auth.dart';
import 'package:watchy_mac/game_sheet.dart';
import 'package:watchy_mac/main.dart';
import 'package:watchy_mac/models.dart';
import 'package:watchy_mac/player_controls.dart';
import 'package:watchy_mac/remote.dart';
import 'package:watchy_mac/remote_control.dart';
import 'package:watchy_mac/remote_key.dart';
import 'package:watchy_mac/remote_link.dart';
import 'package:watchy_mac/remote_ui.dart';
import 'package:watchy_mac/ui.dart';

RemoteKeys _keys() => RemoteKeys(token: () => null, secrets: MemorySecrets());

Channel ch(String id, String game, String provider) {
  final m = RegExp(r'^(\S+) @ (\S+)$').firstMatch(game);
  return Channel(id: id, name: '$game · $provider', game: game, provider: provider, url: 'u$id', away: m?[1], home: m?[2]);
}

RemoteReceiver tvRow(String id, String name, ReceiverReach reach) {
  final r = RemoteReceiver(id, name: name);
  if (reach == ReceiverReach.wifi) {
    r.mdnsAddrs = const ['10.0.0.2'];
    r.mdnsPort = 47800;
  }
  r.onRelay = reach == ReceiverReach.internet;
  return r;
}

/// The UI's view of the remote, without sockets: records the commands it is given.
class FakeRemote extends RemoteControl {
  FakeRemote() : super(RemoteHub(keys: _keys(), relay: RelayClient(token: () => null, name: 'Phone', url: Uri.parse('ws://127.0.0.1:9/x'))));
  List<RemoteReceiver> tvs = [];
  RemoteStatus? fakeStatus;
  RemoteFailure? fakeFailure;
  String? picked, pickedName;
  final calls = <String>[];

  @override
  List<RemoteReceiver> get receivers => tvs;
  @override
  bool get active => picked != null;
  @override
  String? get targetId => picked;
  @override
  String get targetName => pickedName ?? 'TV';
  @override
  RemoteStatus? get status => fakeStatus;
  @override
  RemoteFailure? get failure => fakeFailure;
  @override
  Future<void> start() async {}
  @override
  void networkChanged() => calls.add('networkChanged');
  @override
  void connect(RemoteReceiver r) => pick(r);
  @override
  Future<void> watch(RemoteReceiver r, Channel c) async {
    pick(r);
    calls.add('watch ${r.id} ${c.id}');
  }
  @override
  Future<void> open(Channel c) async => calls.add('open ${c.id}');
  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> stop() async => calls.add('stop');
  @override
  Future<void> setVolume(int level) async => calls.add('volume $level');
  @override
  Future<void> volumeStep(int delta) async => calls.add('step $delta');
  @override
  Future<void> mute(bool on) async => calls.add('mute $on');
  @override
  void disconnect() {
    picked = null;
    tv = null;
    calls.add('disconnect');
    notifyListeners();
  }

  void pick(RemoteReceiver r) {
    picked = r.id;
    pickedName = r.name;
    fakeStatus = RemoteStatus.direct;
    notifyListeners();
  }

  void show(TvState s) {
    tv = s;
    updatedAt = DateTime.now();
    notifyListeners();
  }
}

const _playing = TvState(screen: 'player', playing: true, canVolume: true, channel: '1', title: 'CAR @ EDM', feed: 'Home · SN', volume: 40, muted: false);

Future<void> pump(WidgetTester t, Widget child, {Size size = const Size(390, 844)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: watchyTheme(Brightness.dark),
    builder: (context, c) => Theme(data: Theme.of(context).copyWith(extensions: [WatchyType.forWidth(MediaQuery.sizeOf(context).width), WatchyColors.of(context)]), child: c!),
    home: child,
  ));
}

void main() {
  test('state: off the player screen channel, title and feed are null', () {
    final s = TvState.parse({'type': 'state', 'screen': 'home', 'playing': false, 'channel': null, 'title': null, 'feed': null, 'volume': null, 'muted': null, 'can_volume': false});
    expect((s.onPlayer, s.channel, s.title, s.feed, s.volume, s.muted, s.canVolume), (false, null, null, null, null, null, false));
    final p = TvState.parse({'screen': 'player', 'playing': true, 'buffering': false, 'channel': 'htv-1', 'title': 'CAR @ EDM', 'feed': 'Home · SN', 'volume': 140, 'muted': true, 'can_volume': true});
    expect((p.onPlayer, p.playing, p.channel, p.title, p.feed, p.volume, p.muted, p.canVolume), (true, true, 'htv-1', 'CAR @ EDM', 'Home · SN', 100, true, true));
    expect(TvState.parse(const {}).screen, 'home');
  });

  test('labels: reach, path badge, stale state, controller name, ack errors', () {
    expect(ReceiverReach.values.map(reachLabel), ['On Wi-Fi', 'Via internet', 'Offline']);
    expect(pathLabel(RemoteStatus.direct, null), 'On Wi-Fi');
    expect(pathLabel(RemoteStatus.relay, null), 'Via internet');
    expect(pathLabel(RemoteStatus.unreachable, RemoteFailure.offline), 'Offline');
    expect(pathLabel(RemoteStatus.connecting, null), 'Connecting…');
    final now = DateTime(2026, 11, 28, 20);
    expect(staleLabel(now.subtract(const Duration(seconds: 20)), now), isNull);
    expect(staleLabel(now.subtract(const Duration(seconds: 50)), now), 'Updated 50 s ago');
    expect(staleLabel(now.subtract(const Duration(minutes: 3)), now), 'Updated 3 min ago');
    expect(controllerName('marcus', 'ios'), "marcus's iPhone");
    expect(controllerName('', 'android'), 'Watchy on Android phone');
    expect(ackMessage('signed_out', 'Den TV'), 'Den TV is signed out. Sign in on the TV first.');
    expect(ackMessage('timeout', 'Den TV'), "Can't reach Den TV.");
  });

  group('device picker', () {
    testWidgets('lists TVs with how each is reached; offline ones cannot be picked', (t) async {
      final remote = FakeRemote()
        ..tvs = [tvRow('a', 'Living room TV', ReceiverReach.wifi), tvRow('b', 'Bedroom (Samsung)', ReceiverReach.internet), tvRow('c', 'Basement', ReceiverReach.offline)];
      RemoteReceiver? got;
      await pump(t, Builder(builder: (context) => Center(child: TextButton(onPressed: () async => got = await showWatchOnSheet(context, remote, channel: ch('1', 'CAR @ EDM', 'SN')), child: const Text('go')))));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.text('Watch on…'), findsOneWidget);
      expect(find.text('CAR @ EDM  ·  SN'), findsOneWidget);
      expect(find.text('On Wi-Fi'), findsOneWidget);
      expect(find.text('Via internet'), findsOneWidget);
      expect(find.text('Offline'), findsOneWidget);
      await t.tap(find.text('Basement'));
      await t.pumpAndSettle();
      expect(find.text('Watch on…'), findsOneWidget); // still open
      await t.tap(find.text('Bedroom (Samsung)'));
      await t.pumpAndSettle();
      expect(got?.id, 'b');
      expect(find.text('Watch on…'), findsNothing);
    });

    testWidgets('says so when there are no TVs, and fills in when one appears', (t) async {
      final remote = FakeRemote();
      await pump(t, Scaffold(body: WatchOnSheet(remote: remote, onPick: (_) {})));
      expect(find.text('No TVs found'), findsOneWidget);
      remote.tvs = [tvRow('a', 'Living room TV', ReceiverReach.wifi)];
      remote.notifyListeners();
      await t.pump();
      expect(find.text('No TVs found'), findsNothing);
      expect(find.text('Living room TV'), findsOneWidget);
    });
  });

  group('remote screen', () {
    final feeds = [ch('1', 'CAR @ EDM', 'SN (home feed)'), ch('2', 'CAR @ EDM', 'TSN (away feed)')];
    FakeRemote playing() => FakeRemote()
      ..games = [Game('CAR @ EDM', feeds, null, null, true, null)]
      ..pick(tvRow('a', 'Living room TV', ReceiverReach.wifi))
      ..show(_playing);

    testWidgets('shows what the TV plays and sends play/pause, stop, mute and volume', (t) async {
      final remote = playing();
      await pump(t, RemoteScreen(remote: remote));
      expect(find.text('Living room TV'), findsOneWidget);
      expect(find.text('On Wi-Fi'), findsOneWidget);
      expect(find.text('PLAYING'), findsOneWidget);
      expect(find.text('CAR @ EDM'), findsOneWidget); // the TV's own text
      expect(find.text('Home · SN'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Pause'));
      await t.tap(find.bySemanticsLabel('Stop'));
      await t.tap(find.bySemanticsLabel('Mute'));
      expect(remote.calls, ['pause', 'stop', 'mute true']);
      await t.tapAt(t.getCenter(find.byType(Slider)));
      await t.pump();
      expect(remote.calls.last, startsWith('volume '));
      expect(int.parse(remote.calls.last.split(' ').last), inInclusiveRange(40, 60));

      remote.show(const TvState(screen: 'player', playing: false, canVolume: true, channel: '1', title: 'CAR @ EDM', volume: 40, muted: true));
      await t.pump();
      expect(find.text('PAUSED'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Play'));
      await t.tap(find.bySemanticsLabel('Unmute'));
      expect(remote.calls.sublist(remote.calls.length - 2), ['play', 'mute false']);
    });

    testWidgets('hides volume and mute when the TV cannot set its volume', (t) async {
      final remote = playing()..show(const TvState(screen: 'player', playing: true, channel: '1', title: 'CAR @ EDM'));
      await pump(t, RemoteScreen(remote: remote));
      expect(find.bySemanticsLabel('Pause'), findsOneWidget);
      expect(find.byType(Slider), findsNothing);
      expect(find.bySemanticsLabel('Mute'), findsNothing);
      expect(find.bySemanticsLabel('Volume up'), findsNothing);
    });

    testWidgets('step buttons when the TV cannot read its volume', (t) async {
      final remote = playing()..show(const TvState(screen: 'player', playing: true, canVolume: true, channel: '1'));
      await pump(t, RemoteScreen(remote: remote));
      expect(find.byType(Slider), findsNothing);
      await t.tap(find.bySemanticsLabel('Volume up'));
      await t.tap(find.bySemanticsLabel('Volume down'));
      expect(remote.calls, ['step 5', 'step -5']);
    });

    testWidgets('change broadcast lists the same game and opens the other feed', (t) async {
      final remote = playing();
      await pump(t, RemoteScreen(remote: remote));
      await t.scrollUntilVisible(find.text('TSN (away feed)'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('CHANGE BROADCAST'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Playing now: SN')), findsOneWidget);
      await t.tap(find.text('TSN (away feed)'));
      expect(remote.calls, ['open 2']);
    });

    testWidgets('off the player: nothing playing, no transport; errors and lost TVs are named', (t) async {
      final remote = playing()..show(const TvState(screen: 'home', canVolume: true, volume: 20, muted: false));
      await pump(t, RemoteScreen(remote: remote));
      expect(find.text('Nothing is playing'), findsOneWidget);
      expect(find.bySemanticsLabel('Pause'), findsNothing);
      expect(find.bySemanticsLabel('Stop'), findsNothing);
      expect(find.byType(Slider), findsOneWidget); // volume still works
      expect(find.text('CHANGE BROADCAST'), findsNothing);

      remote.error = ackMessage('signed_out', 'Living room TV');
      remote.notifyListeners();
      await t.pump();
      expect(find.text('Living room TV is signed out. Sign in on the TV first.'), findsOneWidget);

      remote
        ..fakeStatus = RemoteStatus.unreachable
        ..fakeFailure = RemoteFailure.offline
        ..notifyListeners();
      await t.pump();
      expect(find.text("CAN'T REACH LIVING ROOM TV"), findsOneWidget);
      expect(find.text('Offline'), findsOneWidget);
      expect(find.byType(Slider), findsNothing);
    });

    testWidgets('disconnect lets go of the TV and goes back', (t) async {
      final remote = playing();
      await pump(t, Builder(builder: (context) => TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RemoteScreen(remote: remote))), child: const Text('go'))));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Disconnect'), 200, scrollable: find.byType(Scrollable).first);
      await t.tap(find.text('Disconnect'));
      await t.pumpAndSettle();
      expect(remote.calls, ['disconnect']);
      expect(find.byType(RemoteScreen), findsNothing);
    });
  });

  group('mini bar', () {
    testWidgets('only while the TV is on its player; pause and open', (t) async {
      final remote = FakeRemote();
      var opened = 0;
      await pump(t, Scaffold(body: Column(children: [const Spacer(), RemoteMiniBar(remote: remote, onOpen: () => opened++)])));
      expect(find.byTooltip('Pause'), findsNothing);
      remote
        ..pick(tvRow('a', 'Living room TV', ReceiverReach.wifi))
        ..show(const TvState(screen: 'home'));
      await t.pump();
      expect(find.textContaining('Living room TV'), findsNothing);
      remote.show(_playing);
      await t.pump();
      expect(find.text('CAR @ EDM'), findsOneWidget);
      expect(find.text('Playing on Living room TV'), findsOneWidget);
      await t.tap(find.byTooltip('Pause'));
      await t.tap(find.text('CAR @ EDM'));
      expect(remote.calls, ['pause']);
      expect(opened, 1);
    });

    testWidgets('sits on phone Home, opens the remote, and resume tells the hub', (t) async {
      SharedPreferences.setMockInitialValues({'username': 'marcus', 'secret': 's', 'base': 'https://example.invalid'});
      final prefs = await SharedPreferences.getInstance();
      final api = await Api.load(prefs, secrets: MemorySecrets({'device_token': 'wdt_test'}), auth: AuthClient(MockClient((_) async => http.Response('', 503))));
      final remote = FakeRemote()
        ..pick(tvRow('a', 'Living room TV', ReceiverReach.wifi))
        ..show(_playing);
      await pump(t, Shell(api: api, onSignOut: (_) {}, remote: remote));
      await t.pump(const Duration(seconds: 1));
      addTearDown(() => t.pumpWidget(const SizedBox()));
      expect(find.byType(RemoteMiniBar), findsOneWidget);
      expect(find.text('Playing on Living room TV'), findsOneWidget);

      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      expect(remote.calls, ['networkChanged']);

      await t.tap(find.text('Playing on Living room TV'));
      await t.pumpAndSettle();
      expect(find.byType(RemoteScreen), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('Guide'));
      await t.pump();
      expect(find.byType(RemoteMiniBar), findsNothing);
    });
  });

  group('Watch on… entry points', () {
    testWidgets('game sheet: each broadcast has a Watch on button; play still plays', (t) async {
      final g = Game('EDM @ VAN', [ch('1', 'EDM @ VAN', 'SN (home feed)'), ch('2', 'EDM @ VAN', 'TSN (away feed)')], null, null, true, null);
      final played = <String>[], cast = <String>[];
      await pump(t, Scaffold(body: GameSheet(g, onPlay: (c) => played.add(c.id), onCast: (c) => cast.add(c.id))));
      await t.scrollUntilVisible(find.byTooltip('Watch TSN (away feed) on a TV'), 200, scrollable: find.byType(Scrollable).first);
      await t.tap(find.byTooltip('Watch TSN (away feed) on a TV'));
      await t.tap(find.text('SN (home feed)'));
      expect(cast, ['2']);
      expect(played, ['1']);
    });

    testWidgets('game sheet without a remote has no Watch on button', (t) async {
      final g = Game('EDM @ VAN', [ch('1', 'EDM @ VAN', 'SN')], null, null, true, null);
      await pump(t, Scaffold(body: GameSheet(g, onPlay: (_) {})));
      expect(find.byTooltip('Watch SN on a TV'), findsNothing);
    });

    testWidgets('player controls: Watch on… button only when offered', (t) async {
      var cast = 0;
      Widget controls({VoidCallback? onCast}) => AlwaysDark(
            child: Scaffold(
              body: PhonePlayerControls(
                channel: ch('1', 'EDM @ VAN', 'SN'), index: 0, count: 1, feeds: const [], ready: true, playing: true,
                position: Duration.zero, duration: Duration.zero,
                onBack: () {}, onPlayPause: () {}, onBack10: () {}, onForward10: () {}, onLive: () {}, onOptions: () {}, onRetry: () {},
                onSeek: (_) {}, onFeed: (_) {}, onCast: onCast,
              ),
            ),
          );
      await pump(t, controls(), size: const Size(844, 390));
      expect(find.bySemanticsLabel('Watch on…'), findsNothing);
      await pump(t, controls(onCast: () => cast++), size: const Size(844, 390));
      await t.tap(find.bySemanticsLabel('Watch on…'));
      expect(cast, 1);
    });
  });

  group('Home: TV chip and Watch on button', () {
    testWidgets('chip names the Wi-Fi TV, opens and dismisses; hidden while a TV is picked or none is on Wi-Fi', (t) async {
      final remote = FakeRemote()..tvs = [tvRow('a', 'Living Room TV', ReceiverReach.wifi), tvRow('b', 'Den', ReceiverReach.internet)];
      var opened = 0, dismissed = 0;
      await pump(t, Scaffold(body: TvAvailableChip(remote: remote, onOpen: () => opened++, onDismiss: () => dismissed++)));
      expect(find.text('Living Room TV available'), findsOneWidget);
      await t.tap(find.text('Living Room TV available'));
      await t.tap(find.byTooltip('Dismiss'));
      expect((opened, dismissed), (1, 1));
      remote.pick(remote.tvs.first);
      await t.pump();
      expect(find.text('Living Room TV available'), findsNothing);
      remote
        ..picked = null
        ..tvs = [tvRow('b', 'Den', ReceiverReach.internet)]
        ..notifyListeners();
      await t.pump();
      expect(find.textContaining('available'), findsNothing);
    });

    testWidgets('chip counts several Wi-Fi TVs', (t) async {
      final remote = FakeRemote()..tvs = [tvRow('a', 'Living Room TV', ReceiverReach.wifi), tvRow('b', 'Den', ReceiverReach.wifi)];
      await pump(t, Scaffold(body: TvAvailableChip(remote: remote, onOpen: () {}, onDismiss: () {})));
      expect(find.text('2 TVs available'), findsOneWidget);
    });

    testWidgets('Watch on button: accent and "Connected to" while a TV is connected', (t) async {
      final remote = FakeRemote();
      var taps = 0;
      await pump(t, Scaffold(body: CastButton(remote: remote, onPressed: () => taps++)));
      await t.tap(find.byTooltip('Watch on another device'));
      expect(taps, 1);
      remote.pick(tvRow('a', 'Living Room TV', ReceiverReach.wifi));
      await t.pump();
      expect(find.byTooltip('Connected to Living Room TV'), findsOneWidget);
      final icon = t.widget<Icon>(find.byType(Icon));
      expect(icon.color, WatchyColors.dark.accent);
    });
  });
}
