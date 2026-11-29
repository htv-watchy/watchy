import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchy_core/api.dart';
import 'package:watchy_core/approve.dart';
import 'package:watchy_core/auth.dart';
import 'package:watchy_core/main.dart';
import 'package:watchy_core/ui.dart';

const _tv = {'name': 'Living room TV', 'platform': 'androidtv', 'expires_in': 512};

/// Records calls and answers by path.
MockClient _server(List<http.Request> calls, Map<String, (int, Object?)> routes) => MockClient((r) async {
      calls.add(r);
      final (code, body) = routes[r.url.path] ?? (500, null);
      return http.Response(body == null ? '' : jsonEncode(body), code);
    });

Future<(Api, List<http.Request>)> _api(Map<String, (int, Object?)> routes, {String? token = 'wdt_phone'}) async {
  SharedPreferences.setMockInitialValues({'username': 'marcus', 'secret': 's', 'base': 'https://example.invalid'});
  final calls = <http.Request>[];
  final api = await Api.load(await SharedPreferences.getInstance(),
      secrets: MemorySecrets({if (token != null) 'device_token': token, if (token == null) 'legacy_password': 'pw'}), auth: AuthClient(_server(calls, routes)));
  return (api, calls);
}

void main() {
  group('link codes', () {
    test('reads the code from an old key.zuxi.me/link link (older TV builds)', () {
      expect(linkCode(Uri.parse('https://key.zuxi.me/link?code=WXYZ2345')), 'WXYZ2345');
      expect(linkCode(Uri.parse('https://key.zuxi.me/link/tv?code=wxyz-2345')), 'WXYZ2345');
      expect(linkCode(Uri.parse('https://key.zuxi.me/authorize?code=WXYZ2345')), isNull);
      expect(linkCode(Uri.parse('https://zuxi.me/link?code=WXYZ2345')), isNull);
      expect(linkCode(Uri.parse('https://watchy.zuxi.me.evil.example/link?code=WXYZ2345')), isNull);
    });

    test('reads the code from a watchy.zuxi.me/link link', () {
      expect(linkCode(Uri.parse('https://watchy.zuxi.me/link?code=WXYZ2345')), 'WXYZ2345');
      expect(linkCode(Uri.parse('https://watchy.zuxi.me/link/?code=wxyz-2345')), 'WXYZ2345');
      expect(linkCode(Uri.parse('https://watchy.zuxi.me/link/tv?code=WXYZ%202345')), 'WXYZ2345');
    });

    test('ignores other hosts, paths, schemes and bad codes', () {
      expect(linkCode(Uri.parse('https://evil.example/link?code=WXYZ2345')), isNull);
      expect(linkCode(Uri.parse('https://watchy.zuxi.me/authorize?code=WXYZ2345')), isNull);
      expect(linkCode(Uri.parse('https://watchy.zuxi.me/linked?code=WXYZ2345')), isNull);
      expect(linkCode(Uri.parse('http://watchy.zuxi.me/link?code=WXYZ2345')), isNull);
      expect(linkCode(Uri.parse('https://watchy.zuxi.me/link')), isNull);
      expect(linkCode(Uri.parse('https://watchy.zuxi.me/link?code=WXYZ234')), isNull); // too short
      expect(linkCode(Uri.parse('https://watchy.zuxi.me/link?code=WXYZ23456')), isNull); // too long
      expect(linkCode(Uri.parse('https://watchy.zuxi.me/link?code=WXYZ_345')), isNull);
    });

    test('formats codes and platforms', () {
      expect(formatUserCode('WXYZ2345'), 'WXYZ-2345');
      expect(platformLabel('androidtv'), 'Android TV');
      expect(platformLabel('tizen'), 'Samsung TV');
      expect(platformLabel('roku'), 'roku');
    });
  });

  group('device routes', () {
    test('lookup sends the code and the device token', () async {
      final (api, calls) = await _api({'/api/device/lookup': (200, _tv)});
      final d = await api.lookupDevice('WXYZ2345');
      expect(d, (name: 'Living room TV', platform: 'androidtv', expiresIn: 512));
      expect(calls.single.method, 'GET');
      expect(calls.single.url.queryParameters, {'user_code': 'WXYZ2345'});
      expect(calls.single.headers['Authorization'], 'Bearer wdt_phone');
    });

    test('approve and deny post the answer', () async {
      final (api, calls) = await _api({'/api/device/approve': (200, {'ok': true})});
      await api.approveDevice('WXYZ2345', true);
      await api.approveDevice('WXYZ2345', false);
      expect([for (final c in calls) jsonDecode(c.body)], [
        {'user_code': 'WXYZ2345', 'approve': true},
        {'user_code': 'WXYZ2345', 'approve': false},
      ]);
      expect(calls.first.headers['Authorization'], 'Bearer wdt_phone');
    });

    test('404 and 410 show the server message, not a missing route', () async {
      final (api, _) = await _api({
        '/api/device/lookup': (404, {'error': codeInvalid}),
        '/api/device/approve': (410, null),
      });
      expect(() => api.lookupDevice('WXYZ2345'), throwsA(isA<ApiException>().having((e) => e.message, 'message', codeInvalid)));
      expect(() => api.approveDevice('WXYZ2345', true), throwsA(isA<ApiException>().having((e) => e.message, 'message', codeExpired)));
    });

    test('401 signs out', () async {
      final (api, _) = await _api({'/api/device/lookup': (401, {'error': 'Signed out'})});
      expect(() => api.lookupDevice('WXYZ2345'), throwsA(isA<AuthException>()));
    });

    test('a v1 sign-in without a device token approves in the browser', () async {
      final (api, calls) = await _api({}, token: null);
      expect(() => api.lookupDevice('WXYZ2345'), throwsA(isA<ApiException>().having((e) => e.message, 'message', Api.approveInBrowser)));
      expect(calls, isEmpty);
    });
  });

  group('ApproveScreen', () {
    Future<List<Object?>> pump(WidgetTester t, Api api, {Future<void> Function(Uri)? openBrowser}) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final results = <Object?>[];
      await t.pumpWidget(MaterialApp(
        theme: watchyTheme(Brightness.dark, WatchyType.forWidth(390)),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => results.add(await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ApproveScreen(api: api, code: 'WXYZ2345', openBrowser: openBrowser)))),
            child: const Text('open'),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      return results;
    }

    testWidgets('shows the TV and the code, then approves', (t) async {
      final (api, calls) = await _api({'/api/device/lookup': (200, _tv), '/api/device/approve': (200, {'ok': true})});
      await pump(t, api);
      expect(find.text('Approve sign-in on Living room TV (Android TV)?'), findsOneWidget);
      expect(find.text('WXYZ-2345'), findsOneWidget);
      expect(find.text('Only approve if this code is on your TV right now.'), findsOneWidget);
      expect(find.text('Signed in as marcus'), findsOneWidget);
      await t.tap(find.text('Approve'));
      await t.pumpAndSettle();
      expect(find.text('Your TV is signing in'), findsOneWidget);
      expect(jsonDecode(calls.last.body), {'user_code': 'WXYZ2345', 'approve': true});
    });

    testWidgets('denies', (t) async {
      final (api, calls) = await _api({'/api/device/lookup': (200, _tv), '/api/device/approve': (200, {'ok': true})});
      await pump(t, api);
      await t.tap(find.text('Deny'));
      await t.pumpAndSettle();
      expect(find.text('Sign-in denied'), findsOneWidget);
      expect(jsonDecode(calls.last.body), {'user_code': 'WXYZ2345', 'approve': false});
    });

    testWidgets('an expired code has no Try again', (t) async {
      final (api, _) = await _api({'/api/device/lookup': (410, {'error': codeExpired})});
      await pump(t, api);
      expect(find.text(codeExpired), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.text('Close'), findsWidgets);
    });

    testWidgets('a failed lookup can be retried', (t) async {
      var fail = true;
      final (api, _) = await _api({});
      final retrying = Api(api.prefs, secrets: api.secrets, auth: AuthClient(MockClient((r) async => fail ? http.Response('', 503) : http.Response(jsonEncode(_tv), 200))));
      await retrying.signedInWith((base: 'https://example.invalid', secret: 's', username: 'marcus', token: 'wdt_phone', playlist: null, guide: null));
      await pump(t, retrying);
      expect(find.text("Couldn't approve this TV"), findsOneWidget);
      fail = false;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('Approve'), findsOneWidget);
    });

    testWidgets('a v1 sign-in opens /link in the browser', (t) async {
      final (api, _) = await _api({}, token: null);
      final opened = <Uri>[];
      final results = await pump(t, api, openBrowser: (u) async => opened.add(u));
      await t.tap(find.text('Open in browser'));
      await t.pumpAndSettle();
      expect(opened.single.toString(), '$authOrigin/link?code=WXYZ2345');
      expect(results, [null]);
    });

    testWidgets('an ended session pops to sign out', (t) async {
      final (api, _) = await _api({'/api/device/lookup': (401, null)});
      final results = await pump(t, api);
      expect(results, [ApproveScreen.signOut]);
    });
  });

  testWidgets('a scanned link opens the approve screen when signed in', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (api, _) = await _api({'/api/device/lookup': (200, _tv), '/api/refresh': (503, null)});
    final links = StreamController<Uri>();
    addTearDown(links.close);
    await t.pumpWidget(WatchyApp(api, links: links.stream));
    links.add(Uri.parse('https://watchy.zuxi.me/authorize?code=WXYZ2345')); // not a TV link
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(ApproveScreen), findsNothing);
    links.add(Uri.parse('https://watchy.zuxi.me/link?code=WXYZ2345'));
    await t.pump(); // delivers the link
    await t.pump(); // the post-frame push
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(ApproveScreen), findsOneWidget);
    expect(find.text('Approve sign-in on Living room TV (Android TV)?'), findsOneWidget);
    await t.pumpWidget(const SizedBox()); // cancels the Shell's timers
  });

  testWidgets('a link that arrives signed out opens the approve screen after signing in', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final api = await Api.load(await SharedPreferences.getInstance(),
        secrets: MemorySecrets(),
        auth: AuthClient(_server([], {
          '/api/password': (200, {'token': 'wdt_phone', 'username': 'marcus', 'base': 'https://example.invalid', 'secret': 's'}),
          '/api/device/lookup': (200, _tv),
          '/api/refresh': (503, null),
        })));
    final links = StreamController<Uri>();
    addTearDown(links.close);
    await t.pumpWidget(WatchyApp(api, links: links.stream));
    links.add(Uri.parse('https://watchy.zuxi.me/link?code=WXYZ2345'));
    await t.pump();
    expect(find.byType(ApproveScreen), findsNothing);
    await t.enterText(find.byType(TextField).at(0), 'marcus');
    await t.enterText(find.byType(TextField).at(1), 'pw');
    await t.tap(find.text('Sign in').last);
    await t.pump(); // signs in
    await t.pump(); // the Shell
    await t.pump(); // the post-frame push
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Approve sign-in on Living room TV (Android TV)?'), findsOneWidget);
    await t.pumpWidget(const SizedBox()); // cancels the Shell's timers
  });

  testWidgets('a session that ended on lookup keeps the code for after signing in again', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var signedOut = true;
    final (api, _) = await _api({});
    final server = Api(api.prefs,
        secrets: api.secrets,
        auth: AuthClient(MockClient((r) async => switch (r.url.path) {
              '/api/device/lookup' => signedOut ? http.Response('', 401) : http.Response(jsonEncode(_tv), 200),
              '/api/password' => http.Response(jsonEncode({'token': 'wdt_new', 'username': 'marcus', 'base': 'https://example.invalid', 'secret': 's'}), 200),
              _ => http.Response('', 503),
            })));
    await server.signedInWith((base: 'https://example.invalid', secret: 's', username: 'marcus', token: 'wdt_old', playlist: null, guide: null));
    final links = StreamController<Uri>();
    addTearDown(links.close);
    await t.pumpWidget(WatchyApp(server, links: links.stream));
    links.add(Uri.parse('https://watchy.zuxi.me/link?code=WXYZ2345'));
    await t.pump();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Your session ended. Sign in again.'), findsOneWidget);
    signedOut = false;
    await t.enterText(find.byType(TextField).at(1), 'pw');
    await t.tap(find.text('Sign in').last);
    await t.pump();
    await t.pump();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Approve sign-in on Living room TV (Android TV)?'), findsOneWidget);
    await t.pumpWidget(const SizedBox()); // cancels the Shell's timers
  });

  testWidgets('a /link link without a usable code opens in the browser', (t) async {
    final (api, _) = await _api({'/api/refresh': (503, null)});
    final opened = <Uri>[];
    final links = StreamController<Uri>();
    addTearDown(links.close);
    await t.pumpWidget(WatchyApp(api, links: links.stream, openBrowser: (u) async => opened.add(u)));
    links.add(Uri.parse('https://watchy.zuxi.me/link'));
    links.add(Uri.parse('https://watchy.zuxi.me/link')); // came straight back: not reopened
    links.add(Uri.parse('https://watchy.zuxi.me/link?code=nope'));
    links.add(Uri.parse('https://watchy.zuxi.me/authorize?x=1')); // not claimed: ignored
    await t.pump();
    expect(opened.map((u) => u.toString()), ['https://watchy.zuxi.me/link', 'https://watchy.zuxi.me/link?code=nope']);
    expect(find.byType(ApproveScreen), findsNothing);
    await t.pumpWidget(const SizedBox()); // cancels the Shell's timers
  });
}
