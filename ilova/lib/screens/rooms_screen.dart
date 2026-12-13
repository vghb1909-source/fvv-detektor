import 'package:flutter/material.dart';

import '../ble/detector_service.dart';
import '../data/room_store.dart';
import '../report/pdf_report.dart';

class RoomsScreen extends StatefulWidget {
  final DetectorService svc;
  const RoomsScreen({super.key, required this.svc});
  @override
  State<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends State<RoomsScreen> {
  final _store = RoomStore();
  List<RoomProfile> _rooms = [];
  RoomProfile? _active;

  @override
  void initState() {
    super.initState();
    _store.load().then((r) => setState(() => _rooms = r));
  }

  DetectorService get svc => widget.svc;

  Future<List<String>?> _ask(String title, List<String> labels, [List<String>? init]) {
    final ctrls = [
      for (var i = 0; i < labels.length; i++)
        TextEditingController(text: init != null ? init[i] : ''),
    ];
    return showDialog<List<String>>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < labels.length; i++)
              TextField(controller: ctrls[i], decoration: InputDecoration(labelText: labels[i])),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Bekor')),
          FilledButton(
            onPressed: () => Navigator.pop(c, ctrls.map((e) => e.text.trim()).toList()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveRoom() async {
    final r = await _ask('Namunani saqlash', ['Xona nomi (masalan: Majlis zali)']);
    if (r == null || r[0].isEmpty) return;
    final p = RoomProfile(r[0], DateTime.now(), snapshotDevices(svc.devices), svc.recentRfMed);
    setState(() => _rooms = [..._rooms.where((e) => e.name != p.name), p]);
    await _store.saveAll(_rooms);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('"${p.name}" saqlandi: ${p.devices.length} ta qurilma')));
    }
  }

  Future<void> _delete(RoomProfile p) async {
    setState(() {
      _rooms = _rooms.where((e) => e != p).toList();
      if (_active == p) _active = null;
    });
    await _store.saveAll(_rooms);
  }

  Future<void> _report(RoomDiff? diff) async {
    final r = await _ask('PDF hisobot', ['Tekshiruv joyi', 'Tekshiruvchi (F.I.Sh.)'],
        [_active?.name ?? '', await _store.lastInspector()]);
    if (r == null) return;
    await _store.setInspector(r[1]);
    await shareReport(svc: svc, place: r[0], inspector: r[1], room: _active, diff: diff);
  }

  @override
  Widget build(BuildContext context) {
    final diff = _active == null ? null : compareRoom(_active!, svc.devices, svc.recentRfMed);
    final hasScan = svc.devices.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        // ---- Joriy tekshiruv ----
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Joriy tekshiruv', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text('Boshlangan: ${fmtDate(svc.sessionStart)}\n'
                    'Signal maksimumi: ${svc.sessionMaxMed.toStringAsFixed(1)} dB '
                    "(cho'qqi ${svc.sessionMaxPeak.toStringAsFixed(1)} dB)\n"
                    'Qurilmalar: ${svc.devices.length}\n'
                    'Linza: ${svc.lensConfirmed == null ? "o'tkazilmagan" : "${svc.lensConfirmed} ta nuqta"}'),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Yangi tekshiruv'),
                  onPressed: () => setState(svc.newSession),
                ),
              ],
            ),
          ),
        ),

        // ---- Solishtirish natijasi ----
        if (diff != null)
          Card(
            color: (diff.suspicious ? Colors.red : Colors.green).withOpacity(0.15),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('"${_active!.name}" bilan solishtirish',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(diff.suspicious ? "Diqqat: o'zgarish bor" : "O'zgarish yo'q",
                      style: TextStyle(color: diff.suspicious ? Colors.red : Colors.green)),
                  Text('Yangi qurilmalar: ${diff.added.length}\n'
                      "Yo'qolganlar: ${diff.missing.length}\n"
                      'Signal farqi: ${diff.rfDelta.toStringAsFixed(1)} dB'),
                  for (final d in diff.added)
                    Text('• YANGI: ${d.name.isEmpty ? "(nomsiz)" : d.name} — ${d.mac}, ${d.rssi} dBm',
                        style: const TextStyle(color: Colors.redAccent)),
                  if (!hasScan)
                    const Text("Avval Qurilmalar bo'limida skanerlang.",
                        style: TextStyle(color: Colors.orange)),
                ],
              ),
            ),
          ),

        const SizedBox(height: 8),
        FilledButton.icon(
          icon: const Icon(Icons.picture_as_pdf),
          label: const Text('PDF hisobot'),
          onPressed: () => _report(diff),
        ),

        // ---- Namunalar ----
        const SizedBox(height: 16),
        const Text('"Toza xona" namunalari', style: TextStyle(fontWeight: FontWeight.bold)),
        const Text("Xona toza ekani aniq bo'lganda skanerlang va namuna sifatida saqlang. "
            "Keyingi tekshiruvlarda yangi paydo bo'lgan qurilmalar darhol ko'rinadi."),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.save),
          label: const Text('Joriy holatni namuna sifatida saqlash'),
          onPressed: hasScan ? _saveRoom : null,
        ),
        for (final p in _rooms)
          Card(
            child: ListTile(
              selected: _active == p,
              leading: Icon(_active == p ? Icons.radio_button_checked : Icons.meeting_room),
              title: Text(p.name),
              subtitle: Text('${fmtDate(p.savedAt)} • ${p.devices.length} ta qurilma'),
              onTap: () => setState(() => _active = _active == p ? null : p),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _delete(p),
              ),
            ),
          ),
      ],
    );
  }
}
