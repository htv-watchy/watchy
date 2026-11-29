import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:watchy_core/auth.dart';
import 'package:watchy_core/models.dart';
import 'package:watchy_core/remote.dart';
import 'package:watchy_core/remote_control.dart';
import 'package:watchy_core/remote_key.dart';
import 'package:watchy_core/remote_link.dart';
import 'package:watchy_core/remote_proto.dart';

import 'remote_test.dart' show FakeLan, FakeReceiver, FakeRelay;

// Real loopback sockets: kept apart from the widget tests, whose binding mocks HttpClient.

final _keyBytes = List<int>.generate(32, (i) => i);

RemoteKeys _keys() => RemoteKeys(
      token: () => 'wdt_x',
      secrets: MemorySecrets(),
      client: MockClient((_) async => http.Response(jsonEncode({'key': b64u(_keyBytes), 'key_id': 'rk_AAAAAAAA', 'device_id': 'phone1'}), 200)),
    );

Future<void> _until(bool Function() ok) async {
  final end = DateTime.now().add(const Duration(seconds: 5));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('condition not met');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Channel ch(String id, String game, String provider) => Channel(id: id, name: '$game · $provider', game: game, provider: provider, url: 'u$id');

void main() {
  test('direct auth carries the optional name', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final auth = Completer<Map<String, dynamic>>();
    server.listen((req) async {
      final ws = await WebSocketTransformer.upgrade(req);
      ws.add(jsonEncode({'type': 'hello', 'v': 1, 'device_id': 'tv1', 'key_id': 'rk_AAAAAAAA', 'nonce': newNonce()}));
      ws.listen((d) { if (!auth.isCompleted) auth.complete(jsonDecode(d as String) as Map<String, dynamic>); });
    });
    final key = (key: _keyBytes, keyId: 'rk_AAAAAAAA', deviceId: 'phone1', fetchedAt: DateTime.now());
    unawaited(DirectLink.connect(host: '127.0.0.1', port: server.port, key: key, name: "marcus's iPhone").then<void>((l) => l.close(), onError: (_) {}));
    final m = await auth.future;
    expect(m['type'], 'auth');
    expect(m['name'], "marcus's iPhone");
    await server.close(force: true);
  });

  test('watch: connects, opens the broadcast on the TV and reads its state', () async {
    final tv = await FakeReceiver().start();
    final relay = await FakeRelay(presence: [{'device_id': 'tv1', 'name': 'Living room TV'}]).start();
    final lan = FakeLan()
      ..current = [(name: 'Living room TV', txt: {'v': '1', 'id': 'tv1', 'acct': accountTag(_keyBytes), 'kind': 'tv'}, addrs: ['127.0.0.1'], port: tv.port)];
    final remote = RemoteControl(RemoteHub(keys: _keys(), relay: RelayClient(token: () => 'wdt_x', name: 'Phone', url: relay.url), lan: lan));
    await remote.start();
    await _until(() => remote.receivers.isNotEmpty && remote.receivers.first.reach == ReceiverReach.wifi);
    await remote.watch(remote.receivers.first, ch('htv-9', 'CAR @ EDM', 'SN'));
    expect(remote.error, isNull);
    expect(remote.status, RemoteStatus.direct);
    expect(remote.targetName, 'Living room TV');
    final open = tv.commands.firstWhere((c) => c['type'] == 'open');
    expect(open['channel'], 'htv-9');
    await _until(() => remote.tv != null);
    expect(remote.tv!.onPlayer, isFalse);
    expect(remote.updatedAt, isNotNull);
    remote.disconnect();
    expect((remote.active, remote.tv), (false, null));
    remote.dispose();
    await relay.stop();
    await tv.stop();
  });
}
