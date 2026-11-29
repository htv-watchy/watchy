import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:watchy_core/auth.dart';
import 'package:watchy_core/desktop_home.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchy_core/api.dart';
import 'package:watchy_core/main.dart';
import 'package:watchy_core/models.dart';
import 'package:watchy_core/remote_control.dart';
import 'package:watchy_core/nav.dart';
import 'package:watchy_core/phone_pager.dart';
import 'package:watchy_core/home.dart';
import 'package:watchy_core/guide.dart';
import 'package:watchy_core/stats_view.dart';
import 'package:watchy_core/settings.dart';
import 'package:watchy_core/streams.dart';
import 'package:watchy_core/ui.dart';
import 'package:watchy_core/remote_ui.dart' show CastButton;
import 'remote_ui_test.dart' show FakeRemote;

void main() {
  test('form factor by width: phone < 600, tablet 600-1100, desktop above', () {
    expect(FormFactor.forWidth(390), FormFactor.phone);
    expect(FormFactor.forWidth(599), FormFactor.phone);
    expect(FormFactor.forWidth(600), FormFactor.tablet);
    expect(FormFactor.forWidth(834), FormFactor.tablet);
    expect(FormFactor.forWidth(1100), FormFactor.tablet);
    expect(FormFactor.forWidth(1101), FormFactor.desktop);
    expect(FormFactor.forWidth(1280), FormFactor.desktop);
  });

  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'username': 'marcus',
      'password': 'p',
      'secret': 's',
      'base': 'https://example.invalid'
    });
    prefs = await SharedPreferences.getInstance();
    appearance.value = Appearance.system;
  });

  Future<List<String?>> pumpShell(WidgetTester t, Size size, {RemoteControl? remote}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final signOuts = <String?>[];
    // Signed in with a device token; the key server is down, so the saved key stays.
    final api = await Api.load(prefs, secrets: MemorySecrets({'device_token': 'wdt_test'}), auth: AuthClient(MockClient((_) async => http.Response('', 503))));
    await t.pumpWidget(MaterialApp(
      theme: watchyTheme(Brightness.dark),
      builder: (context, child) => Theme(
          data: Theme.of(context).copyWith(extensions: [
            WatchyType.forWidth(MediaQuery.sizeOf(context).width),
            WatchyColors.of(context)
          ]),
          child: child!),
      home: Shell(api: api, onSignOut: signOuts.add, remote: remote),
    ));
    await t.pump(const Duration(seconds: 1));
    addTearDown(
        () => t.pumpWidget(const SizedBox())); // cancels the Shell's timers
    return signOuts;
  }

  testWidgets('phone: the header gear opens Settings, which signs out', (t) async {
    final signOuts = await pumpShell(t, const Size(390, 844));
    expect(find.byType(BottomNav), findsOneWidget);
    // Floating pill: inset from the edges and above the bottom, content behind it.
    final pill = t.getRect(find.byKey(const ValueKey('bottom-nav-pill')));
    expect(pill.left, greaterThanOrEqualTo(16));
    expect(pill.right, lessThanOrEqualTo(390 - 16));
    expect(pill.bottom, lessThanOrEqualTo(844 - 12));
    expect(t.widget<Scaffold>(find.byType(Scaffold).first).extendBody, isTrue);
    expect(find.byTooltip('Sign out'), findsNothing); // no desktop header
    // The gear is the header's last button, on the right.
    final gear = t.getRect(find.byTooltip('Settings'));
    expect(gear.right, greaterThan(390 - 60));
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle(); // the Settings screen slides in
    expect(find.byType(SettingsView), findsOneWidget);
    expect(find.byType(BottomNav), findsNothing);
    expect(find.byType(Wordmark), findsNothing); // phone Settings has its own title
    await t.scrollUntilVisible(find.text('Sign out'), 200, scrollable: find.byType(Scrollable).last);
    await t.pump();
    expect(find.text('marcus'), findsOneWidget);
    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    expect(signOuts, [null]);
    expect(find.byType(SettingsView), findsNothing); // the Settings screen closed
  });

  testWidgets('phone: Cast sits just left of the Settings gear', (t) async {
    await pumpShell(t, const Size(390, 844), remote: FakeRemote());
    final cast = t.getRect(find.byType(CastButton)), gear = t.getRect(find.byTooltip('Settings'));
    expect(cast.right, lessThanOrEqualTo(gear.left + 1));
    expect(gear.left - cast.right, lessThan(16));
    expect(cast.center.dy, closeTo(gear.center.dy, 1));
  });

  testWidgets('phone: Back closes Settings', (t) async {
    await pumpShell(t, const Size(390, 844));
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.byType(SettingsView), findsNothing);
    expect(find.byType(BottomNav), findsOneWidget);
  });

  int selectedTab(WidgetTester t) => t.widget<BottomNav>(find.byType(BottomNav)).selected;

  testWidgets('phone: the nav is Guide, Home, Stats, starting on Home', (t) async {
    await pumpShell(t, const Size(390, 844));
    expect(t.widget<BottomNav>(find.byType(BottomNav)).tabs.map((e) => e.$1), ['Guide', 'Home', 'Stats']);
    expect(find.descendant(of: find.byType(BottomNav), matching: find.bySemanticsLabel('Settings')), findsNothing);
    final guide = t.getRect(find.bySemanticsLabel('Guide')), home = t.getRect(find.bySemanticsLabel('Home')), stats = t.getRect(find.bySemanticsLabel('Stats'));
    expect(guide.left < home.left && home.left < stats.left, isTrue);
    expect(selectedTab(t), homeTab);
    expect(find.byType(HomeView), findsOneWidget);
  });

  testWidgets('phone: nav taps slide to Stats and Guide', (t) async {
    await pumpShell(t, const Size(390, 844));
    await t.tap(find.bySemanticsLabel('Stats'));
    await t.pumpAndSettle();
    expect(selectedTab(t), statsTab);
    expect(find.byType(StatsView), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Guide'));
    await t.pump();
    expect(selectedTab(t), guideTab); // straight to Guide, not through Home
    await t.pump(const Duration(milliseconds: 150));
    expect(selectedTab(t), guideTab);
    await t.pumpAndSettle();
    expect(find.byType(GuideView), findsOneWidget);
    expect(t.widget<PageView>(find.byType(PageView).first).controller!.page, 0);
  });

  testWidgets('phone: swiping moves between pages and the nav follows', (t) async {
    await pumpShell(t, const Size(390, 844));
    final pager = find.byType(PhonePager);
    await t.flingFrom(t.getCenter(pager), const Offset(-300, 0), 1500);
    await t.pumpAndSettle();
    expect(selectedTab(t), statsTab);
    await t.flingFrom(t.getCenter(pager), const Offset(300, 0), 1500);
    await t.pumpAndSettle();
    expect(selectedTab(t), homeTab);
    await t.flingFrom(t.getCenter(pager), const Offset(300, 0), 1500);
    await t.pumpAndSettle();
    expect(selectedTab(t), guideTab);
  });

  testWidgets('tablet keeps the wordmark header on Settings', (t) async {
    await pumpShell(t, const Size(834, 1194));
    await t.tap(find.bySemanticsLabel('Settings'));
    await t.pump();
    expect(find.byType(SettingsView), findsOneWidget);
    expect(find.byType(Wordmark), findsOneWidget);
  });

  testWidgets('desktop keeps the header tabs and no bottom nav', (t) async {
    await pumpShell(t, const Size(1280, 800));
    expect(find.byType(BottomNav), findsNothing);
    expect(find.byTooltip('Refresh'), findsOneWidget);
    // Website header: Settings and Sign out sit in the account menu.
    expect(find.byType(AccountButton), findsOneWidget);
    await t.tap(find.byType(AccountButton));
    await t.pumpAndSettle();
    expect(find.widgetWithText(MenuItemButton, 'Settings'), findsOneWidget);
    expect(find.widgetWithText(MenuItemButton, 'Sign out'), findsOneWidget);
  });

  testWidgets('Settings segments save Appearance and Stream format', (t) async {
    await pumpShell(t, const Size(390, 844));
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle(); // the Settings screen slides in
    await t.tap(find.bySemanticsLabel('Light'));
    await t.pumpAndSettle();
    expect(AppearanceSetting.read(prefs), Appearance.light);
    expect(appearance.value, Appearance.light);
    expect(
        find.text('Always light, whatever your phone uses.'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('MPEG-TS'));
    await t.pump();
    expect(Streams.setting(prefs),
        StreamFormat.values.firstWhere((f) => f.label == 'MPEG-TS'));
  });

  testWidgets('Favourite team picker saves the team and None clears it', (t) async {
    await pumpShell(t, const Size(390, 844));
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle(); // the Settings screen slides in
    final field = find.bySemanticsLabel('Favourite team, none');
    await t.ensureVisible(field);
    await t.pump();
    await t.tap(field);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Canucks'), 200, scrollable: find.byType(Scrollable).last);
    await t.tap(find.text('Canucks'));
    await t.pumpAndSettle();
    expect(FavouriteTeam.read(prefs), 'VAN');
    await t.tap(find.bySemanticsLabel('Favourite team, Canucks'));
    await t.pumpAndSettle();
    await t.tap(find.text('None'));
    await t.pumpAndSettle();
    expect(FavouriteTeam.read(prefs), isNull);
  });

  testWidgets('desktop: header tabs show the selected bar and Ctrl+1/2 switch pages', (t) async {
    await pumpShell(t, const Size(1280, 800));
    TopNavTab tab(String l) => t.widget<TopNavTab>(find.widgetWithText(TopNavTab, l));
    expect(tab('Home').selected, isTrue);
    await t.tap(find.text('Guide'));
    await t.pump();
    expect(tab('Guide').selected, isTrue);
    expect(tab('Home').selected, isFalse);
    // Windows and Linux bind Ctrl; macOS takes Cmd from the menu bar.
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.digit1);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    expect(tab('Home').selected, isTrue);
  });

  testWidgets('desktop: Settings dialog saves the theme, shows the account and signs out', (t) async {
    final signOuts = await pumpShell(t, const Size(1280, 800));
    await t.tap(find.byType(AccountButton));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(MenuItemButton, 'Settings'));
    await t.pumpAndSettle();
    expect(find.text('APPEARANCE'), findsOneWidget);
    expect(find.text('marcus'), findsOneWidget);
    expect(find.text('Manage account'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Dark'));
    await t.pumpAndSettle();
    expect(AppearanceSetting.read(prefs), Appearance.dark);
    final signOut = find.descendant(of: find.byType(Dialog), matching: find.text('Sign out'));
    await t.ensureVisible(signOut);
    await t.pumpAndSettle();
    await t.tap(signOut);
    await t.pumpAndSettle();
    expect(signOuts, [null]);
    expect(find.text('APPEARANCE'), findsNothing); // the dialog closed
  });

  testWidgets('desktop: Ctrl+, opens Settings and Done closes it', (t) async {
    await pumpShell(t, const Size(1280, 800));
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.comma);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    await t.ensureVisible(find.bySemanticsLabel('Done'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Done'));
    await t.pumpAndSettle();
    expect(find.text('APPEARANCE'), findsNothing);
  });

  test('feed chip: the broadcaster loses its feed suffix, the tag says AWAY', () {
    final c = Channel(id: '1', name: 'TOR @ MTL · TSN (away feed)', url: '', game: 'TOR @ MTL', provider: 'TSN (away feed)', away: 'TOR', home: 'MTL');
    expect(c.broadcaster, 'TSN');
    expect(tagsLabel(c), 'away');
  });

  test('Theme hint names the device and the current platform appearance', () {
    expect(Appearance.system.hint('phone', Brightness.dark),
        'Follows your phone’s appearance, which is Dark right now.');
    expect(Appearance.system.hint('device', Brightness.light),
        'Follows your device’s appearance, which is Light right now.');
  });
}
