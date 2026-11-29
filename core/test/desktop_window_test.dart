import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchy_core/api.dart';
import 'package:watchy_core/auth.dart';
import 'package:watchy_core/desktop_window.dart';
import 'package:watchy_core/guide.dart';
import 'package:watchy_core/home.dart';
import 'package:watchy_core/main.dart';
import 'package:watchy_core/settings.dart';
import 'package:watchy_core/ui.dart';

void main() {
  testWidgets('F11 and Alt+Enter toggle full screen', (t) async {
    var toggles = 0;
    await t.pumpWidget(MaterialApp(
      theme: watchyTheme(),
      builder: (context, child) => DesktopWindow(onFullscreen: () => toggles++, child: child!),
      home: const Focus(autofocus: true, child: SizedBox()),
    ));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.f11);
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(toggles, 2);
  });

  group('Shell shortcuts', () {
    late SharedPreferences prefs;
    setUp(() async {
      SharedPreferences.setMockInitialValues({'username': 'marcus', 'password': 'p', 'secret': 's', 'base': 'https://example.invalid'});
      prefs = await SharedPreferences.getInstance();
    });

    Future<void> pumpShell(WidgetTester t, [Size size = const Size(1280, 800)]) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final api = await Api.load(prefs, secrets: MemorySecrets({'device_token': 'wdt_test'}), auth: AuthClient(MockClient((_) async => http.Response('', 503))));
      await t.pumpWidget(MaterialApp(
        theme: watchyTheme(Brightness.dark),
        builder: (context, child) => Theme(data: Theme.of(context).copyWith(extensions: [WatchyType.forWidth(MediaQuery.sizeOf(context).width), WatchyColors.of(context)]), child: child!),
        home: Shell(api: api, onSignOut: (_) {}),
      ));
      await t.pump(const Duration(seconds: 1));
      addTearDown(() => t.pumpWidget(const SizedBox())); // cancels the Shell's timers
    }

    Future<void> ctrl(WidgetTester t, LogicalKeyboardKey k) async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(k);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pump(const Duration(milliseconds: 500));
    }

    testWidgets('Ctrl+2 and Ctrl+1 switch between Guide and Home', (t) async {
      await pumpShell(t);
      expect(find.byType(HomeView), findsOneWidget);
      await ctrl(t, LogicalKeyboardKey.digit2);
      expect(find.byType(GuideView), findsOneWidget);
      await ctrl(t, LogicalKeyboardKey.digit1);
      expect(find.byType(HomeView), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('a narrow desktop window (tablet layout) keeps Ctrl+comma, as the Settings tab', (t) async {
      await pumpShell(t, const Size(900, 700));
      await ctrl(t, LogicalKeyboardKey.comma);
      expect(find.byType(SettingsView), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Ctrl+comma opens Settings', (t) async {
      await pumpShell(t);
      await ctrl(t, LogicalKeyboardKey.comma);
      expect(find.byType(Dialog), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}
