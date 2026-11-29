import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchy_core/api.dart';
import 'package:watchy_core/desktop_home.dart';
import 'package:watchy_core/game_sheet.dart';
import 'package:watchy_core/home.dart';
import 'package:watchy_core/models.dart';
import 'package:watchy_core/settings.dart';
import 'package:watchy_core/ui.dart';

Channel ch(String id, String game, String provider) {
  final m = RegExp(r'^(\S+) @ (\S+)$').firstMatch(game);
  return Channel(id: id, name: '$game · $provider', game: game, provider: provider, url: 'u$id', away: m?[1], home: m?[2]);
}

Game game(String title, List<Channel> feeds, {bool live = true, DateTime? start, DateTime? end}) => Game(title, feeds, start, end, live, null);

void main() {
  final now = DateTime(2026, 11, 28, 19, 30);

  test('game name uses team codes, else the playlist name', () {
    expect(gameName(game('EDM @ VAN', [ch('1', 'EDM @ VAN', 'SN')])), 'EDM @ VAN');
    expect(gameName(game('Main event', [ch('1', 'Main event', 'SN')])), 'Main event');
  });

  test('when label: today, tomorrow, then weekday', () {
    expect(whenLabel(DateTime(2026, 11, 28, 20), now), '8:00 PM');
    expect(whenLabel(DateTime(2026, 11, 29, 22), now), 'Tomorrow, 10:00 PM');
    expect(whenLabel(DateTime(2026, 12, 5, 19), now), 'Sat, 7:00 PM');
  });

  test('progress only for live games with times, clamped', () {
    final s = DateTime(2026, 11, 28, 19), e = DateTime(2026, 11, 28, 21);
    expect(gameProgress(game('g', [ch('1', 'g', 'SN')], start: s, end: e), now), closeTo(.25, .001));
    expect(gameProgress(game('g', [ch('1', 'g', 'SN')], start: s, end: e, live: false), now), isNull);
    expect(gameProgress(game('g', [ch('1', 'g', 'SN')]), now), isNull);
    expect(gameProgress(game('g', [ch('1', 'g', 'SN')], start: s, end: s.add(const Duration(minutes: 10))), now), 1);
  });

  test('feed label names the home or away call', () {
    expect(feedLabel(ch('1', 'EDM @ VAN', 'SN')), 'Canucks call');
    expect(feedLabel(ch('1', 'EDM @ VAN', 'TSN (away feed)')), 'Oilers call');
    expect(feedLabel(ch('1', 'EDM @ VAN', 'ESPN+ (national feed)')), isNull);
  });

  test('stream tags: HOME / AWAY and a language code unless English', () {
    List<String> tags(String provider) => ch('1', 'EDM @ VAN', provider).tags;
    expect(tags('SN West'), ['HOME']);
    expect(tags('ESPN+ (away feed)'), ['AWAY']);
    expect(tags('TVA Sports (french)'), ['FR']);
    expect(tags('Nova Sport 2 (czech)'), ['CS']);
    expect(tags('TSN (national feed)'), isEmpty);
    expect(streamTags(ch('1', 'MTL @ TOR', 'TVA Sports'), role: 'french'), ['HOME', 'FR']);
    expect(streamTags(ch('1', 'MTL @ TOR', 'RDS (away feed)'), role: 'french'), ['AWAY', 'FR']);
    expect(streamName('ESPN+ (away feed)'), 'ESPN+');
    expect(Channel(id: '1', name: 'CAR @ EDM', game: 'CAR @ EDM', provider: 'Main feed', url: 'u').tags, isEmpty);
  });

  group('favourite team first', () {
    final soon = DateTime.now().add(const Duration(hours: 1));
    final a = game('NYI @ PHI', [ch('1', 'NYI @ PHI', 'SN')]), b = game('UTA @ DAL', [ch('2', 'UTA @ DAL', 'SN')]);
    final oilersLive = game('EDM @ SEA', [ch('3', 'EDM @ SEA', 'SN')]);
    final oilersNext = game('CGY @ EDM', [ch('4', 'CGY @ EDM', 'SN')], live: false, start: soon);
    final oilersLater = game('EDM @ VAN', [ch('5', 'EDM @ VAN', 'SN')], live: false, start: soon.add(const Duration(days: 1)));

    test('hero leads with the team\'s live game, then the usual live games', () {
      expect(featuredGames([a, b, oilersLive, oilersNext], 'EDM'), [oilersLive, a, b]);
    });

    test('no live team game: the team\'s next game leads', () {
      expect(featuredGames([a, b, oilersNext, oilersLater], 'EDM'), [oilersNext, a, b]);
    });

    test('no team, or no team game: usual order, at most 4', () {
      final many = [a, b, oilersLive, game('X @ Y', [ch('6', 'X @ Y', 'SN')]), game('P @ Q', [ch('7', 'P @ Q', 'SN')])];
      expect(featuredGames(many, null), many.take(4).toList());
      expect(featuredGames([a, b], 'TOR'), [a, b]);
    });
  });

  group('phone Home', () {
    late SharedPreferences prefs;
    final games = [
      game('EDM @ VAN', [ch('1', 'EDM @ VAN', 'SN (home feed)'), ch('2', 'EDM @ VAN', 'TSN (away feed)')]),
      game('NYR @ BOS', [ch('3', 'NYR @ BOS', 'ESPN+')], live: false, start: DateTime.now().add(const Duration(hours: 1)), end: DateTime.now().add(const Duration(hours: 4))),
    ];

    Future<List<Channel>> pump(WidgetTester t, {String? team, Size size = const Size(390, 844)}) async {
      SharedPreferences.setMockInitialValues({if (team != null) FavouriteTeam.key: team});
      prefs = await SharedPreferences.getInstance();
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final played = <Channel>[];
      await t.pumpWidget(MaterialApp(
        theme: watchyTheme(Brightness.dark),
        builder: (context, child) => Theme(data: Theme.of(context).copyWith(extensions: [WatchyType.forWidth(MediaQuery.sizeOf(context).width), WatchyColors.of(context)]), child: child!),
        home: Scaffold(body: HomeView(games: games, onPlay: played.add, prefs: prefs)),
      ));
      await t.pump();
      return played;
    }

    testWidgets('shows the hero and the Live now and Up next rails, no team rail without a favourite', (t) async {
      await pump(t);
      expect(find.byType(TouchHome), findsOneWidget);
      expect(find.text('Live now'), findsWidgets);
      expect(find.text('Up next'), findsOneWidget);
      expect(find.text('Canucks'), findsNothing);
    });

    testWidgets('favourite team adds its rail', (t) async {
      await pump(t, team: 'VAN');
      await t.scrollUntilVisible(find.text('Canucks'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Canucks'), findsOneWidget);
    });

    testWidgets('favourite team: its row sits above Live now and its game leads the hero', (t) async {
      await pump(t, team: 'BOS');
      final scroll = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.text('Bruins'), 200, scrollable: scroll);
      await t.scrollUntilVisible(find.text('Live now').last, 200, scrollable: scroll);
      expect(t.getRect(find.text('Bruins')).top, lessThan(t.getRect(find.text('Live now').last).top));
      await t.drag(scroll, const Offset(0, 3000));
      await t.pumpAndSettle();
      expect(find.descendant(of: find.byType(PageView), matching: find.text('NYR @ BOS')), findsOneWidget);
    });

    testWidgets('hero Watch plays the first broadcast', (t) async {
      final played = await pump(t);
      await t.tap(find.text('Watch'));
      expect(played.map((c) => c.id), ['1']);
    });

    testWidgets('rail card opens the game sheet; a broadcast row plays it and closes the sheet', (t) async {
      final played = await pump(t);
      await t.tap(find.text('Broadcasts'));
      await t.pumpAndSettle();
      expect(find.byType(GameSheet), findsOneWidget);
      expect(find.text('CHOOSE A BROADCAST'), findsOneWidget);
      expect(find.byType(BroadcastRow), findsNWidgets(2));
      expect(find.text('Plays in Auto format. You can change it in Settings.'), findsOneWidget);
      await t.tap(find.byType(BroadcastRow).last);
      await t.pumpAndSettle();
      expect(played.map((c) => c.id), ['2']);
      expect(find.byType(GameSheet), findsNothing);
    });

    testWidgets('tablet opens the game sheet as a dialog', (t) async {
      await pump(t, size: const Size(834, 1194));
      await t.tap(find.byType(RailCard).first);
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(GameSheet), findsOneWidget);
    });

    // v2.0.1 on an iPhone showed the desktop row squeezed to one letter per line (all games upcoming).
    for (final w in [320.0, 375.0, 390.0, 430.0]) {
      testWidgets('phone ${w.toInt()} wide: hero and rails fit, no desktop rows, no overflow', (t) async {
        final upcoming = [
          for (final (i, g) in ['MTL @ VGK', 'NYR @ BOS', 'SEA @ LAK'].indexed)
            game(g, [for (var k = 0; k < 4; k++) ch('$i$k', g, 'Feed $k')], live: false, start: DateTime.now().add(Duration(hours: i + 1)), end: DateTime.now().add(Duration(hours: i + 4))),
        ];
        SharedPreferences.setMockInitialValues({});
        prefs = await SharedPreferences.getInstance();
        t.view.physicalSize = Size(w * 3, 844 * 3);
        t.view.devicePixelRatio = 3;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(
          theme: watchyTheme(Brightness.dark),
          builder: (context, child) => Theme(data: Theme.of(context).copyWith(extensions: [WatchyType.forWidth(MediaQuery.sizeOf(context).width), WatchyColors.of(context)]), child: child!),
          home: Scaffold(body: HomeView(games: upcoming, onPlay: (_) {}, prefs: prefs)),
        ));
        await t.pump();
        expect(t.takeException(), isNull);
        expect(find.byType(TouchHome), findsOneWidget);
        final title = t.getRect(find.text('MTL @ VGK').first);
        expect(title.left, greaterThanOrEqualTo(0));
        expect(title.right, lessThanOrEqualTo(w));
        expect(title.height, lessThanOrEqualTo(90)); // at most two 28 px lines, not a letter per line
        expect(find.text('Up next'), findsOneWidget);
        expect(t.getRect(find.byType(RailCard).first).width, 240);
      });
    }

    testWidgets('phone hero: 16:9 art across the top of the card, the info below it', (t) async {
      await pump(t);
      final card = t.getRect(find.byType(PageView));
      final art = t.getRect(find.descendant(of: find.byType(PageView), matching: find.byType(AspectRatio)).first);
      expect(art.top, card.top);
      expect(art.width / art.height, closeTo(16 / 9, .01));
      expect(t.getRect(find.descendant(of: find.byType(PageView), matching: find.text('EDM @ VAN'))).top, greaterThan(art.bottom));
      expect(t.getRect(find.widgetWithText(FilledButton, 'Watch')).top, greaterThan(art.bottom));
    });

    testWidgets('desktop keeps the list Home', (t) async {
      await pump(t, size: const Size(1440, 900));
      expect(find.byType(TouchHome), findsNothing);
    });

    testWidgets('desktop: web-style hero and rows, no touch Home', (t) async {
      await pump(t, size: const Size(1440, 900));
      expect(find.byType(DesktopHome), findsOneWidget);
      expect(find.byType(DesktopHero), findsOneWidget);
      // The live game leads the hero; Live now, then Starting soon.
      expect(find.descendant(of: find.byType(DesktopHero), matching: find.text('EDM @ VAN')), findsOneWidget);
      expect(find.text('Live now'), findsOneWidget);
      expect(find.text('Starting soon'), findsOneWidget);
      expect(t.getRect(find.text('Live now')).top, lessThan(t.getRect(find.text('Starting soon')).top));
      expect(find.byType(GameCard), findsNWidgets(2));
      expect(t.takeException(), isNull);
    });
  });

  group('desktop Home', () {
    final start = DateTime.now().subtract(const Duration(minutes: 30));
    final games = [
      game('SJS @ COL', [ch('1', 'SJS @ COL', 'Altitude'), ch('2', 'SJS @ COL', 'ESPN+')], start: start, end: start.add(const Duration(hours: 3))),
      game('ANA @ LAK', [ch('3', 'ANA @ LAK', 'KCOP-13 (away feed)')], start: start, end: start.add(const Duration(hours: 3))),
      game('EDM @ SEA', [ch('4', 'EDM @ SEA', 'SN West (away feed)'), ch('5', 'EDM @ SEA', 'KONG')], start: start, end: start.add(const Duration(hours: 3))),
      game('NYR @ BOS', [ch('6', 'NYR @ BOS', 'ESPN+')], live: false, start: DateTime.now().add(const Duration(hours: 1)), end: DateTime.now().add(const Duration(hours: 4))),
    ];

    Future<List<Channel>> pump(WidgetTester t, {String? team}) async {
      SharedPreferences.setMockInitialValues({if (team != null) FavouriteTeam.key: team});
      final prefs = await SharedPreferences.getInstance();
      t.view.physicalSize = const Size(1440, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final played = <Channel>[];
      await t.pumpWidget(MaterialApp(
        theme: watchyTheme(Brightness.dark),
        home: Scaffold(body: HomeView(games: games, onPlay: played.add, prefs: prefs)),
      ));
      await t.pump();
      return played;
    }

    Finder inHero(String s) => find.descendant(of: find.byType(DesktopHero), matching: find.text(s));

    testWidgets('favourite team: its row comes first and its game leads the hero', (t) async {
      await pump(t, team: 'EDM');
      expect(inHero('EDM @ SEA'), findsOneWidget);
      final team = t.getRect(find.text('Oilers')).top;
      expect(team, lessThan(t.getRect(find.text('Live now')).top));
    });

    testWidgets('no favourite: no team row, the first live game leads', (t) async {
      await pump(t);
      expect(find.text('Oilers'), findsNothing);
      expect(inHero('SJS @ COL'), findsOneWidget);
    });

    testWidgets('hero: badge and matchup, times and streams, Watch live and a chip per stream', (t) async {
      final played = await pump(t);
      expect(find.descendant(of: find.byType(DesktopHero), matching: find.text('LIVE')), findsOneWidget);
      expect(inHero('SJS @ COL'), findsOneWidget);
      expect(find.descendant(of: find.byType(DesktopHero), matching: find.textContaining('2 streams')), findsOneWidget);
      expect(find.descendant(of: find.byType(DesktopHero), matching: find.byType(StreamPill)), findsNWidgets(2));
      // The badge sits clear of the header's 130 px fade.
      expect(t.getRect(find.descendant(of: find.byType(DesktopHero), matching: find.byType(HeroTag))).top, greaterThanOrEqualTo(130));
      await t.tap(find.text('Watch live'));
      expect(played.single.id, '1');
      await t.tap(find.descendant(of: find.byType(DesktopHero), matching: find.text('ESPN+')));
      expect(played.last.id, '2');
    });

    testWidgets('hovering a card previews it in the hero; leaving puts the featured game back', (t) async {
      await pump(t);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      final card = find.ancestor(of: find.text('ANA @ LAK'), matching: find.byType(GameCard));
      await t.ensureVisible(card);
      await t.pumpAndSettle();
      await mouse.moveTo(t.getCenter(card));
      await t.pumpAndSettle();
      expect(inHero('ANA @ LAK'), findsOneWidget);
      await mouse.moveTo(const Offset(1430, 890));
      await t.pump(const Duration(milliseconds: 200));
      expect(inHero('ANA @ LAK'), findsOneWidget); // waits before resetting, so moving between cards doesn't flicker
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(inHero('SJS @ COL'), findsOneWidget);
    });

    testWidgets('clicking a card features it', (t) async {
      await pump(t);
      final card = find.ancestor(of: find.text('NYR @ BOS'), matching: find.byType(GameCard));
      await t.ensureVisible(card);
      await t.pumpAndSettle();
      await t.tap(card);
      await t.pumpAndSettle();
      expect(inHero('NYR @ BOS'), findsOneWidget);
      expect(find.text('Watch'), findsOneWidget); // not live yet
    });

    test('short durations read like the website', () {
      expect(shortDuration(const Duration(seconds: 20)), '<1m');
      expect(shortDuration(const Duration(minutes: 42)), '42m');
      expect(shortDuration(const Duration(hours: 1, minutes: 5)), '1h 05m');
    });
  });

  test('fixture playlist builds a named game', () {
    final channels = parseM3U(File('../tests/fixtures/playlist.m3u').readAsStringSync());
    expect(gameName(buildGames(channels, const []).first), 'CAR @ EDM');
  });

  group('desktop hero streams', () {
    const m = 'TOR @ CHI';
    // The game in the bug report: two HOME streams, no AWAY, five national feeds and a French one.
    final many = [
      ch('1', m, 'CHSN'),
      ch('2', m, 'SN+'),
      ch('3', m, 'NHL Network (national feed)'),
      ch('4', m, 'SN Ontario (national feed)'),
      ch('5', m, 'SN East (national feed)'),
      ch('6', m, 'SN Pacific (national feed)'),
      ch('7', m, 'SN West (national feed)'),
      ch('8', m, 'TVA Sports (french)'),
    ];

    test('picks: three or fewer streams are all shown', () {
      expect(heroPicks(many.take(3).toList()), many.take(3).toList());
    });

    test('picks: HOME then AWAY by tag, wherever they sit', () {
      final feeds = [many[2], many[7], ch('9', m, 'TSN4 (away feed)'), many[0]];
      expect(heroPicks(feeds).map((c) => c.id), ['1', '9']);
    });

    test('picks: a side with no tagged stream takes the next stream in order', () {
      expect(heroPicks(many).map((c) => c.id), ['1', '2']);
      final noHome = [many[2], ch('9', m, 'TSN4 (away feed)'), many[3], many[7]];
      expect(heroPicks(noHome).map((c) => c.id), ['3', '9']);
      expect(heroPicks([many[2], many[3], many[4], many[7]]).map((c) => c.id), ['3', '4']);
    });

    Future<List<Channel>> pumpHero(WidgetTester t, Game g) async {
      t.view.physicalSize = const Size(1440, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final played = <Channel>[];
      await t.pumpWidget(MaterialApp(
        theme: watchyTheme(Brightness.dark),
        home: Scaffold(body: SingleChildScrollView(child: DesktopHero(g, navHeight: 64, onPlay: played.add))),
      ));
      return played;
    }

    final pills = find.byType(StreamPill);
    Finder pill(String name) => find.descendant(of: pills, matching: find.text(name));

    testWidgets('more than three: Watch, HOME and AWAY picks, then "+N more" opens and closes the rest inline', (t) async {
      final played = await pumpHero(t, game(m, many));
      expect(find.text('Watch live'), findsOneWidget);
      expect(pills, findsNWidgets(2));
      expect(pill('CHSN'), findsOneWidget);
      expect(pill('SN+'), findsOneWidget);
      expect(find.text('+6 more'), findsOneWidget);

      await t.tap(find.text('+6 more'));
      await t.pump();
      expect(pills, findsNWidgets(8));
      expect(find.text('FR'), findsOneWidget); // language tags stay
      expect(find.text('Show less'), findsOneWidget);
      // The picks keep their place; the rest follow in feed order.
      expect([for (final e in pills.evaluate()) (e.widget as StreamPill).channel.id], ['1', '2', '3', '4', '5', '6', '7', '8']);
      await t.tap(pill('TVA Sports'));
      expect(played.single.id, '8');

      await t.tap(find.text('Show less'));
      await t.pump();
      expect(pills, findsNWidgets(2));
      expect(t.takeException(), isNull);
    });

    testWidgets('opening resets when the hero shows another game', (t) async {
      await pumpHero(t, game(m, many));
      await t.tap(find.text('+6 more'));
      await t.pump();
      expect(pills, findsNWidgets(8));
      await pumpHero(t, game('MTL @ OTT', [for (final c in many) ch('o${c.id}', 'MTL @ OTT', c.provider)]));
      expect(pills, findsNWidgets(2));
      expect(find.text('+6 more'), findsOneWidget);
    });

    testWidgets('three or fewer: every stream, no toggle', (t) async {
      await pumpHero(t, game(m, many.take(3).toList()));
      expect(pills, findsNWidgets(3));
      expect(find.byType(MoreStreamsPill), findsNothing);
    });
  });
}
