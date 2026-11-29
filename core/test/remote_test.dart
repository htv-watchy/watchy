import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:watchy_core/auth.dart';
import 'package:watchy_core/remote.dart';
import 'package:watchy_core/remote_key.dart';
import 'package:watchy_core/remote_lan.dart';
import 'package:watchy_core/remote_link.dart';
import 'package:watchy_core/remote_proto.dart';

final _keyBytes = List<int>.generate(32, (i) => i);
final _otherBytes = List<int>.generate(32, (i) => 255 - i);
RemoteKey _key({List<int>? bytes, String kid = 'rk_AAAAAAAA', String dev = 'phone1'}) =>
    (key: bytes ?? _keyBytes, keyId: kid, deviceId: dev, fetchedAt: DateTime.now());

/// A receiver on loopback that runs the receiver side of the handshake, then answers each
/// signed command with a signed ack (and a state for get_state).
class FakeReceiver {
  final String id;
  List<int> key;
  String keyId;
  bool sendHello = true, badM2 = false;
  late HttpServer server;
  final commands = <Map<String, dynamic>>[];
  final sockets = <WebSocket>[];
  FakeReceiver({this.id = 'tv1', List<int>? key, this.keyId = 'rk_AAAAAAAA'}) : key = key ?? _keyBytes;

  int get port => server.port;

  Future<FakeReceiver> start({int port = 0}) async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    server.listen((req) async {
      if (req.uri.path != '/remote') { req.response.statusCode = 404; await req.response.close(); return; }
      final ws = await WebSocketTransformer.upgrade(req);
      sockets.add(ws);
      final nr = newNonce();
      FrameCodec? codec;
      String? nc, ctrl;
      if (sendHello) ws.add(jsonEncode({'type': 'hello', 'v': 1, 'device_id': id, 'key_id': keyId, 'nonce': nr}));
      ws.listen((d) {
        if (codec == null) {
          final m = jsonDecode(d as String) as Map<String, dynamic>;
          if (m['type'] != 'auth') { ws.close(4401, 'bad_mac'); return; }
          if (m['key_id'] != keyId) { ws.close(4401, 'key_mismatch'); return; }
          nc = m['nonce'] as String;
          ctrl = m['device_id'] as String;
          if (!macEquals(m['mac'] as String, controllerMac(key, nr, nc!, id))) { ws.close(4401, 'bad_mac'); return; }
          ws.add(jsonEncode({'type': 'auth_ok', 'mac': badM2 ? 'x' : receiverMac(key, nr, nc!, ctrl!)}));
          codec = FrameCodec(sessionKey(key, nr, nc!));
          return;
        }
        final m = codec!.decode(d as String);
        commands.add(m);
        ws.add(codec!.encode({'type': 'ack', 'id': m['id'], 'ok': true}));
        if (m['type'] == 'get_state') ws.add(codec!.encode({'type': 'state', 'screen': 'home', 'playing': false, 'via': 'direct'}));
      });
    });
    return this;
  }

  Future<void> stop() async {
    for (final s in sockets) { await s.close(); }
    await server.close(force: true);
  }
}

/// A relay on loopback: join → ready + presence, send → msg to the receiver, which acks.
class FakeRelay {
  late HttpServer server;
  final joins = <Map<String, dynamic>>[];
  final sends = <Map<String, dynamic>>[];
  List<Map<String, Object?>> presence;
  int? closeOnJoin;
  String closeReason = '';
  WebSocket? ws;
  FakeRelay({this.presence = const []});

  Uri get url => Uri.parse('ws://127.0.0.1:${server.port}/api/remote/ws');

  Future<FakeRelay> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final s = ws = await WebSocketTransformer.upgrade(req);
      s.listen((d) {
        final m = jsonDecode(d as String) as Map<String, dynamic>;
        switch (m['type']) {
          case 'join':
            joins.add(m);
            if (closeOnJoin != null) { s.close(closeOnJoin, closeReason); return; }
            s.add(jsonEncode({'type': 'ready', 'device_id': 'phone1'}));
            s.add(jsonEncode({'type': 'presence', 'receivers': presence}));
          case 'send':
            sends.add(m);
            final msg = m['msg'] as Map<String, dynamic>;
            if (!presence.any((p) => p['device_id'] == m['to'])) {
              s.add(jsonEncode({'type': 'error', 'code': 'offline', 'to': m['to']}));
              return;
            }
            s.add(jsonEncode({'type': 'msg', 'from': m['to'], 'msg': {'type': 'ack', 'id': msg['id'], 'ok': true}}));
            if (msg['type'] == 'get_state') {
              s.add(jsonEncode({'type': 'msg', 'from': m['to'], 'msg': {'type': 'state', 'screen': 'player', 'via': 'relay'}}));
            }
        }
      });
    });
    return this;
  }

  Future<void> stop() async {
    await ws?.close();
    await server.close(force: true);
  }
}

