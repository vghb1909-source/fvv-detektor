// Qurilma bilan BLE orqali ishlash (PROTOKOL.md ga mos).
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:wifi_scan/wifi_scan.dart';

import '../data/risk.dart';
import '../phone/lan_discovery.dart';

class Uuids {
  static final service = Uuid.parse('7a3e1000-4c2b-4f8e-9d1a-2b6c5e8f0a01');
  static final rf = Uuid.parse('7a3e1001-4c2b-4f8e-9d1a-2b6c5e8f0a01');
  static final dev = Uuid.parse('7a3e1002-4c2b-4f8e-9d1a-2b6c5e8f0a01');
  static final ctrl = Uuid.parse('7a3e1003-4c2b-4f8e-9d1a-2b6c5e8f0a01');
  static final stat = Uuid.parse('7a3e1004-4c2b-4f8e-9d1a-2b6c5e8f0a01');
}

class RfSample {
  final int medMv, peakMv;
  final double medDb, peakDb;
  RfSample(this.medMv, this.peakMv, this.medDb, this.peakDb);
}

enum Conn { disconnected, connecting, connected }

class DetectorService extends ChangeNotifier {
  final _ble = FlutterReactiveBle();
  StreamSubscription<DiscoveredDevice>? _scanSub;
  StreamSubscription<ConnectionStateUpdate>? _connSub;
  final List<StreamSubscription> _subs = [];

  // Qidiruv
  final List<DiscoveredDevice> found = [];
  bool searching = false;
  String? error;

  // Ulanish
  Conn conn = Conn.disconnected;
  String? deviceId;

  // Ma'lumotlar
  RfSample? rf;
  final List<RfSample> history = [];
  final Map<String, FoundDevice> devices = {};
  Map<String, dynamic> status = {};

  // Joriy tekshiruv (hisobot uchun)
  DateTime sessionStart = DateTime.now();
  double sessionMaxMed = 0, sessionMaxPeak = 0;
  int? lensConfirmed; // null = linza tekshiruvi o'tkazilmagan

  void newSession() {
    sessionStart = DateTime.now();
    sessionMaxMed = 0;
    sessionMaxPeak = 0;
    lensConfirmed = null;
    devices.clear();
    notifyListeners();
  }

  void recordLens(int confirmed) {
    final prev = lensConfirmed ?? 0;
    lensConfirmed = confirmed > prev ? confirmed : prev;
    notifyListeners();
  }

  /// Oxirgi ~3 soniyadagi o'rtacha doimiy signal, dB
  double get recentRfMed {
    if (history.isEmpty) return 0;
    final last = history.length > 30 ? history.sublist(history.length - 30) : history;
    return last.map((s) => s.medDb).reduce((a, b) => a + b) / last.length;
  }

  bool get scanning => (status['scan'] ?? 0) != 0;
  bool get calibrating => (status['cal'] ?? 0) == 1;
  bool get calibrated => (status['base'] ?? 0) != 0;
  bool get muted => (status['mute'] ?? 0) == 1;
  int get batteryMv => (status['bat'] ?? 0) as int;

  // ---------- Qidirish ----------
  Future<void> search() async {
    await _scanSub?.cancel();
    found.clear();
    error = null;
    searching = true;
    notifyListeners();
    _scanSub = _ble
        .scanForDevices(withServices: [Uuids.service], scanMode: ScanMode.lowLatency)
        .listen((d) {
      if (!found.any((e) => e.id == d.id)) {
        found.add(d);
        notifyListeners();
      }
    }, onError: (e) {
      error = 'Qidiruv xatosi: $e';
      searching = false;
      notifyListeners();
    });
    Future.delayed(const Duration(seconds: 8), stopSearch);
  }

  Future<void> stopSearch() async {
    await _scanSub?.cancel();
    _scanSub = null;
    searching = false;
    notifyListeners();
  }

