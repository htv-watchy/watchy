// Renders Home and Guide with the repo's fixture playlist/guide:
//   flutter test --update-goldens test/screens_test.dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchy_core/api.dart';
import 'package:watchy_core/desktop.dart';
import 'package:watchy_core/guide.dart';
import 'package:watchy_core/home.dart';
import 'package:watchy_core/models.dart';
import 'package:watchy_core/ui.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  late List<Channel> channels;
  late List<Programme> programmes;

  setUpAll(() async {
    await _font('PTSans', ['assets/fonts/PTSans-Regular.ttf', 'assets/fonts/PTSans-Bold.ttf']);
    await _font('BarlowCondensed', ['assets/fonts/BarlowCondensed-SemiBold.ttf']);
    await _font('Anxler', ['assets/fonts/anxler.ttf']);
    final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter';
    await _font('MaterialIcons', ['$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    await _font('Phosphor', ['assets/fonts/Phosphor-Regular.ttf']);
    channels = parseM3U(File('../tests/fixtures/playlist.m3u').readAsStringSync());
    // Shift the fixture guide so 2026-10-23T02:00Z is "now".
    final shift = DateTime.now().difference(DateTime.utc(2026, 10, 23, 2));
    programmes = [
      for (final p in parseXmltv(File('../tests/fixtures/guide.xml').readAsStringSync()))
        Programme(c: p.c, s: p.s.add(shift), e: p.e.add(shift), t: p.t, d: p.d, soon: p.soon),
    ];
  });

  test('parsers match the website on the fixtures', () {
    expect(channels.length, 9);
    expect(programmes.length, 18);
    expect(programmes.where((p) => p.soon).length, 9);
    expect(parseXmltvTime('20261022130000 +0000')!.millisecondsSinceEpoch, 1792674000000);
  });

  Widget frame(Brightness b, Widget child) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: watchyTheme(b),
        home: Scaffold(body: child),
      );

  // Dark goldens keep their names; Light ones get a `_light` suffix.
  for (final (b, screen) in [for (final b in Brightness.values) for (final s in ['home', 'guide']) (b, s)]) {
    final name = b == Brightness.dark ? screen : '${screen}_light';
    testWidgets(name, tags: ['golden'], (t) async {
      t.view.physicalSize = const Size(2880, 1800);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final body = screen == 'home'
          ? HomeView(games: buildGames(channels, programmes), onPlay: (_) {})
          : GuideView(channels: channels, programmes: programmes, onPlay: (_) {});
      await t.runAsync(() async {
        await t.pumpWidget(frame(b, Column(children: [
          // Header / Desktop (Figma 12:14), without the clock and buttons.
          Padding(padding: const EdgeInsets.fromLTRB(36, 18, 36, 10), child: Row(children: [
            const Wordmark(size: 30), const SizedBox(width: 32),
            DesktopTab(label: 'Home', selected: screen == 'home', onTap: () {}), const SizedBox(width: 6),
            DesktopTab(label: 'Guide', selected: screen == 'guide', onTap: () {}),
          ])),
          Expanded(child: body),
        ])));
        for (final e in find.byType(Image).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
    });
  }

  // Phone Home at iPhone width (390×844 pt, 3x): hero, rails and game names must fit
  // (v2.0.1 squeezed the desktop row to one letter per line).
  testWidgets('home_phone', tags: ['golden'], (t) async {
    t.view.physicalSize = const Size(390 * 3, 844 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: watchyTheme(Brightness.dark),
        builder: (context, child) => Theme(data: Theme.of(context).copyWith(extensions: [WatchyType.forWidth(MediaQuery.sizeOf(context).width), WatchyColors.of(context)]), child: child!),
        home: Scaffold(body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.fromLTRB(20, 8, 8, 6), child: Wordmark(size: 26)),
          Expanded(child: HomeView(games: buildGames(channels, programmes), onPlay: (_) {})),
        ])),
      ));
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await t.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/home_phone.png'));
  });
}
