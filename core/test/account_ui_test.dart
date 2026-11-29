import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchy_core/api.dart';
import 'package:watchy_core/auth.dart';
import 'package:watchy_core/desktop_home.dart';
import 'package:watchy_core/main.dart';
import 'package:watchy_core/nav.dart';
import 'package:watchy_core/ui.dart';

void main() {
  late SharedPreferences prefs;
  final calls = <String>[];

  Future<void> pumpShell(WidgetTester t, Size size, {Map<String, Object> saved = const {}}) async {
    SharedPreferences.setMockInitialValues({'username': 'marcus', 'secret': 's', 'base': 'https://example.invalid', ...saved});
    prefs = await SharedPreferences.getInstance();
    calls.clear();
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // The key server answers the profile routes; everything else is down.
    final client = MockClient((r) async {
      calls.add('${r.method} ${r.url.path}${r.body.isEmpty ? '' : ' ${r.body}'}');
      if (r.url.path == '/api/me/profile' && r.method == 'PATCH') return http.Response(jsonEncode({'display_name': jsonDecode(r.body)['display_name'], 'avatar': {'kind': 'icon', 'icon': 'cat'}}), 200);
      if (r.url.path == '/api/me/profile') return http.Response('{"display_name":"Marcus F","avatar":{"kind":"icon","icon":"hockey"}}', 200);
      return http.Response('', 503);
    });
    final api = await Api.load(prefs, secrets: MemorySecrets({'device_token': 'wdt_test'}), auth: AuthClient(client));
    await t.pumpWidget(MaterialApp(
      theme: watchyTheme(Brightness.dark),
      builder: (context, child) => Theme(data: Theme.of(context).copyWith(extensions: [WatchyType.forWidth(MediaQuery.sizeOf(context).width), WatchyColors.of(context)]), child: child!),
      home: Shell(api: api, onSignOut: (_) {}),
    ));
    await t.pump(const Duration(seconds: 1));
    addTearDown(() => t.pumpWidget(const SizedBox()));
  }

  testWidgets('desktop: the account button shows the synced display name', (t) async {
    await pumpShell(t, const Size(1280, 800));
    expect(calls, contains('GET /api/me/profile'));
    expect(find.byTooltip('Marcus F'), findsOneWidget);
    await t.tap(find.byType(AccountButton));
    await t.pumpAndSettle();
    expect(find.text('Marcus F'), findsWidgets);
    expect(find.text('Signed in as marcus'), findsOneWidget);
  });

  testWidgets('phone: Settings shows the profile and Edit profile saves a new name', (t) async {
    await pumpShell(t, const Size(390, 844));
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle(); // the Settings screen slides in
    final edit = find.text('Edit profile');
    await t.scrollUntilVisible(edit, 200, scrollable: find.byType(Scrollable).last);
    await t.pumpAndSettle();
    expect(find.text('Marcus F'), findsOneWidget);
    await t.tap(edit);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Marky');
    await t.tap(find.bySemanticsLabel('cat'));
    await t.pump();
    await t.tap(find.bySemanticsLabel('Save'));
    await t.pumpAndSettle();
    expect(calls, contains('PATCH /api/me/profile {"display_name":"Marky","avatar":{"kind":"icon","icon":"cat"}}'));
    expect(find.text('Edit profile'), findsOneWidget); // the dialog closed
    expect(find.text('Marky'), findsOneWidget);
  });

  testWidgets('phone: the account’s time format is a Settings choice', (t) async {
    await pumpShell(t, const Size(390, 844));
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle(); // the Settings screen slides in
    final h24 = find.bySemanticsLabel('24-hour');
    await t.ensureVisible(h24);
    await t.pumpAndSettle();
    await t.tap(h24);
    await t.pumpAndSettle();
    expect(prefs.getString('timeFormat'), '24h');
    expect(calls, contains('PATCH /api/me/prefs {"time_format":"24h"}'));
    expect(fmtTime(DateTime(2026, 1, 1, 7, 30)), '07:30');
    await t.tap(find.bySemanticsLabel('12-hour'));
    await t.pumpAndSettle();
  });

  testWidgets('start view Guide opens the Guide tab', (t) async {
    await pumpShell(t, const Size(390, 844), saved: {'startView': 'guide'});
    final nav = t.widget<BottomNav>(find.byType(BottomNav));
    expect(nav.selected, 1);
  });
}
