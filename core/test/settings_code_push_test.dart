import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchy_core/code_push.dart';
import 'package:watchy_core/settings.dart';
import 'package:watchy_core/ui.dart';

Future<void> _pump(WidgetTester t, CodePushState s) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(MaterialApp(
    theme: watchyTheme(Brightness.dark, WatchyType.phone),
    home: Scaffold(body: SettingsView(prefs: prefs, username: 'alice', onSignOut: () {}, codePush: () async => s)),
  ));
  await t.pumpAndSettle();
  await t.drag(find.byType(ListView), const Offset(0, -3000));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('ABOUT section shows patch and restart notice after Sign out', (t) async {
    await _pump(t, const CodePushState(patch: 3, restartToUpdate: true));
    expect(find.text('Watchy 0.0.0 · patch 3'), findsOneWidget);
    expect(find.text('Restart to update'), findsOneWidget);
    expect(t.getTopLeft(find.text('ABOUT')).dy, greaterThan(t.getTopLeft(find.text('Sign out')).dy));
  });

  testWidgets('no restart notice when no restart is pending', (t) async {
    await _pump(t, const CodePushState(patch: 3));
    expect(find.text('Watchy 0.0.0 · patch 3'), findsOneWidget);
    expect(find.text('Restart to update'), findsNothing);
  });

  testWidgets('no patch shows the bare version', (t) async {
    await _pump(t, CodePushState.none);
    expect(find.text('Watchy 0.0.0'), findsOneWidget);
    expect(find.textContaining(' · patch'), findsNothing);
  });
}
