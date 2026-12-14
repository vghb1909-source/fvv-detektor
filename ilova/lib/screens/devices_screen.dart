import 'package:flutter/material.dart';

import '../ble/detector_service.dart';
import '../data/risk.dart';
import '../permissions.dart';
import 'tracker_screen.dart';

Color riskColor(RiskLevel l) => switch (l) {
      RiskLevel.high => Colors.red,
      RiskLevel.medium => Colors.orange,
      RiskLevel.low => Colors.grey,
    };

class DevicesScreen extends StatelessWidget {
  final DetectorService svc;
  const DevicesScreen({super.key, required this.svc});

  @override
  Widget build(BuildContext context) {
    final list = svc.devices.values.toList()
      ..sort((a, b) {
        final r = b.risk.level.index.compareTo(a.risk.level.index);
        return r != 0 ? r : b.rssi.compareTo(a.rssi);
      });
    final high = list.where((d) => d.risk.level == RiskLevel.high).length;
    final medium = list.where((d) => d.risk.level == RiskLevel.medium).length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                icon: const Icon(Icons.wifi_find),
                label: Text(svc.anyScanning ? 'Skanerlanmoqda…' : 'Skanerlash'),
                onPressed: svc.anyScanning
                    ? null
                    : () async {
                        await ensureBlePermissions();
                        await svc.scanAll();
                      },
              ),
              const SizedBox(height: 4),
              Text(
                svc.conn == Conn.connected
                    ? 'Manbalar: detektor + telefon + ulangan Wi-Fi tarmog\'i'
                    : 'Manbalar: telefon + ulangan Wi-Fi tarmog\'i (detektorsiz)',
                style: const TextStyle(fontSize: 12),
              ),
              if (svc.anyScanning) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
                const SizedBox(height: 4),
                const Text('Bluetooth, Wi-Fi va tarmoqdagi barcha qurilmalar tekshirilmoqda (~20–30 soniya)'),
              ],
              for (final n in svc.scanNotes)
                Text(n, style: const TextStyle(fontSize: 12, color: Colors.orange)),
              const SizedBox(height: 8),
              Text('Yuqori xavf: $high   •   O\'rta: $medium   •   Jami: ${list.length}'),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.my_location),
                label: const Text('Meni kuzatayotgan treker'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Treker kuzatuvi')),
                    body: const TrackerScreen(),
                  ),
                )),
              ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('"Skanerlash" tugmasini bosing'))
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final d = list[i];
                    final c = riskColor(d.risk.level);
                    return Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: ListTile(
                        leading: Icon(
                          switch (d.kind) { 'w' => Icons.wifi, 'n' => Icons.lan, _ => Icons.bluetooth },
                          color: c,
                        ),
                        title: Text(d.name.isEmpty ? '(nomsiz)' : d.name),
                        subtitle: Text([
                          '${d.kind == 'n' ? 'IP ' : ''}${d.mac}  •  ${d.source}',
                          if (d.kind == 'w') 'Kanal ${d.channel}',
                          if (d.info.isNotEmpty) d.info,
                          ...d.risk.reasons,
                        ].join('\n')),
                        isThreeLine: d.risk.reasons.isNotEmpty || d.info.isNotEmpty,
                        trailing: Text(d.kind == 'n' ? 'LAN' : '${d.rssi} dBm',
                            style: TextStyle(color: c)),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
