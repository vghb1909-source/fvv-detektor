// "Meni kuzatayotgan treker" ekrani — TrackerService singletonдан foydalanadi.
// Fon rejimi yoqilsa, ilova minimallashtirilсa ham kuzatuv davom etadi.
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../permissions.dart';
import '../phone/tracker_service.dart';

class TrackerScreen extends StatefulWidget {
  const TrackerScreen({super.key});
  @override
  State<TrackerScreen> createState() => _TrackerScreenState();
}

class _TrackerScreenState extends State<TrackerScreen> {
  TrackerService get svc => TrackerService.instance;
  bool _bg = false;

  @override
  void initState() {
    super.initState();
    _bg = svc.background;
    svc.addListener(_u);
  }

  void _u() => mounted ? setState(() {}) : null;

  @override
  void dispose() {
    svc.removeListener(_u);
    super.dispose();
  }

  Future<void> _start() async {
    if (!await ensureBlePermissions()) {
      setState(() {});
      return;
    }
    if (_bg) {
      // Bildirishnoma ruxsati (Android 13+) va batareya cheklovidan ozod qilish
      await FlutterForegroundTask.requestNotificationPermission();
      if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
        await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      }
    }
    await svc.start(bg: _bg);
  }

  @override
  Widget build(BuildContext context) {
    final list = svc.seen.values.toList()..sort((a, b) => b.span.compareTo(a.span));
    final followers = svc.followers;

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
                    "Notanish qurilma siz bilan uzoq vaqt birga ko'rinsa, qizil bilan "
                    "belgilanadi. Avtomobil yoki sumkaga yashirilgan trekerga qarshi ishlaydi."),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Fon rejimi'),
                  subtitle: const Text('Ilova yopiq/minimal bo\'lsa ham kuzatadi'),
                  value: _bg,
                  onChanged: svc.monitoring
                      ? null
                      : (v) => setState(() => _bg = v),
                ),
                if (svc.error != null)
                  Text(svc.error!, style: const TextStyle(color: Colors.redAccent)),
                FilledButton.icon(
                  icon: Icon(svc.monitoring ? Icons.stop : Icons.radar),
                  label: Text(svc.monitoring ? "Kuzatuvni to'xtatish" : 'Kuzatuvni boshlash'),
                  onPressed: () => svc.monitoring ? svc.stop() : _start(),
                ),
                if (svc.monitoring && svc.startedAt != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                        'Kuzatilmoqda: ${DateTime.now().difference(svc.startedAt!).inMinutes} daqiqa '
                        '• ${svc.seen.length} ta qurilma'
                        '${svc.background ? " • fon rejimi yoniq" : ""}'),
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
                      child: Text('• ${s.name.isEmpty ? "(nomsiz)" : s.name}'
                          '${s.trackerType != null ? " — ${s.trackerType}" : ""}\n'
                          '  ${s.span.inMinutes} daqiqadan beri, ${s.count} marta'),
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
                  color: svc.following(s)
                      ? Colors.red
                      : (s.trackerType != null ? Colors.orange : null)),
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
