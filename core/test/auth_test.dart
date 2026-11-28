import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchy_mac/api.dart';
import 'package:watchy_mac/auth.dart';
import 'package:watchy_mac/settings.dart';
import 'package:watchy_mac/setup.dart';
import 'package:watchy_mac/signin.dart';
import 'package:watchy_mac/ui.dart';

const _ok = {
  'token': 'wdt_abc', 'device_id': 'dev_1', 'username': 'alice', 'base': 'https://tv.example/', 'secret': '/SEC/',
  'feeds': {'playlist': 'https://tv.example/SEC/playlist.m3u', 'guide': 'https://tv.example/SEC/guide.xml'},
};

/// Records calls and answers by path.
MockClient _server(List<http.Request> calls, Map<String, (int, Object?)> routes) => MockClient((r) async {
      calls.add(r);
      final (code, body) = routes[r.url.path] ?? (404, {'error': 'Not found'});
      return http.Response(body == null ? '' : jsonEncode(body), code);
    });

Future<(Api, MemorySecrets, List<http.Request>)> _api(Map<String, (int, Object?)> routes, {Map<String, Object> prefs = const {}, Map<String, String>? secrets}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final calls = <http.Request>[];
  final s = MemorySecrets(secrets);
  return (await Api.load(p, secrets: s, auth: AuthClient(_server(calls, routes))), s, calls);
}

class _FakePasskeys extends PasskeySignIn {
  _FakePasskeys(super.api);
  var cancelled = false;
  @override
  Future<void> signIn({VoidCallback? onBrowser}) async {
    onBrowser?.call();
    await Completer<void>().future; // the browser never answers
  }
  @override
  Future<void> cancel() async => cancelled = true;
  @override
  Future<bool> canAddPasskey() async => false;
}

