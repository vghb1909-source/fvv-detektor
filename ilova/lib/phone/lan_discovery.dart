// Ulangan Wi-Fi tarmog'idagi qurilmalarni topish — faqat yengil "kim bor?" so'rovlari:
//  • ONVIF WS-Discovery (UDP 3702) — IP-kameralar va registratorlar o'zini tanitadi
//  • SSDP (UDP 1900) — "aqlli" qurilmalar o'z turini aytadi
// Portlarni skanerlash va qurilmalarga kirishga urinish YO'Q.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

class LanDevice {
  final String ip;
  String name = '';
  bool onvif = false;
  final Set<String> infos = {};
  LanDevice(this.ip);
  String get info => infos.take(3).join(' | ');
}

String _uuid() {
  final r = Random();
  String h(int n) => List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
  return '${h(8)}-${h(4)}-4${h(3)}-a${h(3)}-${h(12)}';
}

String _wsdProbe() => '<?xml version="1.0" encoding="UTF-8"?>'
    '<e:Envelope xmlns:e="http://www.w3.org/2003/05/soap-envelope" '
    'xmlns:w="http://schemas.xmlsoap.org/ws/2004/08/addressing" '
    'xmlns:d="http://schemas.xmlsoap.org/ws/2005/04/discovery" '
    'xmlns:dn="http://www.onvif.org/ver10/network/wsdl">'
    '<e:Header><w:MessageID>uuid:${_uuid()}</w:MessageID>'
    '<w:To e:mustUnderstand="true">urn:schemas-xmlsoap-org:ws:2005:04:discovery</w:To>'
    '<w:Action e:mustUnderstand="true">http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe</w:Action>'
    '</e:Header><e:Body><d:Probe><d:Types>dn:NetworkVideoTransmitter</d:Types></d:Probe>'
    '</e:Body></e:Envelope>';

const _ssdpSearch = 'M-SEARCH * HTTP/1.1\r\n'
    'HOST: 239.255.255.250:1900\r\n'
    'MAN: "ssdp:discover"\r\n'
    'MX: 2\r\n'
    'ST: ssdp:all\r\n\r\n';

String _decode(String s) {
  try {
    return Uri.decodeComponent(s);
  } catch (_) {
    return s;
  }
}

void _parseOnvif(String x, LanDevice d) {
  d.onvif = true;
  d.infos.add('ONVIF');
  final scopes = RegExp(r'<[^>]*Scopes[^>]*>([^<]*)<').firstMatch(x)?.group(1) ?? '';
  String? scope(String k) {
    final m = RegExp('onvif://www\\.onvif\\.org/$k/(\\S+)').firstMatch(scopes);
    return m == null ? null : _decode(m.group(1)!);
  }

  final name = [scope('name'), scope('hardware')].whereType<String>().join(' ').trim();
  if (name.isNotEmpty) d.name = name;
}

void _parseSsdp(String t, LanDevice d) {
  String? h(String k) => RegExp('^$k:[ \\t]*(.*)\$', caseSensitive: false, multiLine: true)
      .firstMatch(t)
      ?.group(1)
      ?.trim();
  final server = h('SERVER');
  final st = h('ST');
  if (server != null && server.isNotEmpty) {
    d.infos.add(server.length > 60 ? server.substring(0, 60) : server);
    if (d.name.isEmpty) d.name = server.length > 40 ? server.substring(0, 40) : server;
  }
  if (st != null && st.contains(':device:')) d.infos.add(st.split(':device:').last);
}

/// Telefon Wi-Fi'ga ulangan bo'lishi kerak. ~3,5 soniya davom etadi.
Future<List<LanDevice>> discoverLan({Duration wait = const Duration(seconds: 3)}) async {
  final found = <String, LanDevice>{};
  final sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  final group = InternetAddress('239.255.255.250');

  sock.listen((ev) {
    if (ev != RawSocketEvent.read) return;
    final dg = sock.receive();
    if (dg == null) return;
    final text = utf8.decode(dg.data, allowMalformed: true);
    final d = found.putIfAbsent(dg.address.address, () => LanDevice(dg.address.address));
    if (text.contains('ProbeMatch')) {
      _parseOnvif(text, d);
    } else if (text.startsWith('HTTP/1.1 200') || text.startsWith('NOTIFY')) {
      _parseSsdp(text, d);
    }
  });

  final probe = utf8.encode(_wsdProbe());
  final search = utf8.encode(_ssdpSearch);
  for (var i = 0; i < 2; i++) {
    sock.send(probe, group, 3702);
    sock.send(search, group, 1900);
    await Future.delayed(const Duration(milliseconds: 300));
  }
  await Future.delayed(wait);
  sock.close();
  return found.values.toList();
}
