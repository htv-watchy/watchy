import 'dart:async';
import 'package:bonsoir/bonsoir.dart';
import 'remote_proto.dart';

/// A `_watchy._tcp` service found on the LAN, resolved.
typedef LanService = ({String name, Map<String, String> txt, List<String> addrs, int port});

/// Browses the LAN for receivers. [services] emits the full current list on every change.
abstract class LanBrowser {
  Stream<List<LanService>> get services;
  Future<void> start();
  Future<void> stop();
}

/// The TXT fields of a receiver, or null when the record isn't a v1 Watchy receiver.
({String id, String acct, String kind})? parseLanTxt(Map<String, String> txt) {
  final id = txt['id'], acct = txt['acct'];
  if (txt['v'] != '1' || id == null || id.isEmpty || acct == null || acct.isEmpty) return null;
  return (id: id, acct: acct, kind: txt['kind'] ?? 'tv');
}

/// IPv4 first: a link-local IPv6 address needs a zone id that a ws:// URL can't carry.
List<String> orderAddrs(Iterable<String> addrs) {
  final v4 = <String>[], v6 = <String>[];
  for (final a in addrs) {
    if (a.isEmpty) continue;
    if (a.contains(':')) {
      if (!a.contains('%') && !a.toLowerCase().startsWith('fe80')) v6.add(a);
    } else {
      v4.add(a);
    }
  }
  return {...v4, ...v6}.toList();
}

/// mDNS / DNS-SD through Bonsoir: NSD on Android (no runtime permission), Bonjour on Apple
/// (needs `NSLocalNetworkUsageDescription` and `NSBonjourServices` in Info.plist).
class BonsoirLanBrowser implements LanBrowser {
  BonsoirDiscovery? _d;
  StreamSubscription<BonsoirDiscoveryEvent>? _sub;
  final _found = <String, LanService>{};
  final _out = StreamController<List<LanService>>.broadcast();

  @override
  Stream<List<LanService>> get services => _out.stream;

  @override
  Future<void> start() async {
    if (_d != null) return;
    final d = BonsoirDiscovery(type: remoteServiceType, printLogs: false);
    _d = d;
    try {
      await d.initialize();
      _sub = d.eventStream?.listen((e) {
        switch (e) {
          case BonsoirDiscoveryServiceFoundEvent():
            d.serviceResolver.resolveService(e.service);
          case BonsoirDiscoveryServiceResolvedEvent():
            _put(e.service);
          case BonsoirDiscoveryServiceUpdatedEvent():
            _put(e.service);
          case BonsoirDiscoveryServiceLostEvent():
            if (_found.remove(e.service.name) != null) _emit();
          default:
        }
      });
      await d.start();
    } catch (_) {
      // No mDNS here (blocked, unsupported platform): the relay still works.
      await stop();
    }
  }

  void _put(BonsoirService? s) {
    if (s == null) return;
    _found[s.name] = (name: s.name, txt: s.attributes, addrs: orderAddrs(s.hostAddresses), port: s.port);
    _emit();
  }

  void _emit() => _out.add(_found.values.toList());

  @override
  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    final d = _d;
    _d = null;
    try { await d?.stop(); } catch (_) {}
    if (_found.isNotEmpty) {
      _found.clear();
      _emit();
    }
  }
}
