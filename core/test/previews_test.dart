import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchy_core/api.dart';
import 'package:watchy_core/auth.dart' show AuthClient;
import 'package:watchy_core/game_sheet.dart';
import 'package:watchy_core/home.dart';
import 'package:watchy_core/models.dart';
import 'package:watchy_core/ui.dart';

Channel ch(String id, String game, String provider) {
  final m = RegExp(r'^(\S+) @ (\S+)$').firstMatch(game);
  return Channel(id: id, name: '$game · $provider', game: game, provider: provider, url: 'u$id', away: m?[1], home: m?[2]);
}

Map<String, Object?> json(String away, String home, DateTime start, {String? streaks, String? notes}) => {
      'game_id': 1,
      'away': away,
      'home': home,
      'start': start.toUtc().toIso8601String(),
      'matchup': '$away at $home · Arena, City',
      'team_streaks': streaks,
      'player_notes': notes,
    };

Preview pv(String away, String home, DateTime start, {String? streaks, String? notes}) => Preview.fromJson(json(away, home, start, streaks: streaks, notes: notes))!;

void main() {
  final start = DateTime.now().add(const Duration(hours: 2));

  group('Preview.fromJson', () {
    test('reads the doc example', () {
      final p = Preview.fromJson({
        'game_id': 2026020427, 'away': 'EDM', 'home': 'SEA', 'start': '2026-11-29T03:00:00.000Z', 'venue': 'Climate Pledge Arena', 'city': 'Seattle',
        'matchup': 'Edmonton Oilers at Seattle Kraken · Climate Pledge Arena, Seattle',
        'team_streaks': 'The Oilers are winless in their last 5 games.', 'player_notes': null, 'updated_at': '2026-11-28T20:00:00.000Z',
      })!;
      expect((p.away, p.home, p.teamStreaks, p.playerNotes), ('EDM', 'SEA', 'The Oilers are winless in their last 5 games.', null));
      expect(p.start, DateTime.utc(2026, 11, 29, 3).toLocal());
      expect(p.start.isUtc, isFalse);
    });

    test('missing required fields or a bad start give null; blank lines count as none', () {
      expect(Preview.fromJson({'away': 'EDM', 'home': 'SEA', 'start': 'x', 'matchup': 'm'}), isNull);
      expect(Preview.fromJson({'away': 'EDM', 'start': '2026-11-29T03:00:00Z', 'matchup': 'm'}), isNull);
      expect(Preview.fromJson('nope'), isNull);
      expect(Preview.fromJson(json('EDM', 'SEA', start, streaks: '  '))!.teamStreaks, isNull);
    });
  });

  group('matching', () {
    final g = Game('EDM @ SEA', [ch('1', 'EDM @ SEA', 'SN')], start, null, false, null);

    test('same codes, the closest start wins', () {
      final near = pv('EDM', 'SEA', start.add(const Duration(minutes: 5))), far = pv('EDM', 'SEA', start.add(const Duration(days: 2)));
      expect(previewFor(g, [far, near, pv('SEA', 'EDM', start)]), same(near));
    });

    test('no match for other teams or a game without codes', () {
      expect(previewFor(g, [pv('SEA', 'EDM', start)]), isNull);
      expect(previewFor(Game('Main event', [ch('1', 'Main event', 'SN')], start, null, false, null), [pv('EDM', 'SEA', start)]), isNull);
    });

    test('buildGames attaches previews', () {
      final games = buildGames([ch('1', 'EDM @ SEA', 'SN'), ch('2', 'NYR @ BOS', 'SN')], const [], null, [pv('EDM', 'SEA', start)]);
      expect(games.firstWhere((x) => x.title == 'EDM @ SEA').preview?.home, 'SEA');
      expect(games.firstWhere((x) => x.title == 'NYR @ BOS').preview, isNull);
    });
  });

  group('GET /api/previews', () {
    Future<List<Preview>> call(Future<http.Response> Function(http.Request) h) => AuthClient(MockClient(h)).previews('tok');

    test('sends the device token and parses the list, skipping bad entries', () async {
      http.Request? sent;
      final got = await call((r) async {
        sent = r;
        return http.Response.bytes(utf8.encode(jsonEncode({'previews': [json('EDM', 'SEA', start), {'away': 'X'}]})), 200);
      });
      expect(sent!.url.path, '/api/previews');
      expect(sent!.headers['Authorization'], 'Bearer tok');
      expect(got.map((p) => p.away), ['EDM']);
    });

    test('401, server errors, bad JSON and network errors give no previews', () async {
      expect(await call((_) async => http.Response('{"error":"unauthorized"}', 401)), isEmpty);
      expect(await call((_) async => http.Response('oops', 500)), isEmpty);
      expect(await call((_) async => http.Response('not json', 200)), isEmpty);
      expect(await call((_) async => http.Response('{"previews":{}}', 200)), isEmpty);
      expect(await call((_) async => throw http.ClientException('offline')), isEmpty);
    });

    test('no device token: no call', () async {
      SharedPreferences.setMockInitialValues({});
      var calls = 0;
      final api = Api(await SharedPreferences.getInstance(), auth: AuthClient(MockClient((_) async { calls++; return http.Response('{}', 200); })));
      expect(await api.previews(), isEmpty);
      expect(calls, 0);
    });
  });

  group('display', () {
    test('line 1 has the local start time; null lines are left out', () {
      final p = pv('EDM', 'SEA', DateTime(2026, 11, 28, 20), streaks: 'Oilers winless in 5.');
      expect(previewLines(p, DateTime(2026, 11, 28, 12)), ['EDM at SEA · Arena, City  ·  8:00 PM', 'Oilers winless in 5.']);
    });

    Future<void> pump(WidgetTester t, Widget child) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: watchyTheme(Brightness.dark),
        builder: (context, c) => Theme(data: Theme.of(context).copyWith(extensions: [WatchyType.forWidth(MediaQuery.sizeOf(context).width), WatchyColors.of(context)]), child: c!),
        home: Scaffold(body: child),
      ));
      await t.pump();
    }

    final p = pv('EDM', 'SEA', start, notes: 'McDavid is 2 points from 1300.');
    final g = Game('EDM @ SEA', [ch('1', 'EDM @ SEA', 'SN')], start, start.add(const Duration(hours: 3)), false, null, p);

    testWidgets('game sheet shows the matchup line and player notes, no streaks line', (t) async {
      await pump(t, GameSheet(g, onPlay: (_) {}));
      expect(find.textContaining('EDM at SEA · Arena, City  ·  '), findsOneWidget);
      expect(find.text('McDavid is 2 points from 1300.'), findsOneWidget);
      expect(find.byType(PreviewText), findsOneWidget);
      final style = t.widget<Text>(find.text('McDavid is 2 points from 1300.')).style!;
      expect(style.fontFamily, bodyFont);
    });

    testWidgets('hero shows the description with at most 2 lines per field', (t) async {
      SharedPreferences.setMockInitialValues({});
      await pump(t, HomeView(games: [g], onPlay: (_) {}, prefs: await SharedPreferences.getInstance()));
      final hero = find.descendant(of: find.byType(PageView), matching: find.byType(PreviewText));
      expect(hero, findsOneWidget);
      for (final w in t.widgetList<Text>(find.descendant(of: hero, matching: find.byType(Text)))) {
        expect(w.maxLines, 2);
      }
      expect(t.takeException(), isNull);
    });

    testWidgets('no preview: nothing extra', (t) async {
      await pump(t, GameSheet(Game('EDM @ SEA', [ch('1', 'EDM @ SEA', 'SN')], null, null, true, null), onPlay: (_) {}));
      expect(find.byType(PreviewText), findsNothing);
    });
  });
}