  // ---------- Ulanish ----------
  Future<void> connect(String id) async {
    await stopSearch();
    conn = Conn.connecting;
    deviceId = id;
    error = null;
    notifyListeners();
    _connSub = _ble
        .connectToDevice(id: id, connectionTimeout: const Duration(seconds: 10))
        .listen((u) async {
      if (u.connectionState == DeviceConnectionState.connected) {
        conn = Conn.connected;
        notifyListeners();
        await _onConnected(id);
      } else if (u.connectionState == DeviceConnectionState.disconnected) {
        _cleanup();
      }
    }, onError: (e) {
      error = 'Ulanish xatosi: $e';
      _cleanup();
    });
  }

  Future<void> disconnect() async => _cleanup();

  QualifiedCharacteristic _ch(Uuid c) => QualifiedCharacteristic(
      serviceId: Uuids.service, characteristicId: c, deviceId: deviceId!);

  Future<void> _onConnected(String id) async {
    try {
      await _ble.requestMtu(deviceId: id, mtu: 247); // iOS da o'zi kelishadi
    } catch (_) {}
    _subs.add(_ble.subscribeToCharacteristic(_ch(Uuids.rf)).listen(_onRf));
    _subs.add(_ble.subscribeToCharacteristic(_ch(Uuids.dev)).listen(_onDev));
    _subs.add(_ble.subscribeToCharacteristic(_ch(Uuids.stat)).listen(_onStat));
    try {
      _onStat(await _ble.readCharacteristic(_ch(Uuids.stat)));
    } catch (_) {}
  }

