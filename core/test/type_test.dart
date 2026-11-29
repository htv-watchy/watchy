import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchy_core/ui.dart';

// Sizes from watchy/docs/design/foundations/fonts-and-icons.md §2 (Desktop, Phone).
void main() {
  List<double?> sizes(WatchyType t) => [
        for (final s in [t.display, t.title1, t.title2, t.title3, t.matchup, t.matchupS, t.bodyL, t.body, t.bodyS, t.caption, t.labelL, t.label, t.labelS, t.labelXS, t.overline, t.badge, t.code]) s.fontSize,
      ];

  test('desktop and phone size sets', () {
    expect(sizes(WatchyType.desktop), [44, 32, 28, 22, 20, 16, 16, 14, 13, 12, 16, 15, 14, 12, 12, 11, 28]);
    expect(sizes(WatchyType.phone), [36, 28, 24, 20, 18, 16, 16, 14, 13, 12, 16, 15, 14, 12, 12, 11, 28]);
  });

  test('families, weights, line height and tracking', () {
    final t = WatchyType.desktop;
    for (final s in [t.display, t.title1, t.title2, t.title3, t.matchup, t.matchupS]) {
      expect((s.fontFamily, s.fontWeight), ('BarlowCondensed', FontWeight.w600));
    }
    for (final s in [t.bodyL, t.body, t.bodyS, t.caption]) {
      expect((s.fontFamily, s.fontWeight, s.height), ('PTSans', FontWeight.w400, 1.4));
    }
    for (final s in [t.labelL, t.label, t.labelS, t.labelXS, t.overline, t.badge, t.code]) {
      expect((s.fontFamily, s.fontWeight), ('PTSans', FontWeight.w700));
    }
    expect(t.overline.letterSpacing, closeTo(1.2, 1e-9));
    expect(t.badge.letterSpacing, closeTo(.88, 1e-9));
    expect(t.code.letterSpacing, closeTo(2.8, 1e-9));
    expect(t.label.letterSpacing, 0);
  });

  test('phone below 600 px, desktop from 600 (tablet)', () {
    expect(WatchyType.forWidth(390), same(WatchyType.phone));
    expect(WatchyType.forWidth(599), same(WatchyType.phone));
    expect(WatchyType.forWidth(600), same(WatchyType.desktop));
    expect(WatchyType.forWidth(1280), same(WatchyType.desktop));
  });

  testWidgets('context.type follows the theme, default desktop', (t) async {
    late WatchyType got;
    await t.pumpWidget(MaterialApp(theme: watchyTheme(Brightness.dark, WatchyType.phone), home: Builder(builder: (c) { got = c.type; return const SizedBox(); })));
    expect(got.title1.fontSize, 28);
    await t.pumpWidget(MaterialApp(theme: ThemeData(), home: Builder(builder: (c) { got = c.type; return const SizedBox(); })));
    await t.pumpAndSettle();
    expect(got.title1.fontSize, 32);
  });
}
