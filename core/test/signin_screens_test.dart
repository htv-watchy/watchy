// Renders the Split sign-in (Figma phone 21:436 / 21:473, waiting 37:140, tablet 23:2070):
//   flutter test --run-skipped --update-goldens test/signin_screens_test.dart
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchy_core/api.dart';
import 'package:watchy_core/auth.dart';
import 'package:watchy_core/setup.dart';
import 'package:watchy_core/signin.dart';
import 'package:watchy_core/ui.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

class _Waiting extends PasskeySignIn {
  _Waiting(super.api);
  @override
  Future<bool> signIn({VoidCallback? onBrowser}) async {
    onBrowser?.call();
    await Completer<void>().future;
    return false;
  }
}

void main() {
  setUpAll(() async {
    await _font('PTSans', ['assets/fonts/PTSans-Regular.ttf', 'assets/fonts/PTSans-Bold.ttf']);
    await _font('BarlowCondensed', ['assets/fonts/BarlowCondensed-SemiBold.ttf']);
    await _font('Anxler', ['assets/fonts/anxler.ttf']);
    await _font('Phosphor', ['assets/fonts/Phosphor-Regular.ttf']);
  });

  for (final (name, size, b, waiting) in [
    ('signin_phone', const Size(390, 844), Brightness.dark, false),
    ('signin_phone_light', const Size(390, 844), Brightness.light, false),
    ('signin_phone_waiting', const Size(390, 844), Brightness.dark, true),
    ('signin_tablet', const Size(834, 1194), Brightness.dark, false),
    ('signin_desktop', const Size(1280, 800), Brightness.dark, false),
  ]) {
    testWidgets(name, tags: ['golden'], (t) async {
      t.view.physicalSize = size * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({});
      final api = Api(await SharedPreferences.getInstance(), secrets: MemorySecrets());
      await t.runAsync(() async {
        await t.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: watchyTheme(b, WatchyType.forWidth(size.width)),
          home: SetupScreen(api: api, onDone: () {}, passkeys: _Waiting(api)),
        ));
        for (final e in find.byType(Image).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      if (waiting) await t.tap(find.text('Sign in with a passkey'));
      await t.pump();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
    });
  }
}