void main() {
  test('PKCE: RFC 7636 appendix B challenge; fresh verifier and state', () {
    expect(pkceChallenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'), 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
    final p = newPkce();
    expect(p.verifier.length, inInclusiveRange(43, 128));
    expect(p.verifier, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
    expect(p.challenge, pkceChallenge(p.verifier));
    expect(newPkce().state, isNot(p.state));
  });

  test('authorize URL carries the PKCE and device parameters', () {
    final p = newPkce();
    final u = authorizeUrl(p, appRedirect);
    expect(u.toString(), startsWith('https://key.zuxi.me/authorize?'));
    expect(u.queryParameters, containsPair('redirect_uri', 'watchy://auth/callback'));
    expect(u.queryParameters, containsPair('code_challenge', p.challenge));
    expect(u.queryParameters, containsPair('code_challenge_method', 'S256'));
    expect(u.queryParameters, containsPair('state', p.state));
    expect(u.queryParameters['platform'], isNotEmpty);
    expect(u.queryParameters['device_name'], isNotEmpty);
  });

  test('handoff result: checks state, reads code, cancel and errors', () {
    expect(handoffCode('watchy://auth/callback?code=C1&state=S', 'S'), 'C1');
    expect(() => handoffCode('watchy://auth/callback?code=C1&state=X', 'S'), throwsA(isA<ApiException>()));
    expect(() => handoffCode('watchy://auth/callback?error=access_denied&state=S', 'S'), throwsA(isA<AuthCancelled>()));
    expect(() => handoffCode('http://127.0.0.1:5/callback?state=S', 'S'), throwsA(isA<ApiException>()));
  });

  test('password sign-in sends the device, keeps the token in the secure store, never the password', () async {
    final (api, secrets, calls) = await _api({'/api/password': (200, _ok)});
    await api.login('alice', 'pw');
    final body = jsonDecode(calls.single.body) as Map;
    expect(body['device'], containsPair('kind', 'app'));
    expect(body['device']['platform'], isNotEmpty);
    expect(secrets.values, {'device_token': 'wdt_abc'});
    expect(api.prefs.getString('password'), isNull);
    expect((api.base, api.secret, api.username, api.signedIn), ('https://tv.example', 'SEC', 'alice', true));
    expect(api.prefs.getString('playlist'), 'https://tv.example/SEC/playlist.m3u');
  });

  test('wrong password: AuthException with the server message', () async {
    final (api, _, _) = await _api({'/api/password': (401, {'error': 'Invalid username or password.'})});
    await expectLater(api.login('alice', 'x'), throwsA(isA<AuthException>().having((e) => e.message, 'message', 'Invalid username or password.')));
    expect(api.signedIn, isFalse);
  });

  test('server without v2: falls back to v1 /auth/key and keeps the password in the secure store', () async {
    final (api, secrets, calls) = await _api({'/auth/key': (200, {'base': 'https://tv.example', 'secret': 'SEC'})});
    await api.login('alice', 'pw');
    expect(calls.map((c) => c.url.path), ['/api/password', '/auth/key']);
    expect(secrets.values, {'legacy_password': 'pw'});
    expect(api.signedIn, isTrue);
  });

  test('upgrade in place: a saved v1 password is swapped for a token once, then deleted', () async {
    final (api, secrets, calls) = await _api({'/api/password': (200, _ok)}, prefs: {'username': 'alice', 'password': 'pw', 'secret': 'OLD', 'base': 'https://tv.example'});
    expect(api.prefs.getString('password'), isNull, reason: 'moved out of prefs on load');
    expect(api.signedIn, isTrue);
    await api.refresh();
    expect((jsonDecode(calls.single.body) as Map)['username'], 'alice');
    expect(secrets.values, {'device_token': 'wdt_abc'});
    expect(api.secret, 'SEC');
  });

  test('refresh uses the bearer token; 401 is AuthException', () async {
    var (api, _, calls) = await _api({'/api/refresh': (200, {..._ok}..remove('token'))}, secrets: {'device_token': 'wdt_abc'}, prefs: {'secret': 'OLD', 'base': 'https://tv.example'});
    await api.refresh();
    expect(calls.single.headers['Authorization'], 'Bearer wdt_abc');
    expect(api.secret, 'SEC');
    expect(api.token, 'wdt_abc');
    (api, _, _) = await _api({'/api/refresh': (401, {'error': 'Signed out.'})}, secrets: {'device_token': 'wdt_abc'});
    await expectLater(api.refresh(), throwsA(isA<AuthException>()));
  });

  test('refresh offline keeps the saved key', () async {
    SharedPreferences.setMockInitialValues({'secret': 'SEC', 'base': 'https://tv.example'});
    final api = await Api.load(await SharedPreferences.getInstance(), secrets: MemorySecrets({'device_token': 'wdt_abc'}), auth: AuthClient(MockClient((_) async => throw Exception('offline'))));
    await expectLater(api.refresh(), throwsA(isA<ApiException>().having((e) => e is AuthException, 'auth', false)));
    expect((api.signedIn, api.secret), (true, 'SEC'));
  });

  test('sign out revokes the device and clears the token and key', () async {
    final (api, secrets, calls) = await _api({'/api/signout': (204, null)}, secrets: {'device_token': 'wdt_abc'}, prefs: {'username': 'alice', 'secret': 'SEC', 'base': 'https://tv.example'});
    await api.signOut();
    expect(calls.single.url.path, '/api/signout');
    expect(calls.single.headers['Authorization'], 'Bearer wdt_abc');
    expect(secrets.values, isEmpty);
    expect((api.signedIn, api.secret, api.username), (false, '', 'alice'));
  });

  test('native passkey and token exchange calls', () async {
    final calls = <http.Request>[];
    final c = AuthClient(_server(calls, {
      '/api/passkey/native/options': (200, {'challenge_id': 'ch1', 'challenge': 'abc', 'rpId': 'key.zuxi.me'}),
      '/api/passkey/native/verify': (200, _ok),
      '/api/token': (400, {'error': 'invalid_grant'}),
    }));
    expect((await c.passkeyOptions())['challenge_id'], 'ch1');
    final i = await c.passkeyVerify('ch1', {'id': 'x'});
    expect((i.token, i.secret), ('wdt_abc', 'SEC'));
    expect(jsonDecode(calls[1].body), allOf(containsPair('challenge_id', 'ch1'), contains('device')));
    await expectLater(c.exchange('code', 'ver', appRedirect), throwsA(isA<ApiException>().having((e) => e.message, 'message', 'That sign-in link expired. Try again.')));
    expect(jsonDecode(calls[2].body), allOf(containsPair('grant_type', 'authorization_code'), containsPair('redirect_uri', appRedirect), containsPair('code_verifier', 'ver')));
  });

  testWidgets('Split sign-in: passkey button, waiting for the browser, Cancel', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (api, _, _) = await _api({});
    final fake = _FakePasskeys(api);
    await t.pumpWidget(MaterialApp(theme: watchyTheme(Brightness.dark, WatchyType.phone), home: SetupScreen(api: api, onDone: () {}, passkeys: fake)));
    expect(find.text('Sign in with a passkey'), findsOneWidget);
    expect(find.text('Live NHL,'), findsOneWidget);
    await t.tap(find.text('Sign in with a passkey'));
    await t.pump();
    expect(find.text('Waiting for your browser…'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pump();
    expect(fake.cancelled, isTrue);
    expect(find.text('Sign in with a passkey'), findsOneWidget);
    await t.tap(find.text('Sign in').last);
    await t.pump();
    expect(find.text('Enter your username and password.'), findsOneWidget);
  });

  testWidgets('Settings has a Manage account link to key.zuxi.me/account', (t) async {
    t.view.physicalSize = const Size(390, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(MaterialApp(theme: watchyTheme(Brightness.dark, WatchyType.phone), home: Scaffold(body: SettingsView(prefs: prefs, username: 'alice', onSignOut: () {}))));
    expect(find.text('Manage account'), findsOneWidget);
    expect(accountUrl, 'https://key.zuxi.me/account');
  });
}
