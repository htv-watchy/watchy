import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchy_core/models.dart';
import 'package:watchy_core/player_controls.dart';
import 'package:watchy_core/ui.dart';

const _s = Duration(seconds: 1);

Channel _ch(String id, String provider) => Channel(
    id: id,
    name: provider,
    game: 'EDM @ VAN',
    provider: provider,
    url: 'https://x/k/ch_$id/index.m3u8',
    away: 'Oilers',
    home: 'Canucks');

void main() {
  group('live edge', () {
    test('no seekable window counts as live',
        () => expect(atLiveEdge(Duration.zero, Duration.zero), isTrue));
    test('within 10 s of the end is live',
        () => expect(atLiveEdge(_s * 95, _s * 100), isTrue));
    test('10 s or more behind is not live',
        () => expect(atLiveEdge(_s * 90, _s * 100), isFalse));
  });

  group('seekTarget', () {
    test(
        'back 10 s', () => expect(seekTarget(_s * 50, _s * 100, -10), _s * 40));
    test('never before the window',
        () => expect(seekTarget(_s * 4, _s * 100, -10), Duration.zero));
    test('never past the live edge',
        () => expect(seekTarget(_s * 95, _s * 100, 10), _s * 100));
    test('unknown window does not clamp forward',
        () => expect(seekTarget(_s * 5, Duration.zero, 10), _s * 15));
  });

  test('stream tags follow the feed', () {
    expect(streamTags(_ch('1', 'Sportsnet Canucks')), ['HOME']);
    expect(streamTags(_ch('2', 'TSN Oilers (away feed)')), ['AWAY']);
    expect(streamTags(_ch('3', 'ESPN+ (national feed)')), isEmpty);
  });

  test('touch layout on iOS and Android only', () {
    expect(touchPlatform('ios'), isTrue);
    expect(touchPlatform('android'), isTrue);
    for (final os in ['macos', 'windows', 'linux']) {
      expect(touchPlatform(os), isFalse);
    }
  });

  group('PhonePlayerControls', () {
    final feeds = [
      _ch('1', 'Sportsnet Canucks'),
      _ch('2', 'TSN Oilers (away feed)'),
      _ch('3', 'ESPN+ (national feed)')
    ];
    late List<String> calls;
    setUp(() => calls = []);

    Future<void> pump(WidgetTester t,
        {String? error,
        bool ready = true,
        bool playing = true,
        Duration pos = Duration.zero,
        Duration dur = Duration.zero,
        Size size = const Size(844, 390),
        Channel? channel}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: watchyTheme(Brightness.light, WatchyType.phone),
        home: Scaffold(
          body: AlwaysDark(
            child: PhonePlayerControls(
              channel: channel ?? feeds[0],
              index: 0,
              count: 3,
              feeds: feeds,
              error: error,
              ready: ready,
              playing: playing,
              position: pos,
              duration: dur,
              onBack: () => calls.add('back'),
              onPlayPause: () => calls.add('playPause'),
              onBack10: () => calls.add('-10'),
              onForward10: () => calls.add('+10'),
              onLive: () => calls.add('live'),
              onOptions: () => calls.add('options'),
              onRetry: () => calls.add('retry'),
              onSeek: (d) => calls.add('seek'),
              onFeed: (c) => calls.add('feed ${c.id}'),
            ),
          ),
        ),
      ));
    }

    testWidgets('shows title, provider and position in the queue', (t) async {
      await pump(t);
      expect(find.text('EDM @ VAN'), findsOneWidget);
      expect(find.text('Sportsnet Canucks  ·  1/3'), findsOneWidget);
      expect(find.text('LIVE'), findsNWidgets(2)); // badge + live edge
    });

    const coded = Channel(id: '9', name: 'SN', game: 'EDM @ VAN', provider: 'SN', url: 'https://x/k/ch_9/index.m3u8', away: 'EDM', home: 'VAN');

    testWidgets('a phone keeps the three-letter name in the title', (t) async {
      await pump(t, channel: coded);
      expect(find.text('EDM @ VAN'), findsOneWidget);
      expect(find.text('Oilers @ Canucks'), findsNothing);
    });

    testWidgets('a tablet shows team nicknames in the title', (t) async {
      await pump(t, size: const Size(1194, 834), channel: coded);
      expect(find.text('Oilers @ Canucks'), findsOneWidget);
      expect(find.text('EDM @ VAN'), findsNothing);
    });

    testWidgets('buttons report back', (t) async {
      await pump(t, pos: _s * 40, dur: _s * 100);
      await t.tap(find.bySemanticsLabel('Back'));
      await t.tap(find.bySemanticsLabel('Pause'));
      await t.tap(find.bySemanticsLabel('Back 10 seconds'));
      await t.tap(find.bySemanticsLabel('Forward 10 seconds'));
      await t.tap(find.bySemanticsLabel('Stream format'));
      await t.tap(find.bySemanticsLabel('Go to live'));
      await t.tap(find.text('TSN Oilers'));
      expect(calls,
          ['back', 'playPause', '-10', '+10', 'options', 'live', 'feed 2']);
    });

    testWidgets('forward 10 s is off at the live edge', (t) async {
      await pump(t, pos: _s * 98, dur: _s * 100);
      await t.tap(find.bySemanticsLabel('Forward 10 seconds'),
          warnIfMissed: false);
      expect(calls, isEmpty);
      expect(find.bySemanticsLabel('At live edge'), findsOneWidget);
    });

    testWidgets('feed chips show HOME and AWAY tags', (t) async {
      await pump(t);
      expect(find.text('HOME'), findsOneWidget);
      expect(find.text('AWAY'), findsOneWidget);
    });

    testWidgets('an error swaps play controls for retry', (t) async {
      await pump(t, error: 'Stream unavailable', ready: false);
      expect(find.text('Stream unavailable'), findsOneWidget);
      expect(find.bySemanticsLabel('Pause'), findsNothing);
      await t.tap(find.bySemanticsLabel('Retry'));
      expect(calls, ['retry']);
    });

    testWidgets('one feed shows no chips', (t) async {
      t.view.physicalSize = const Size(844, 390);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PhonePlayerControls(
            channel: feeds[2],
            index: 0,
            count: 1,
            feeds: [feeds[2]],
            ready: true,
            playing: false,
            position: Duration.zero,
            duration: Duration.zero,
            onBack: () {},
            onPlayPause: () {},
            onBack10: () {},
            onForward10: () {},
            onLive: () {},
            onOptions: () {},
            onRetry: () {},
            onSeek: (_) {},
            onFeed: (_) {},
          ),
        ),
      ));
      expect(find.text('ESPN+'), findsOneWidget); // only in the subtitle
      expect(find.bySemanticsLabel('Play'), findsOneWidget);
    });
  });
}
