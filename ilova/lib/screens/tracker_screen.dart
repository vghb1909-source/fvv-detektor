// "Meni kuzatayotgan treker" — Bluetooth qurilmalarni vaqt davomida kuzatadi.
// Agar notanish qurilma (AirTag, SmartTag yoki boshqa treker) uzoq vaqt siz bilan
// birga ko'rinsa, ogohlantiradi. Ekran ochiq turganda ishlaydi.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';

import '../permissions.dart';

class _Seen {
  final String id;
  String name;
  int manuf;
  final DateTime first;
  DateTime last;
  int count;
  int lastRssi;
  _Seen(this.id, this.name, this.manuf, this.first)
      : last = first,
        count = 1,
        lastRssi = 0;

  Duration get span => last.difference(first);
  // Treker turi (offline-finding qurilmalari)
  String? get trackerType {
    if (manuf == 76) return 'Apple (AirTag bo\'lishi mumkin)';
    if (manuf == 117) return 'Samsung (SmartTag bo\'lishi mumkin)';
    if (manuf == 224) return 'Google (Find My Device)';
    return null;
  }
}

class TrackerScreen extends StatefulWidget {
  const TrackerScreen({super.key});
  @override
  State<TrackerScreen> createState() => _TrackerScreenState();
}

class _TrackerScreenState extends State<TrackerScreen> {
  final _ble = FlutterReactiveBle();
  StreamSubscription<DiscoveredDevice>? _sub;
  final Map<String, _Seen> _seen = {};
  bool _monitoring = false;
  DateTime? _startedAt;
  String? _error;
  Timer? _tick;

  // "Kuzatmoqda" deb hisoblash uchun: shuncha vaqt davomida qayta-qayta ko'rinsa
  static const _minSpan = Duration(minutes: 3);
  static const _minCount = 5;

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  Future<void> _start() async {
    if (!await ensureBlePermissions()) {
      setState(() => _error = 'Bluetooth ruxsati berilmadi');
      return;
    }
    setState(() {
      _error = null;
      _monitoring = true;
      _startedAt = DateTime.now();
      _seen.clear();
    });
    _sub = _ble.scanForDevices(withServices: [], scanMode: ScanMode.balanced).listen((d) {
      if (d.name == 'FVV-D1') return;
      final md = d.manufacturerData;
      final mf = md.length >= 2 ? md[0] | (md[1] << 8) : -1;
      final s = _seen.putIfAbsent(
          d.id, () => _Seen(d.id, d.name, mf, DateTime.now()));
      s.last = DateTime.now();
      s.count++;
      s.lastRssi = d.rssi;
      if (d.name.isNotEmpty) s.name = d.name;
      if (mf >= 0) s.manuf = mf;
    }, onError: (e) {
      setState(() {
        _error = 'Xato: $e';
        _monitoring = false;
      });
    });
    // har 5 soniyada ekranni yangilash va ogohlantirish
    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _stop() async {
    await _sub?.cancel();
    _sub = null;
    _tick?.cancel();
    _tick = null;
    if (mounted) setState(() => _monitoring = false);
  }

  bool _following(_Seen s) =>
      s.span >= _minSpan && s.count >= _minCount;

  @override
  Widget build(BuildContext context) {
    // Eng uzoq hamroh bo'lganlar yuqorida
    final list = _seen.values.toList()
      ..sort((a, b) => b.span.compareTo(a.span));
    final followers = list.where(_following).toList();
    if (followers.isNotEmpty) HapticFeedback.mediumImpact();

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Meni kuzatayotgan treker',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 6),
                const Text(
                    "Yoningizda yurib, bu ekranni ochiq qoldiring. Agar notanish qurilma "
                    "siz bilan uzoq vaqt birga ko'rinsa, pastda qizil bilan belgilanadi. "
                    "Avtomobil yoki sumkaga yashirilgan trekerga qarshi ishlaydi."),
                const SizedBox(height: 10),
                if (_error != null)
                  Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                FilledButton.icon(
                  icon: Icon(_monitoring ? Icons.stop : Icons.radar),
                  label: Text(_monitoring ? "Kuzatuvni to'xtatish" : 'Kuzatuvni boshlash'),
                  onPressed: () => _monitoring ? _stop() : _start(),
                ),
                if (_monitoring && _startedAt != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                        'Kuzatilmoqda: ${DateTime.now().difference(_startedAt!).inMinutes} daqiqa '
                        '• ${_seen.length} ta qurilma'),
                  ),
              ],
            ),
          ),
        ),

        if (followers.isNotEmpty)
          Card(
            color: Colors.red.withOpacity(0.18),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Diqqat: ${followers.length} ta qurilma sizga ergashyapti',
                      style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                  for (final s in followers)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                          '• ${s.name.isEmpty ? "(nomsiz)" : s.name}'
                          '${s.trackerType != null ? " — ${s.trackerType}" : ""}\n'
                          '  ${s.span.inMinutes} daqiqadan beri, ${s.count} marta ko\'rindi'),
                    ),
                ],
              ),
            ),
          ),

        const SizedBox(height: 8),
        const Text('Barcha kuzatilgan qurilmalar', style: TextStyle(fontWeight: FontWeight.bold)),
        if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('Hali qurilma yo\'q. "Kuzatuvni boshlash" ni bosing.'),
          ),
        for (final s in list)
          Card(
            child: ListTile(
              leading: Icon(Icons.bluetooth,
                  color: _following(s) ? Colors.red : (s.trackerType != null ? Colors.orange : null)),
              title: Text(s.name.isEmpty ? '(nomsiz qurilma)' : s.name),
              subtitle: Text([
                if (s.trackerType != null) s.trackerType!,
                '${s.span.inMinutes} daq • ${s.count} marta • ${s.lastRssi} dBm',
              ].join('\n')),
              isThreeLine: s.trackerType != null,
            ),
          ),
      ],
    );
  }
}
