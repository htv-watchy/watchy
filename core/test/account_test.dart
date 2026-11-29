import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchy_core/account.dart';
import 'package:watchy_core/auth.dart';
import 'package:watchy_core/ui.dart' show fmtTime;

/// A fake key backend: profile and prefs in memory, every call logged as "METHOD path body".
class FakeServer {
  Map<String, Object?> profile = {'display_name': null, 'avatar': {'kind': 'letter'}};
  Map<String, Object?> prefs = {'autoplay': true, 'start_muted': false, 'auto_switch': true, 'preferred_feed': 'any', 'time_format': '12h', 'start_view': 'home', 'favourite_teams': <String>[]};
  final calls = <String>[];
  final auth = <String?>[];
  bool down = false, signedOut = false, patchDown = false;
  Future<void>? gate; // holds GETs until it completes

  late final client = MockClient((r) async {
    calls.add('${r.method} ${r.url.path}${r.body.isEmpty ? '' : ' ${r.body}'}');
    auth.add(r.headers['Authorization']);
    if (down) throw http.ClientException('offline');
    if (signedOut) return http.Response('{"error":"Signed out"}', 401);
    if (r.method == 'GET' && gate != null) await gate;
    if (r.method == 'PATCH' && patchDown) return http.Response('', 503);
    final j = r.body.isEmpty ? null : jsonDecode(r.body) as Map<String, dynamic>;
    switch ('${r.method} ${r.url.path}') {
      case 'GET /api/me/profile':
        return http.Response(jsonEncode(profile), 200);
      case 'PATCH /api/me/profile':
        if (j!.containsKey('display_name')) profile['display_name'] = j['display_name'];
        if (j.containsKey('avatar')) profile['avatar'] = j['avatar'];
        return http.Response(jsonEncode(profile), 200);
      case 'DELETE /api/me/avatar':
        profile['avatar'] = {'kind': 'letter'};
        return http.Response(jsonEncode(profile), 200);
      case 'GET /api/me/avatar':
        return http.Response.bytes([1, 2, 3, 4], 200, headers: {'content-type': 'image/webp'});
      case 'GET /api/me/prefs':
        return http.Response(jsonEncode(prefs), 200);
      case 'PATCH /api/me/prefs':
        if (j!['time_format'] == 'bad') return http.Response('{"error":"time_format must be one of 12h, 24h."}', 400);
        prefs.addAll(j);
        return http.Response(jsonEncode(prefs), 200);
    }
    return http.Response('', 404);
  });

  int count(String prefix) => calls.where((c) => c.startsWith(prefix)).length;
}