  void _cleanup() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _connSub?.cancel();
    _connSub = null;
    conn = Conn.disconnected;
    rf = null;
    history.clear();
    status = {};
    notifyListeners();
  }

  // ---------- Kelgan ma'lumotlar ----------
  void _onRf(List<int> v) {
    if (v.length < 8) return;
    final b = ByteData.sublistView(Uint8List.fromList(v));
    final s = RfSample(
      b.getUint16(0, Endian.little),
      b.getUint16(2, Endian.little),
      b.getInt16(4, Endian.little) / 10.0,
      b.getInt16(6, Endian.little) / 10.0,
    );
    rf = s;
    if (calibrated) {
      if (s.medDb > sessionMaxMed) sessionMaxMed = s.medDb;
      if (s.peakDb > sessionMaxPeak) sessionMaxPeak = s.peakDb;
    }
    history.add(s);
    if (history.length > 150) history.removeAt(0);
    notifyListeners();
  }

  void _onDev(List<int> v) {
    try {
      final j = jsonDecode(utf8.decode(v, allowMalformed: true)) as Map<String, dynamic>;
      final t = j['t'] as String;
      if (t == 'end') return;
      _add(FoundDevice(
        kind: t,
        mac: (j['m'] as String).toUpperCase(),
        rssi: j['r'] as int,
        name: ((t == 'w' ? j['s'] : j['n']) ?? '') as String,
        channel: (j['c'] ?? 0) as int,
        manuf: (j['mf'] ?? -1) as int,
        source: 'Detektor',
      ));
    } catch (_) {}
  }

  // Bir xil qurilma ko'p marta kelganda ekranni ortiqcha yangilamaslik
  DateTime _lastNotify = DateTime(2000);
  void _add(FoundDevice d) {
    final key = '${d.kind}:${d.mac}';
    final isNew = !devices.containsKey(key);
    devices[key] = d;
    final now = DateTime.now();
    if (isNew || now.difference(_lastNotify).inMilliseconds > 500) {
      _lastNotify = now;
      notifyListeners();
    }
  }

  void _onStat(List<int> v) {
    try {
      status = jsonDecode(utf8.decode(v)) as Map<String, dynamic>;
      notifyListeners();
    } catch (_) {}
  }

  // ---------- Buyruqlar ----------
  Future<void> _send(String cmd) async {
    if (conn != Conn.connected) return;
    try {
      await _ble.writeCharacteristicWithResponse(_ch(Uuids.ctrl), value: utf8.encode(cmd));
    } catch (e) {
      error = 'Buyruq yuborilmadi: $e';
      notifyListeners();
    }
  }

  // ---------- Umumiy skan: telefon + detektor + tarmoq ----------
  bool phoneScanning = false;
  final List<String> scanNotes = [];
  bool get anyScanning => scanning || phoneScanning;

  Future<void> scanAll() async {
    if (anyScanning) return;
    devices.clear();
    scanNotes.clear();
    phoneScanning = true;
    notifyListeners();
    if (conn == Conn.connected) await _send('SCAN');
    await Future.wait([_phoneBle(), _phoneWifi(), _lan()]);
    phoneScanning = false;
    notifyListeners();
  }

  Future<void> _phoneBle() async {
    if (searching) await stopSearch();
    StreamSubscription<DiscoveredDevice>? sub;
    try {
      sub = _ble.scanForDevices(withServices: [], scanMode: ScanMode.lowLatency).listen((d) {
        if (d.name == 'FVV-D1') return; // detektorning o'zi
        final md = d.manufacturerData;
        _add(FoundDevice(
          kind: 'b',
          mac: d.id.toUpperCase(),
          rssi: d.rssi,
          name: d.name,
          manuf: md.length >= 2 ? md[0] | (md[1] << 8) : -1,
          source: 'Telefon',
        ));
      }, onError: (e) => scanNotes.add('Bluetooth: $e'));
      await Future.delayed(const Duration(seconds: 10));
    } finally {
      await sub?.cancel();
    }
  }

  Future<void> _phoneWifi() async {
    if (!Platform.isAndroid) {
      scanNotes.add("iPhone Wi-Fi tarmoqlar ro'yxatini bermaydi — buni detektor qiladi");
      return;
    }
    try {
      if (await WiFiScan.instance.canStartScan(askPermissions: true) == CanStartScan.yes) {
        await WiFiScan.instance.startScan();
      }
      await Future.delayed(const Duration(seconds: 4));
      if (await WiFiScan.instance.canGetScannedResults(askPermissions: true) !=
          CanGetScannedResults.yes) {
        scanNotes.add("Wi-Fi ro'yxati uchun joylashuv ruxsati va GPS yoqilgan bo'lishi kerak");
        return;
      }
      for (final ap in await WiFiScan.instance.getScannedResults()) {
        final f = ap.frequency;
        _add(FoundDevice(
          kind: 'w',
          mac: ap.bssid.toUpperCase(),
          rssi: ap.level,
          name: ap.ssid,
          channel: f >= 5000 ? (f - 5000) ~/ 5 : (f - 2407) ~/ 5,
          source: 'Telefon',
        ));
      }
    } catch (e) {
      scanNotes.add('Wi-Fi: $e');
    }
  }

  Future<void> _lan() async {
    try {
      // 1) O'zini e'lon qiladigan qurilmalar (ONVIF/SSDP)
      final map = <String, LanDevice>{};
      for (final r in await discoverLan()) {
        map[r.ip] = r;
      }
      // 2) Faol skaner: barcha qurilmalar + kamera portlari (yashirin kameralar ham)
      try {
        await sweepSubnet(map);
      } catch (_) {}

      if (map.isEmpty) {
        scanNotes.add("Tarmoq: qurilma topilmadi yoki Wi-Fi'ga ulanmagansiz");
      }
      for (final r in map.values) {
        _add(FoundDevice(
          kind: 'n',
          mac: r.ip,
          rssi: 0,
          name: r.name,
          onvif: r.onvif,
          info: r.info,
          source: 'Tarmoq',
        ));
      }
    } catch (e) {
      scanNotes.add("Tarmoq: Wi-Fi'ga ulanmagansiz yoki tarmoq javob bermadi");
    }
  }

  Future<void> calibrate() => _send('CAL');
  Future<void> toggleMute() => _send(muted ? 'MUTE0' : 'MUTE1');
}