class FakeLan implements LanBrowser {
  final _c = StreamController<List<LanService>>.broadcast();
  List<LanService> current = const [];
  void set(List<LanService> s) { current = s; _c.add(s); }
  @override
  Stream<List<LanService>> get services => _c.stream;
  @override
  Future<void> start() async => _c.add(current);
  @override
  Future<void> stop() async {}
}

RemoteKeys _keys({List<int>? bytes, String kid = 'rk_AAAAAAAA', List<http.Request>? calls}) => RemoteKeys(
      token: () => 'wdt_x',
      secrets: MemorySecrets(),
      client: MockClient((r) async {
        calls?.add(r);
        return http.Response(jsonEncode({'key': b64u(bytes ?? _keyBytes), 'key_id': kid, 'device_id': 'phone1'}), 200);
      }),
    );

Future<void> _until(bool Function() ok, {Duration timeout = const Duration(seconds: 5)}) async {
  final end = DateTime.now().add(timeout);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('condition not met');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  group('wire', () {
    test('MACs, session key and account tag follow the contract strings', () {
      expect(controllerMac(_keyBytes, 'NR', 'NC', 'tv1'), hmacB64(_keyBytes, 'watchy-remote-v1|controller|NR|NC|tv1'));
      expect(receiverMac(_keyBytes, 'NR', 'NC', 'phone1'), hmacB64(_keyBytes, 'watchy-remote-v1|receiver|NR|NC|phone1'));
      expect(sessionKey(_keyBytes, 'NR', 'NC'), hmacBytes(_keyBytes, 'watchy-remote-v1|session|NR|NC'));
      final tag = accountTag(_keyBytes);
      expect(tag, matches(RegExp(r'^[0-9a-f]{16}$')));
      expect(tag, isNot(accountTag(_otherBytes)));
      expect(b64uDecode(newNonce()), hasLength(16));
      expect(newNonce(), isNot(contains('=')));
    });

    test('frames are signed, ordered and checked', () {
      final s = sessionKey(_keyBytes, 'a', 'b');
      final tx = FrameCodec(s), rx = FrameCodec(s);
      final f1 = tx.encode({'type': 'play', 'id': '1'});
      final f2 = tx.encode({'type': 'pause', 'id': '2'});
      expect(rx.decode(f1), {'type': 'play', 'id': '1', 'seq': 1});
      expect(rx.decode(f2)['seq'], 2);
      expect(() => rx.decode(f1), throwsA(isA<RemoteClosed>().having((e) => e.reason, 'reason', 'replay')));
      final tampered = f2.replaceFirst('pause', 'pausx');
      expect(() => FrameCodec(s).decode(tampered), throwsA(isA<RemoteClosed>().having((e) => e.reason, 'reason', 'bad_mac')));
      expect(() => FrameCodec(sessionKey(_otherBytes, 'a', 'b')).decode(f1), throwsA(isA<RemoteClosed>()));
    });

    test('LAN TXT and addresses', () {
      expect(parseLanTxt({'v': '1', 'id': 'tv1', 'acct': 'ab', 'kind': 'tv'}), (id: 'tv1', acct: 'ab', kind: 'tv'));
      expect(parseLanTxt({'v': '2', 'id': 'tv1', 'acct': 'ab'}), isNull);
      expect(parseLanTxt({'v': '1', 'acct': 'ab'}), isNull);
      expect(orderAddrs(['fe80::1', '2001:db8::1', '192.168.1.20', '192.168.1.20']), ['192.168.1.20', '2001:db8::1']);
    });

    test('relay URL follows the auth origin', () {
      expect(RelayClient.relayUrl('https://watchy.zuxi.me').toString(), 'wss://watchy.zuxi.me/api/remote/ws');
      expect(RelayClient.relayUrl().toString(), 'wss://watchy.zuxi.me/api/remote/ws'); // the default origin
      expect(RelayClient.relayUrl('http://localhost:8080').toString(), 'ws://localhost:8080/api/remote/ws');
    });
  });

  group('remote key', () {
    test('fetches, stores, reuses for 6 hours, then refreshes', () async {
      var now = DateTime(2026, 11, 28, 12);
      final calls = <http.Request>[];
      final secrets = MemorySecrets();
      RemoteKeys make() => RemoteKeys(
            token: () => 'wdt_x',
            secrets: secrets,
            now: () => now,
            client: MockClient((r) async {
              calls.add(r);
              return http.Response(jsonEncode({'key': b64u(_keyBytes), 'key_id': 'rk_AAAAAAAA', 'device_id': 'phone1'}), 200);
            }),
          );
      final k = make();
      final got = await k.get();
      expect(got!.keyId, 'rk_AAAAAAAA');
      expect(calls.single.url.path, '/api/remote/key');
      expect(calls.single.headers['Authorization'], 'Bearer wdt_x');
      expect(k.tag, accountTag(_keyBytes));
      expect(secrets.values[RemoteKeys.storeKey], isNotNull);

      // A new launch reads the stored key while it is fresh.
      now = now.add(const Duration(hours: 5));
      final k2 = make();
      expect((await k2.get())!.deviceId, 'phone1');
      expect(calls, hasLength(1));
      now = now.add(const Duration(hours: 2));
      await k2.get();
      expect(calls, hasLength(2));
      await k2.get(force: true);
      expect(calls, hasLength(3));
    });

    test('401 forgets the key and throws AuthException; a network error keeps it', () async {
      var code = 200;
      final secrets = MemorySecrets();
      final k = RemoteKeys(
        token: () => 'wdt_x',
        secrets: secrets,
        client: MockClient((r) async => code == 0 ? throw Exception('down') : http.Response(jsonEncode({'key': b64u(_keyBytes), 'key_id': 'rk_A', 'device_id': 'd'}), code)),
      );
      await k.get();
      code = 0;
      expect((await k.get(force: true))?.keyId, 'rk_A');
      code = 401;
      await expectLater(k.get(force: true), throwsA(isA<AuthException>()));
      expect(k.current, isNull);
      expect(secrets.values.containsKey(RemoteKeys.storeKey), isFalse);
    });

    test('rejects a key that is not 32 bytes', () async {
      final k = RemoteKeys(token: () => 't', secrets: MemorySecrets(), client: MockClient((r) async => http.Response(jsonEncode({'key': b64u([1, 2]), 'key_id': 'rk', 'device_id': 'd'}), 200)));
      await expectLater(k.fetch(), throwsA(isA<ApiException>()));
    });
  });

  group('direct link (fake receiver)', () {
    late FakeReceiver tv;
    setUp(() async => tv = await FakeReceiver().start());
    tearDown(() => tv.stop());

    test('handshake, then signed commands and state both ways', () async {
      final link = await DirectLink.connect(host: '127.0.0.1', port: tv.port, key: _key(), receiverId: 'tv1');
      final got = <Map<String, dynamic>>[];
      link.messages.listen(got.add);
      expect(link.send({'type': 'get_state', 'id': 'c1'}), isTrue);
      await _until(() => got.length == 2);
      expect(tv.commands.single, {'type': 'get_state', 'id': 'c1', 'seq': 1});
      expect(got[0]['type'], 'ack');
      expect(got[1]['type'], 'state');
      await link.close();
    });

    test('key_id mismatch → KeyMismatch', () async {
      tv.keyId = 'rk_BBBBBBBB';
      await expectLater(DirectLink.connect(host: '127.0.0.1', port: tv.port, key: _key()), throwsA(isA<KeyMismatch>()));
    });

    test('same key_id but other key → receiver closes bad_mac', () async {
      tv.key = _otherBytes;
      await expectLater(DirectLink.connect(host: '127.0.0.1', port: tv.port, key: _key()),
          throwsA(isA<HandshakeFailed>().having((e) => e.reason, 'reason', 'bad_mac')));
    });

    test('a receiver that cannot prove the key (bad M2) is refused', () async {
      tv.badM2 = true;
      await expectLater(DirectLink.connect(host: '127.0.0.1', port: tv.port, key: _key()),
          throwsA(isA<HandshakeFailed>().having((e) => e.reason, 'reason', 'bad_mac')));
    });

    test('wrong device id is refused', () async {
      await expectLater(DirectLink.connect(host: '127.0.0.1', port: tv.port, key: _key(), receiverId: 'tv2'), throwsA(isA<HandshakeFailed>()));
    });

    test('no hello within 1.5 s → timeout', () async {
      tv.sendHello = false;
      final sw = Stopwatch()..start();
      await expectLater(DirectLink.connect(host: '127.0.0.1', port: tv.port, key: _key()),
          throwsA(isA<HandshakeFailed>().having((e) => e.reason, 'reason', 'timeout')));
      expect(sw.elapsedMilliseconds, lessThan(2500));
    });

    test('nothing listening → connect fails fast', () async {
      final port = tv.port;
      await tv.stop();
      await expectLater(DirectLink.connect(host: '127.0.0.1', port: port, key: _key()), throwsA(isA<HandshakeFailed>()));
    });
  });

  group('relay client', () {
    test('joins as controller, gets presence, sends and receives', () async {
      final relay = await FakeRelay(presence: [
        {'device_id': 'tv1', 'name': 'Living room TV', 'kind': 'tv', 'platform': 'androidtv', 'lan': {'addrs': ['192.168.1.20'], 'port': 47800}},
      ]).start();
      final c = RelayClient(token: () => 'wdt_x', name: 'Phone', url: relay.url)..start();
      expect(await c.waitReady(), isTrue);
      await _until(() => c.receivers.isNotEmpty);
      expect(relay.joins.single, {'type': 'join', 'token': 'wdt_x', 'role': 'controller', 'name': 'Phone'});
      expect(c.receivers.single.lanAddrs, ['192.168.1.20']);
      expect(c.receivers.single.lanPort, 47800);
      final link = c.linkTo('tv1')!;
      final got = <Map<String, dynamic>>[];
      link.messages.listen(got.add);
      link.send({'type': 'play', 'id': 'x'});
      await _until(() => got.isNotEmpty);
      expect(relay.sends.single, {'type': 'send', 'to': 'tv1', 'msg': {'type': 'play', 'id': 'x'}});
      expect(got.single, {'type': 'ack', 'id': 'x', 'ok': true});
      await c.stop();
      await relay.stop();
    });

    test('4401 signs out and does not reconnect', () async {
      final relay = FakeRelay()..closeOnJoin = 4401;
      relay.closeReason = 'bad_token';
      await relay.start();
      String? why;
      final c = RelayClient(token: () => 'wdt_x', name: 'Phone', url: relay.url, onSignedOut: (r) => why = r, backoff: (_) => Duration.zero)..start();
      await _until(() => why != null);
      expect(why, 'bad_token');
      expect(c.down, RelayDown.signedOut);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(relay.joins, hasLength(1));
      await relay.stop();
    });

    test('reconnects after a drop', () async {
      final relay = await FakeRelay().start();
      final c = RelayClient(token: () => 'wdt_x', name: 'Phone', url: relay.url, backoff: (_) => const Duration(milliseconds: 10))..start();
      expect(await c.waitReady(), isTrue);
      await relay.ws!.close(1011);
      await _until(() => relay.joins.length == 2 && c.ready);
      await c.stop();
      await relay.stop();
    });
  });

  group('hub and session: path choice and fallback', () {
    late FakeReceiver tv;
    late FakeRelay relay;
    late FakeLan lan;
    late RemoteHub hub;
    final tag = accountTag(_keyBytes);
    LanService svc(int port, {String acct = '', String id = 'tv1'}) =>
        (name: 'Living room TV', txt: {'v': '1', 'id': id, 'acct': acct.isEmpty ? tag : acct, 'kind': 'tv'}, addrs: ['127.0.0.1'], port: port);

    Future<void> setUpHub({List<Map<String, Object?>> presence = const [], Duration retry = const Duration(seconds: 60), RemoteKeys? keys}) async {
      relay = await FakeRelay(presence: presence).start();
      lan = FakeLan();
      hub = RemoteHub(
        keys: keys ?? _keys(),
        relay: RelayClient(token: () => 'wdt_x', name: 'Phone', url: relay.url),
        lan: lan,
        directRetry: retry,
      );
    }

    setUp(() async => tv = await FakeReceiver().start());
    tearDown(() async {
      await hub.stop();
      await relay.stop();
      await tv.stop();
    });

    test('merges mDNS and presence, filters other accounts and itself', () async {
      await setUpHub(presence: [
        {'device_id': 'tv1', 'name': 'Living room TV', 'kind': 'tv', 'platform': 'androidtv'},
        {'device_id': 'tv3', 'name': 'Bedroom (Samsung)', 'kind': 'tv', 'platform': 'tizen'},
      ]);
      lan.current = [svc(tv.port), svc(1, acct: 'ffffffffffffffff', id: 'other'), svc(2, id: 'phone1')];
      await hub.start();
      await _until(() => hub.receivers.length == 2 && hub.receiver('tv1')!.onRelay);
      expect(hub.receiver('tv1')!.reach, ReceiverReach.wifi);
      expect(hub.receiver('tv3')!.reach, ReceiverReach.internet);
      expect(hub.receiver('other'), isNull);
      expect(hub.receiver('phone1'), isNull);
      expect(hub.receivers.first.id, 'tv1');
      lan.set(const []);
      await relay.ws!.close(1011);
      await _until(() => hub.receiver('tv1')!.reach == ReceiverReach.offline);
    });

    test('direct first when the receiver is on the LAN', () async {
      await setUpHub(presence: [{'device_id': 'tv1', 'name': 'TV'}]);
      lan.current = [svc(tv.port)];
      await hub.start();
      await _until(() => hub.receiver('tv1')?.onLan == true);
      final s = hub.open('tv1');
      await _until(() => s.status == RemoteStatus.direct && s.state != null);
      expect(s.path, RemotePath.direct);
      expect(s.state!['via'], 'direct');
      expect(await s.play(), (ok: true, error: null));
      expect(tv.commands.map((c) => c['type']), ['get_state', 'play']);
      expect(relay.sends, isEmpty);
      await s.close();
    });

    test('falls back to the relay when direct fails, then upgrades on network change', () async {
      final port = tv.port;
      await tv.stop();
      await setUpHub(presence: [{'device_id': 'tv1', 'name': 'TV', 'lan': {'addrs': ['127.0.0.1'], 'port': port}}]);
      await hub.start();
      await _until(() => hub.receiver('tv1')?.onRelay == true);
      final s = hub.open('tv1');
      await _until(() => s.status == RemoteStatus.relay && s.state != null);
      expect(s.state!['via'], 'relay');
      expect(await s.pause(), (ok: true, error: null));

      // The TV comes up on the same port; a network change switches to direct.
      tv = await _bindAt(port);
      hub.networkChanged();
      await _until(() => s.status == RemoteStatus.direct);
      expect(await s.setVolume(30), (ok: true, error: null));
      expect(tv.commands.last['type'], 'volume');
      expect(tv.commands.last['level'], 30);
      await s.close();
    });

    test('retries direct periodically while on the relay', () async {
      final port = tv.port;
      await tv.stop();
      await setUpHub(presence: [{'device_id': 'tv1', 'name': 'TV', 'lan': {'addrs': ['127.0.0.1'], 'port': port}}], retry: const Duration(milliseconds: 200));
      await hub.start();
      await _until(() => hub.receiver('tv1')?.onRelay == true);
      final s = hub.open('tv1');
      await _until(() => s.status == RemoteStatus.relay);
      tv = await _bindAt(port);
      await _until(() => s.status == RemoteStatus.direct);
      await s.close();
    });

    test('key_mismatch refetches the key once and retries', () async {
      final calls = <http.Request>[];
      var bytes = _otherBytes, kid = 'rk_OLD';
      final keys = RemoteKeys(
        token: () => 'wdt_x',
        secrets: MemorySecrets(),
        client: MockClient((r) async {
          calls.add(r);
          final res = http.Response(jsonEncode({'key': b64u(bytes), 'key_id': kid, 'device_id': 'phone1'}), 200);
          bytes = _keyBytes;
          kid = 'rk_AAAAAAAA';
          return res;
        }),
      );
      await setUpHub(keys: keys);
      await hub.start();
      // The old key gives another tag; publish the TV once the tag is known.
      lan.set([svc(tv.port, acct: accountTag(_otherBytes))]);
      await _until(() => hub.receiver('tv1')?.onLan == true);
      final s = hub.open('tv1');
      await _until(() => s.status == RemoteStatus.direct);
      expect(calls, hasLength(2));
      await s.close();
    });

    test('unreachable when neither path works, with the reason', () async {
      final port = tv.port;
      await tv.stop();
      await setUpHub();
      lan.current = [svc(port)];
      await hub.start();
      await _until(() => hub.receiver('tv1')?.onLan == true);
      final s = hub.open('tv1');
      await _until(() => s.status == RemoteStatus.unreachable, timeout: const Duration(seconds: 10));
      expect(s.failure, RemoteFailure.offline);
      expect(await s.play(), (ok: false, error: 'unreachable'));
      await s.close();
    });
  });
}

/// A fake receiver bound to [port] (the one an earlier receiver used).
Future<FakeReceiver> _bindAt(int port) => FakeReceiver().start(port: port);
