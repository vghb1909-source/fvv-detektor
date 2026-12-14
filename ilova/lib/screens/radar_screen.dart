import 'dart:math';

import 'package:flutter/material.dart';

import '../ble/detector_service.dart';
import '../phone/magnet_card.dart';
import '../phone/ultrasound_card.dart';

Color levelColor(double db) {
  if (db < 3) return Colors.green;
  if (db < 10) return Colors.orange;
  return Colors.red;
}

class RadarScreen extends StatelessWidget {
  final DetectorService svc;
  final VoidCallback onConnect;
  const RadarScreen({super.key, required this.svc, required this.onConnect});

  @override
  Widget build(BuildContext context) {
    // Detektorsiz: faqat telefonning magnit datchigi
    if (svc.conn != Conn.connected) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Radiosignal (RF)', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text("GSM \"jiyron\", radio mikrofon va uzatgichlarni topish uchun "
                      "Qalqon detektor qurilmasi kerak — telefonda bunday qabul qilgich yo'q."),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    icon: const Icon(Icons.bluetooth),
                    label: const Text('Detektorga ulanish'),
                    onPressed: onConnect,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          const MagnetCard(),
          const SizedBox(height: 8),
          const UltrasoundCard(),
        ],
      );
    }

    final rf = svc.rf;
    final med = rf?.medDb ?? 0;
    final peak = rf?.peakDb ?? 0;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!svc.calibrated)
          Card(
            color: Colors.orange.withOpacity(0.2),
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Kalibrovka qilinmagan. Telefon va routerdan 3–4 m uzoqroq '
                "joyda pastdagi \"Kalibrovka\" tugmasini bosing.",
              ),
            ),
          ),
        const SizedBox(height: 8),
        Center(
          child: Text(
            '${med.toStringAsFixed(1)} dB',
            style: TextStyle(
              fontSize: 64,
              fontWeight: FontWeight.bold,
              color: levelColor(med),
            ),
          ),
        ),
        const Center(child: Text('Doimiy signal (fon ustidan)')),
        const SizedBox(height: 12),
        LinearProgressIndicator(
          value: (med / 30).clamp(0.0, 1.0),
          minHeight: 10,
          color: levelColor(med),
        ),
        const SizedBox(height: 12),
        Text(
          "Cho'qqi (portlab uzatuvchi, masalan GSM): ${peak.toStringAsFixed(1)} dB",
          style: TextStyle(color: levelColor(peak)),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 180,
          child: CustomPaint(painter: _ChartPainter(svc.history)),
        ),
        const SizedBox(height: 8),
        const Row(
          children: [
            Icon(Icons.circle, size: 10, color: Colors.cyan),
            SizedBox(width: 4),
            Text('Doimiy'),
            SizedBox(width: 16),
            Icon(Icons.circle, size: 10, color: Colors.pinkAccent),
            SizedBox(width: 4),
            Text("Cho'qqi"),
          ],
        ),
        const SizedBox(height: 16),
        const Text(
          "Qanday tekshiriladi: detektorni sekin olib yurib, rozetka, lampa, "
          "soat, zaryadlovchi, tutun datchigi va mebel yonidan o'tkazing. "
          "Signal oshgan joyda to'xtab, eng kuchli nuqtani toping.",
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: svc.calibrating
              ? const SizedBox(
                  width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.tune),
          label: Text(svc.calibrating ? 'Kalibrovka…' : 'Kalibrovka'),
          onPressed: svc.calibrating ? null : svc.calibrate,
        ),
        const SizedBox(height: 16),
        const MagnetCard(),
        const SizedBox(height: 8),
        const UltrasoundCard(),
      ],
    );
  }
}

class _ChartPainter extends CustomPainter {
  final List<RfSample> data;
  _ChartPainter(this.data);

  @override
  void paint(Canvas canvas, Size size) {
    var maxY = 30.0;
    for (final s in data) {
      maxY = max(maxY, max(s.medDb, s.peakDb));
    }

    final grid = Paint()
      ..color = Colors.white24
      ..strokeWidth = 1;
    for (var y = 0.0; y <= maxY; y += 10) {
      final py = size.height - y / maxY * size.height;
      canvas.drawLine(Offset(0, py), Offset(size.width, py), grid);
    }
    if (data.length < 2) return;

    void line(double Function(RfSample) f, Color c) {
      final p = Path();
      for (var i = 0; i < data.length; i++) {
        final x = i / 149 * size.width;
        final y = size.height - (f(data[i]).clamp(0.0, maxY) / maxY) * size.height;
        i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
      }
      canvas.drawPath(
          p,
          Paint()
            ..color = c
            ..strokeWidth = 2
            ..style = PaintingStyle.stroke);
    }

    line((s) => s.peakDb, Colors.pinkAccent);
    line((s) => s.medDb, Colors.cyan);
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => true;
}
