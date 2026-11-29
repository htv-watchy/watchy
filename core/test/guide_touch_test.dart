import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchy_core/api.dart';
import 'package:watchy_core/guide.dart';
import 'package:watchy_core/models.dart';
import 'package:watchy_core/ui.dart';

void main() {
  late List<Channel> channels;
  late List<Programme> programmes;

  setUpAll(() {
    channels = parseM3U(File('../tests/fixtures/playlist.m3u').readAsStringSync());
    // Shift the fixture guide so 2026-10-23T02:00Z is "now".
    final shift = DateTime.now().difference(DateTime.utc(2026, 10, 23, 2));
    programmes = [
      for (final p in parseXmltv(File('../tests/fixtures/guide.xml').readAsStringSync()))
        Programme(c: p.c, s: p.s.add(shift), e: p.e.add(shift), t: p.t, d: p.d, soon: p.soon),
    ];
  });

  Future<List<Channel>> pump(WidgetTester t, Size size) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final played = <Channel>[];
    await t.pumpWidget(MaterialApp(
      theme: watchyTheme(Brightness.dark),
      builder: (context, child) => Theme(
          data: Theme.of(context).copyWith(extensions: [WatchyType.forWidth(MediaQuery.sizeOf(context).width), WatchyColors.of(context)]),
          child: child!),
      home: Scaffold(body: GuideView(channels: channels, programmes: programmes, onPlay: played.add)),
    ));
    await t.pump();
    return played;
  }

  Finder grid() => find.byWidgetPredicate((w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal && w.physics is! NeverScrollableScrollPhysics);

  for (final (name, size) in [('phone', const Size(390, 844)), ('tablet', const Size(834, 1194))]) {
    testWidgets('$name: grid with now-line, tap a block to watch', (t) async {
      final played = await pump(t, size);
      expect(t.takeException(), isNull); // no overflow
      expect(find.text('TODAY'), findsOneWidget);
      expect(find.byKey(const ValueKey('guide-now-line')), findsOneWidget);
      expect(grid(), findsOneWidget);
      final first = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('guide-cell-0-'));
      await t.tapAt(t.getTopLeft(first.first) + const Offset(16, 16));
      expect(played, hasLength(1));
    });
  }

  testWidgets('phone: channel column stays put while the grid scrolls sideways', (t) async {
    await pump(t, const Size(390, 844));
    final provider = channels.first.provider;
    final label = find.text(provider).last;
    final before = t.getTopLeft(label);
    final cellBefore = t.getTopLeft(find.byKey(const ValueKey('guide-now-line')));
    await t.drag(grid(), const Offset(-200, 0));
    await t.pumpAndSettle();
    expect(t.getTopLeft(label), before);
    expect(t.getTopLeft(find.byKey(const ValueKey('guide-now-line'))).dx, lessThan(cellBefore.dx));
  });

  testWidgets('desktop keeps the fixed three-hour guide', (t) async {
    await pump(t, const Size(1280, 800));
    expect(find.text('TODAY'), findsOneWidget);
    expect(grid(), findsNothing);
  });
}
