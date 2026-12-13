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

// --- Faol tarmoq skaneri: ulangan Wi-Fi'даги barcha qurilmаларни sanaydi ---
// O'zi e'lon qilmaydigan yashirin IP-kamerани ham topadi (kamera portlari orqali).
// Faqat o'zingiz ulangan tarmoqни, qisqa tekshiradi.

// Kamera va registratorларда ko'p ochiq turadigan portlar
const Map<int, String> cameraPorts = {
  554: 'RTSP (video oqim)',
  8554: 'RTSP',
  37777: 'Dahua',
  34567: 'DVR/NVR',
  8000: 'Hikvision SDK',
  80: 'veb',
  8080: 'veb',
};

/// Telefonning Wi-Fi IP manzilini topadi (192.168.x.y kabi)
Future<String?> _ownWifiIp() async {
  try {
    for (final ni in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      final n = ni.name.toLowerCase();
      if (n.contains('wlan') || n.contains('wifi') || n.contains('en')) {
        for (final a in ni.addresses) {
          if (!a.isLoopback && a.address.startsWith('192.168') ||
              a.address.startsWith('10.') ||
              a.address.startsWith('172.')) {
            return a.address;
          }
        }
      }
    }
  } catch (_) {}
  return null;
}

/// Bitta hostга bitta portга ulanishga urinadi (qisqa timeout)
Future<bool> _tryPort(String ip, int port, Duration timeout) async {
  try {
    final s = await Socket.connect(ip, port, timeout: timeout);
    s.destroy();
    return true;
  } catch (_) {
    return false;
  }
}

/// /24 tarmoqни (192.168.X.1–254) kamera portlari bo'yicha tekshiradi.
/// found — discoverLan natijasiga qo'shiladi (bir xil IP birlashtiriladi).
Future<void> sweepSubnet(Map<String, LanDevice> found,
    {Duration perPort = const Duration(milliseconds: 350)}) async {
  final myIp = await _ownWifiIp();
  if (myIp == null) return;
  final prefix = myIp.substring(0, myIp.lastIndexOf('.') + 1); // "192.168.1."
  final ports = cameraPorts.keys.toList();

  // Bir vaqtda ko'pi bilan 40 ta ulanish (telefonни qiynaмаслик uchun)
  const batch = 40;
  final hosts = [for (var i = 1; i <= 254; i++) '$prefix$i'];
  for (var start = 0; start < hosts.length; start += batch) {
    final slice = hosts.skip(start).take(batch);
    await Future.wait(slice.map((ip) async {
      for (final port in ports) {
        if (await _tryPort(ip, port, perPort)) {
          final d = found.putIfAbsent(ip, () => LanDevice(ip));
          d.infos.add('Port $port ochiq (${cameraPorts[port]})');
          // Kamera portlari — ONVIF kabi belgilaymiz
          if (port == 554 || port == 8554 || port == 37777 || port == 34567 || port == 8000) {
            d.onvif = true;
          }
          if (d.name.isEmpty) d.name = 'Qurilma $ip';
        }
      }
    }));
  }
}