void main() {
  late FakeServer server;
  late SharedPreferences prefs;
  String? token;

  Future<AccountSync> make(Map<String, Object> initial) async {
    SharedPreferences.setMockInitialValues({'username': 'marcus', ...initial});
    prefs = await SharedPreferences.getInstance();
    server = FakeServer();
    token = 'wdt_test';
    return AccountSync(prefs: prefs, token: () => token, username: () => 'marcus', client: server.client);
  }

  tearDown(() => clock24 = false);

  test('sync loads the profile and prefs with the device token and keeps a copy', () async {
    final a = await make({});
    server.profile = {'display_name': 'Marcus F', 'avatar': {'kind': 'icon', 'icon': 'hockey'}};
    server.prefs['favourite_teams'] = ['TOR', 'MTL'];
    server.prefs['time_format'] = '24h';
    server.prefs['start_view'] = 'guide';
    await a.sync();
    expect(server.auth, everyElement('Bearer wdt_test'));
    expect(a.profile!.displayName, 'Marcus F');
    expect(a.profile!.avatar, const Avatar.icon('hockey'));
    expect(a.favouriteTeam, 'TOR');
    expect(prefs.getString('favouriteTeam'), 'TOR'); // what Home reads
    expect(a.timeFormat, '24h');
    expect(clock24, isTrue);
    expect(fmtTime(DateTime(2026, 1, 1, 19, 5)), '19:05');
    expect(a.startView, 'guide');
    // A new launch shows the copy before the server answers.
    final b = AccountSync(prefs: prefs, token: () => null, username: () => 'marcus', client: server.client);
    expect(b.profile!.displayName, 'Marcus F');
    expect(b.favouriteTeam, 'TOR');
  });

  test('first sync sends the favourite team picked on this device when the account has none', () async {
    final a = await make({'favouriteTeam': 'VAN'});
    await a.sync();
    expect(server.calls, contains('PATCH /api/me/prefs {"favourite_teams":["VAN"]}'));
    expect(server.prefs['favourite_teams'], ['VAN']);
    expect(a.favouriteTeam, 'VAN');
    // Only once: clearing it on another app sticks.
    server.prefs['favourite_teams'] = <String>[];
    await a.sync();
    expect(server.count('PATCH'), 1);
    expect(a.favouriteTeam, isNull);
  });

  test("first sync keeps the account's favourite over this device's", () async {
    final a = await make({'favouriteTeam': 'VAN'});
    server.prefs['favourite_teams'] = ['MTL'];
    await a.sync();
    expect(server.count('PATCH'), 0);
    expect(a.favouriteTeam, 'MTL');
  });

  test('picking a favourite team puts it first and keeps the account’s others; None clears them', () async {
    final a = await make({});
    server.prefs['favourite_teams'] = ['MTL', 'BOS'];
    await a.sync();
    await a.setFavouriteTeam('BOS');
    expect(a.favouriteTeam, 'BOS'); // at once, before the server answers
    expect(await a.lastSave, isNull);
    expect(server.prefs['favourite_teams'], ['BOS', 'MTL']);
    await a.setFavouriteTeam(null);
    expect(await a.lastSave, isNull);
    expect(server.prefs['favourite_teams'], isEmpty);
    expect(a.favouriteTeam, isNull);
  });

  test('a change made offline waits and is sent first at the next sync', () async {
    final a = await make({});
    await a.sync();
    server.down = true;
    await a.setPrefs({'time_format': '24h'});
    expect(await a.lastSave, isNull);
    expect(a.timeFormat, '24h');
    expect(server.prefs['time_format'], '12h');
    server.down = false;
    server.calls.clear();
    await a.sync();
    expect(server.calls.first, 'PATCH /api/me/prefs {"time_format":"24h"}');
    expect(server.prefs['time_format'], '24h');
    expect(a.timeFormat, '24h');
    server.calls.clear();
    await a.sync();
    expect(server.count('PATCH'), 0); // nothing left pending
  });

  test('a change the server refuses is undone and its error returned', () async {
    final a = await make({});
    await a.sync();
    await a.setPrefs({'time_format': 'bad'});
    expect(await a.lastSave, contains('time_format'));
    expect(a.timeFormat, '12h');
  });

  test('display name and icon avatar save to the account; an uploaded photo is fetched and cached', () async {
    final a = await make({});
    await a.sync();
    expect(await a.updateProfile(setName: true, displayName: '  Marcus\n  F ', avatar: const Avatar.icon('cat')), isNull);
    expect(server.calls, contains('PATCH /api/me/profile {"display_name":"Marcus F","avatar":{"kind":"icon","icon":"cat"}}'));
    expect(shownName(a.profile, 'marcus'), 'Marcus F');
    server.profile['avatar'] = {'kind': 'image', 'url': '/api/me/avatar?v=0123456789abcdef'};
    await a.sync();
    expect(server.calls, contains('GET /api/me/avatar'));
    expect(a.avatarImage, [1, 2, 3, 4]);
    final b = AccountSync(prefs: prefs, token: () => null, username: () => 'marcus', client: server.client);
    expect(b.avatarImage, [1, 2, 3, 4]); // from the copy
    server.calls.clear();
    await a.sync();
    expect(server.count('GET /api/me/avatar'), 0); // same v: not fetched again
    expect(await a.removeAvatarImage(), isNull);
    expect(a.avatarImage, isNull);
    expect(a.profile!.avatar, const Avatar.letter());
  });

  test('clearing the name sends null; offline profile edits say so', () async {
    final a = await make({});
    server.profile['display_name'] = 'Old';
    await a.sync();
    expect(await a.updateProfile(setName: true, displayName: '   '), isNull);
    expect(server.calls.last, 'PATCH /api/me/profile {"display_name":null}');
    expect(a.profile!.displayName, isNull);
    server.down = true;
    expect(await a.updateProfile(setName: true, displayName: 'New'), contains("Can’t reach"));
  });

  test('a 401 throws AuthException; sign-out forgets the synced copy', () async {
    final a = await make({});
    server.profile['display_name'] = 'Marcus F';
    server.prefs['favourite_teams'] = ['TOR'];
    server.prefs['time_format'] = '24h';
    await a.sync();
    server.signedOut = true;
    await expectLater(a.sync(), throwsA(isA<AuthException>()));
    await a.clear();
    expect(a.profile, isNull);
    expect(a.favouriteTeam, isNull);
    expect(a.timeFormat, '12h');
    expect(clock24, isFalse);
  });

  test('signed out (no token): no calls', () async {
    final a = await make({});
    token = null;
    await a.sync();
    expect(server.calls, isEmpty);
  });

  test('teams this app does not know stay on the account when a team is picked here', () async {
    final a = await make({});
    server.prefs['favourite_teams'] = ['XYZ', 'MTL'];
    await a.sync();
    expect(a.favouriteTeam, 'MTL'); // the first one this app knows
    await a.setFavouriteTeam('BOS');
    await a.lastSave;
    expect(server.prefs['favourite_teams'], ['BOS', 'XYZ', 'MTL']);
  });

  test('a change still waiting (server 503) shows over the synced values', () async {
    final a = await make({});
    await a.sync();
    server.patchDown = true;
    await a.setPrefs({'time_format': '24h'});
    await a.lastSave;
    await a.sync();
    expect(a.timeFormat, '24h');
    server.patchDown = false;
    await a.sync();
    expect(server.prefs['time_format'], '24h');
  });

  test('a change made while a sync is loading is not overwritten by its answer', () async {
    final a = await make({});
    final gate = Completer<void>();
    server.gate = gate.future;
    final s = a.sync();
    await Future<void>.delayed(Duration.zero);
    await a.setPrefs({'time_format': '24h'});
    await a.lastSave; // PATCH answers first
    gate.complete();
    await s;
    expect(a.timeFormat, '24h');
  });

  test('answers that arrive after sign-out are dropped', () async {
    final a = await make({});
    server.profile['display_name'] = 'Marcus F';
    server.prefs['favourite_teams'] = ['TOR'];
    final gate = Completer<void>();
    server.gate = gate.future;
    final s = a.sync();
    await Future<void>.delayed(Duration.zero);
    await a.clear();
    gate.complete();
    await s;
    expect(a.profile, isNull);
    expect(a.favouriteTeam, isNull);
  });

  test('avatar letter and tone match the website', () {
    expect(avatarLetter('marcus'), 'M');
    expect(avatarLetter('  émile'), 'É');
    expect(avatarLetter(''), '?');
    // watchy-web avatarTone: marcus → #0A7A5A, alice → #0B6BC4, Zoë → #A34A00.
    expect(avatarTone('marcus'), 0xFF0A7A5A);
    expect(avatarTone('alice'), 0xFF0B6BC4);
    expect(avatarTone('Zoë'), 0xFFA34A00);
    expect(cleanDisplayName(' a\tb\u0007  c '), 'a b c');
  });

  test('avatar parsing accepts only the contract’s shapes', () {
    expect(Avatar.parse({'kind': 'icon', 'icon': 'game-controller'}), const Avatar.icon('game-controller'));
    expect(Avatar.parse({'kind': 'icon', 'icon': 'skull'}), const Avatar.letter());
    expect(Avatar.parse({'kind': 'image', 'url': 'https://evil.example/x.png'}), const Avatar.letter());
    expect(Avatar.parse(null), const Avatar.letter());
  });
}
