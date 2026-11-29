// Stats page (Direction B "Spotlight board"): parsers, formats and the view at desktop, tablet and
// phone widths against the fixtures in ../tests/fixtures/stats_*.json (shape of watchy PR #21).
// Screenshots: flutter test --run-skipped --update-goldens test/stats_test.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:watchy_core/auth.dart' show ApiException, AuthException;
import 'package:watchy_core/desktop_home.dart';
import 'package:watchy_core/nav.dart';
import 'package:watchy_core/stats.dart';
import 'package:watchy_core/stats_view.dart';
import 'package:watchy_core/ui.dart';

Finder _rich(String s) => find.text(s, findRichText: true);

String _fixture(String name) => File('../tests/fixtures/$name').readAsStringSync();

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

/// Serves the fixtures; [calls] records each path.
StatsClient _client(List<String> calls, {int leadersStatus = 200, bool teamRoute = true}) => StatsClient(
      token: () => 'wdt_test',
      client: MockClient((r) async {
        calls.add('${r.url.path}${r.url.query.isEmpty ? '' : '?${r.url.query}'}');
        expect(r.headers['Authorization'], 'Bearer wdt_test');
        final p = r.url.path;
        final body = switch (p) {
          '/api/stats/leaders' when leadersStatus == 200 => _fixture('stats_leaders.json'),
          '/api/stats/team/EDM' when teamRoute => _fixture('stats_team_EDM.json'),
          '/api/stats/table' => _fixture('stats_table_${r.url.queryParameters['entity']}.json'),
          _ => null,
        };
        return body == null ? http.Response('{"error":"nope"}', p == '/api/stats/leaders' ? leadersStatus : 404) : http.Response.bytes(utf8.encode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );

void main() {
  group('parsing and formats', () {
    test('leaders: season, game type and every board in order', () {
      final l = StatsLeaders.parse(jsonDecode(_fixture('stats_leaders.json')) as Map);
      expect(l.season, '2026–27');
      expect(l.gameType, 'Regular season');
      expect(l.boards.length, 10);
      final first = l.boards['leaders.skaters.points']!.first;
      expect((first.rank, first.first, first.last, first.team, first.position, first.value), ('1', 'Connor', 'McDavid', 'EDM', 'C', 62));
      expect(first.shortName, 'C. McDavid');
      expect(l.boards['leaders.skaters.points']![6].rank, 'T7');
    });

    test('the admin flat shape and camelCase fields parse too', () {
      final l = StatsLeaders.parse({
        'leaders': [
          {'board': 'leaders.goalies.gaa', 'rank': '1', 'playerId': 1, 'firstName': {'default': 'Linus'}, 'lastName': {'default': 'Ullmark'}, 'teamAbbrev': 'ott', 'value': 1.66},
        ],
      });
      final e = l.boards['leaders.goalies.gaa']!.single;
      expect((e.first, e.last, e.team, e.value), ('Linus', 'Ullmark', 'OTT', 1.66));
      final w = Leader.fromJson({'rank': 'T2', 'first_name': null, 'last_name': 'Gustavsson', 'full_name': 'Filip Gustavsson', 'team_abbrev': 'MIN', 'value': 14})!;
      expect((w.first, w.last), ('Filip', 'Gustavsson'));
      expect(formatValue('leaders.goalies.gaa', 2.61675), '2.62');
      expect(formatValue('leaders.goalies.savepct', 0.91904), '.919');
    });

    test('values as nhl.com shows them', () {
      expect(formatValue('leaders.goalies.gaa', 2.1), '2.10');
      expect(formatValue('leaders.goalies.savepct', .9254), '.925');
      expect(formatValue('leaders.skaters.plusminus', 26), '+26');
      expect(formatValue('leaders.skaters.plusminus', -3), '-3');
      expect(formatValue('leaders.skaters.points', 62), '62');
      expect(formatValue('leaders.skaters.points', null), '–');
      expect([ordinal('1'), ordinal('2'), ordinal('T2'), ordinal('3'), ordinal('11'), ordinal('22'), ordinal('113')], ['1st', '2nd', 'T2nd', '3rd', '11th', '22nd', '113th']);
      expect(seasonLabel(20262027), '2026–27');
    });

    test('table rows flatten their stats; ties share a rank', () {
      final t = StatsTable.parse(jsonDecode(_fixture('stats_table_skater.json')) as Map);
      final pts = skaterColumns.firstWhere((c) => c.id == 'pts');
      final r = t.rows.first;
      expect((rowFirst(r), rowLast(r), rowTeam(r), rowPosition(r), pts.read(r)), ('Connor', 'McDavid', 'EDM', 'C', 62));
      expect(skaterColumns.firstWhere((c) => c.id == 'toi').show(r), '23:49');
      expect(skaterColumns.firstWhere((c) => c.id == 'spct').show(r), '21.1');
      expect(skaterColumns.firstWhere((c) => c.id == 'pm').show(r), '+26');
      final sorted = [...t.rows]..sort((a, b) => pts.read(b)!.compareTo(pts.read(a)!));
      expect(tableRanks(sorted, pts).take(12).toList(), ['1', '2', '3', '4', '5', '6', 'T7', 'T7', 'T7', 'T7', 'T11', 'T11']);
      expect(rowTeam({'teamAbbrevs': 'TOR, EDM'}), 'EDM');
      expect(rowRookie(t.rows.firstWhere((r) => rowLast(r) == 'Connelly')), isTrue);
    });

    test('team panel: server ranks, else the team on the top-10 boards', () async {
      final calls = <String>[];
      final team = await _client(calls).team('EDM');
      expect(team!.map((t) => (t.board, t.leader.last, t.leader.rank)), contains(('leaders.goalies.shutouts', 'Jarry', 'T2')));
      expect(team.any((t) => t.board == 'leaders.rookies.points'), isFalse); // entry null: no row
      expect(await _client(calls, teamRoute: false).team('EDM'), isNull);
      final l = StatsLeaders.parse(jsonDecode(_fixture('stats_leaders.json')) as Map);
      expect(teamFromBoards(l, 'EDM').map((t) => t.leader.last).take(2), ['McDavid', 'Draisaitl']);
    });

    test('client errors: 401 is a sign-out, 404 says stats are not there yet', () async {
      await expectLater(_client([], leadersStatus: 401).leaders(), throwsA(isA<AuthException>()));
      await expectLater(_client([], leadersStatus: 404).leaders(), throwsA(isA<ApiException>().having((e) => e.message, 'message', "Stats aren't available yet.")));
    });
  });

  group('view', () {
    setUpAll(() async {
      await _font('PTSans', ['assets/fonts/PTSans-Regular.ttf', 'assets/fonts/PTSans-Bold.ttf']);
      await _font('BarlowCondensed', ['assets/fonts/BarlowCondensed-SemiBold.ttf']);
      await _font('Anxler', ['assets/fonts/anxler.ttf']);
      await _font('Phosphor', ['assets/fonts/Phosphor-Regular.ttf']);
    });

    /// The view inside the Shell's frame for [size]: desktop header, or the wordmark row and bottom nav.
    Future<List<String>> pump(WidgetTester t, Size size, {String? favourite = 'EDM', Brightness b = Brightness.dark}) async {
      t.view.physicalSize = size * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final calls = <String>[];
      final client = _client(calls);
      final form = FormFactor.forWidth(size.width);
      bool table = false;
      await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: watchyTheme(b),
        builder: (context, child) => Theme(data: Theme.of(context).copyWith(extensions: [WatchyType.forWidth(MediaQuery.sizeOf(context).width), WatchyColors.of(context)]), child: child!),
        home: StatefulBuilder(builder: (context, set) {
          final view = StatsView(client: client, favourite: favourite, onTableChanged: (v) => set(() => table = v));
          if (!form.touch) {
            return Scaffold(
              body: Column(children: [
                DesktopHeader(home: false, stats: true, onStats: () {}, solid: true, onHome: () {}, onGuide: () {}, onRefresh: () {}, onSettings: () {}, onSignOut: () {}, onUpdate: () {}, username: 'marcus'),
                Expanded(child: view),
              ]),
            );
          }
          return Scaffold(
            extendBody: true,
            body: SafeArea(
              bottom: false,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (!(table && form == FormFactor.phone))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 8, 6),
                    child: Row(children: [const Wordmark(size: 26), const Spacer(), IconButton(onPressed: () {}, icon: const Icon(IconData(0xe036, fontFamily: 'Phosphor'), size: 24))]),
                  ),
                Expanded(child: view),
              ]),
            ),
            bottomNavigationBar: BottomNav(selected: statsTab, onSelect: (_) {}),
          );
        }),
      ));
      await t.pumpAndSettle();
      return calls;
    }

    Future<void> shot(String name) => expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/stats_$name.png'));

    testWidgets('desktop: rail, podium, ranks 4-10 and the Oilers panel', (t) async {
      final calls = await pump(t, const Size(1280, 800));
      expect(calls, ['/api/stats/leaders', '/api/stats/team/EDM']);
      expect(find.text('Points leaders'), findsOneWidget);
      expect(find.text('Oilers leaders'), findsOneWidget);
      expect(find.text('Stats'), findsOneWidget); // header tab
      expect(find.text('Full stats table'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^#1 Connor McDavid, Oilers, 62 PTS, your team$')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^4 Evan Bouchard, EDM, 45 PTS, your team$')), findsOneWidget);
      expect(find.text('T2nd in NHL'), findsOneWidget); // Jarry, shutouts

      await t.tap(find.bySemanticsLabel('Goals').first);
      await t.pumpAndSettle();
      expect(find.text('Goals leaders'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^#1 Leon Draisaitl')), findsOneWidget);
    });

    testWidgets('desktop: the table sorts, filters and searches', (t) async {
      final calls = await pump(t, const Size(1280, 800));
      await t.tap(find.bySemanticsLabel('Table').first);
      await t.pumpAndSettle();
      expect(calls.last, '/api/stats/table?entity=skater&limit=500&offset=0');
      expect(find.text('Skater stats'), findsOneWidget);
      expect(_rich('Connor McDavid'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Defence'));
      await t.pumpAndSettle();
      expect(_rich('Connor McDavid'), findsNothing);
      expect(_rich('Evan Bouchard'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('All skaters'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'hug');
      await t.pumpAndSettle();
      expect(_rich('Jack Hughes'), findsOneWidget);
      expect(_rich('Quinn Hughes'), findsOneWidget);
      expect(_rich('Connor McDavid'), findsNothing);
      await t.enterText(find.byType(TextField), '');
      await t.tap(find.bySemanticsLabel('Sort by G'));
      await t.pumpAndSettle();
      // Goals: Draisaitl 25 first.
      final first = t.getTopLeft(_rich('Leon Draisaitl')).dy;
      expect(first, lessThan(t.getTopLeft(_rich('Connor McDavid')).dy));
    });

    testWidgets('goalie boards open the goalie table', (t) async {
      final calls = await pump(t, const Size(1280, 800));
      await t.tap(find.bySemanticsLabel('GAA'));
      await t.pumpAndSettle();
      expect(find.text('Goals against average leaders'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^#1 Linus Ullmark, Senators, 1.66 GAA$')), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Full stats table'));
      await t.pumpAndSettle();
      expect(calls.last, startsWith('/api/stats/table?entity=goalie'));
      expect(find.text('Goalie stats'), findsOneWidget);
      expect(find.text('.927'), findsOneWidget);
    });

    testWidgets('phone: chips, podium, team strip and the table with its own title bar', (t) async {
      await pump(t, const Size(390, 844));
      expect(find.text('Points leaders'), findsNothing); // no title on phones
      expect(find.text('Oilers: '), findsNothing); // rich text
      expect(find.bySemanticsLabel(RegExp(r'^Oilers: McDavid 1st · Draisaitl 2nd · Bouchard 4th')), findsOneWidget);
      await t.tap(find.bySemanticsLabel(RegExp(r'^Oilers: ')));
      await t.pumpAndSettle();
      expect(find.text('Oilers leaders'), findsOneWidget);
      await t.tapAt(const Offset(195, 40));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('Goalies'));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp(r'^#1 Jesper Wallstedt')), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Skaters'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('Table'));
      await t.pumpAndSettle();
      expect(find.text('Skater stats'), findsOneWidget);
      expect(find.byType(Wordmark), findsNothing);
      await t.tap(find.byTooltip('Back to leaders'));
      await t.pumpAndSettle();
      expect(find.byType(Wordmark), findsOneWidget);
    });

    testWidgets('no favourite team: no panel or strip', (t) async {
      final calls = await pump(t, const Size(390, 844), favourite: null);
      expect(calls, ['/api/stats/leaders']);
      expect(find.bySemanticsLabel(RegExp(r'^Oilers')), findsNothing);
    });

    testWidgets('stats not there yet: a message with Try again', (t) async {
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(theme: watchyTheme(), home: Scaffold(body: StatsView(client: _client([], leadersStatus: 404)))));
      await t.pumpAndSettle();
      expect(find.text("Stats aren't available yet."), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    // Screenshots for review (Figma 61:2, 62:2, 63:2, 64:2, 65:2), skipped by default like the other goldens.
    for (final (name, size, table, b) in [
      ('desktop', const Size(1280, 800), false, Brightness.dark),
      ('desktop_table', const Size(1280, 800), true, Brightness.dark),
      ('desktop_light', const Size(1280, 800), false, Brightness.light),
      ('tablet', const Size(834, 1194), false, Brightness.dark),
      ('phone', const Size(390, 844), false, Brightness.dark),
      ('phone_table', const Size(390, 844), true, Brightness.dark),
    ]) {
      testWidgets('screenshot $name', tags: ['golden'], (t) async {
        await pump(t, size, b: b);
        if (name == 'desktop') {
          await t.tap(find.bySemanticsLabel('Goals').first);
          await t.pumpAndSettle();
        }
        if (table) {
          await t.tap(find.bySemanticsLabel(RegExp(r'^(Table|Full stats table)$')).first);
          await t.pumpAndSettle();
        }
        await shot(name);
      });
    }
  });
}
