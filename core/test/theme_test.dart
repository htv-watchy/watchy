import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchy_core/settings.dart';
import 'package:watchy_core/ui.dart';

void main() {
  test('Ice palette matches watchy.tokens.json (spot check)', () {
    expect(WatchyColors.dark.bg, const Color(0xFF0A0F16));
    expect(WatchyColors.dark.accent, const Color(0xFF5AB4FF));
    expect(WatchyColors.dark.onAccent, const Color(0xFF04111F));
    expect(WatchyColors.light.bg, const Color(0xFFF4F7FA));
    expect(WatchyColors.light.accent, const Color(0xFF0B6BC4));
    expect(WatchyColors.light.text, const Color(0xFF0A0F16));
    expect(WatchyColors.light.live, const Color(0xFFD42A3C));
  });

  test('watchyTheme carries the matching palette and brightness', () {
    for (final b in Brightness.values) {
      final t = watchyTheme(b);
      expect(t.brightness, b);
      expect(t.extension<WatchyColors>(), same(WatchyColors.forBrightness(b)));
      expect(t.scaffoldBackgroundColor, WatchyColors.forBrightness(b).bg);
      expect(t.colorScheme.primary, WatchyColors.forBrightness(b).accent);
      expect(t.extension<WatchyType>(), same(WatchyType.desktop));
    }
  });

  test('Appearance is saved and read back, default System', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    expect(AppearanceSetting.read(p), Appearance.system);
    await AppearanceSetting.write(p, Appearance.light);
    expect(AppearanceSetting.read(p), Appearance.light);
    await p.setString(AppearanceSetting.key, 'bogus');
    expect(AppearanceSetting.read(p), Appearance.system);
    expect([for (final a in Appearance.values) a.mode], [ThemeMode.system, ThemeMode.light, ThemeMode.dark]);
  });

  Future<(Color, Color)> pump(WidgetTester t, ThemeMode mode, Brightness platform) async {
    t.platformDispatcher.platformBrightnessTestValue = platform;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    late WatchyColors outside, inside;
    await t.pumpWidget(MaterialApp(
      theme: watchyTheme(Brightness.light),
      darkTheme: watchyTheme(Brightness.dark),
      themeMode: mode,
      home: Builder(builder: (c) {
        outside = c.c;
        return AlwaysDark(child: Builder(builder: (c) { inside = c.c; return const SizedBox(); }));
      }),
    ));
    await t.pumpAndSettle(); // MaterialApp animates theme changes
    return (outside.bg, inside.bg);
  }

  testWidgets('System follows the platform; Light/Dark override it; AlwaysDark stays Dark', (t) async {
    expect(await pump(t, ThemeMode.system, Brightness.light), (WatchyColors.light.bg, WatchyColors.dark.bg));
    expect(await pump(t, ThemeMode.system, Brightness.dark), (WatchyColors.dark.bg, WatchyColors.dark.bg));
    expect(await pump(t, ThemeMode.light, Brightness.dark), (WatchyColors.light.bg, WatchyColors.dark.bg));
    expect(await pump(t, ThemeMode.dark, Brightness.light), (WatchyColors.dark.bg, WatchyColors.dark.bg));
  });

  testWidgets('LiveBadge uses on-live / on-soon text for the theme', (t) async {
    await t.pumpWidget(MaterialApp(theme: watchyTheme(Brightness.light), home: const Column(children: [LiveBadge(true), LiveBadge(false)])));
    final texts = t.widgetList<Text>(find.byType(Text)).toList();
    expect(texts[0].style!.color, WatchyColors.light.onLive);
    expect(texts[1].style!.color, WatchyColors.light.onSoon);
  });
}
