import 'dart:math';

import 'package:flutter/material.dart';

import 'ultrasound.dart';

class UltrasoundCard extends StatefulWidget {
  const UltrasoundCard({super.key});
  @override
  State<UltrasoundCard> createState() => _UltrasoundCardState();
}

class _UltrasoundCardState extends State<UltrasoundCard> {
  final _us = Ultrasound();

  @override
  void initState() {
    super.initState();
    _us.addListener(_u);
  }

  void _u() => mounted ? setState(() {}) : null;

  @override
  void dispose() {
    _us.removeListener(_u);
    _us.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = _us.reading;
    // Shubhali: fon ustidan sezilarli (>=6 dB) VA tiniq ton (prominence yuqori)
    final db = r?.bandDb ?? 0;
    final prom = r?.prominence ?? 0;
    final suspicious = _us.running && _us.calibrated && db >= 6 && prom >= 8;
    final color = !_us.running
        ? Colors.grey
        : suspicious
            ? Colors.red
            : Colors.green;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Ultratovush aniqlagich (telefon, 15–23 kHz)',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            if (_us.error != null)
              Text(_us.error!, style: const TextStyle(color: Colors.redAccent)),
            if (_us.running) ...[
              if (!_us.calibrated)
                const Text("Avval jim xonada 'Kalibrovka' ni bosing.",
                    style: TextStyle(color: Colors.orange)),
              if (_us.calibrated)
                Text(
                  suspicious
                      ? 'Shubhali: tiniq yuqori chastotali ton bor'
                      : 'Shubhali signal sezilmadi',
                  style: TextStyle(color: color, fontWeight: FontWeight.bold),
                ),
              const SizedBox(height: 6),
              if (r != null) ...[
                Text('Fon ustidan: ${db.toStringAsFixed(1)} dB'),
                LinearProgressIndicator(
                  value: (db / 20).clamp(0.0, 1.0),
                  minHeight: 10,
                  color: color,
                ),
                const SizedBox(height: 4),
                Text('Eng kuchli chastota: ${(r.peakFreqHz / 1000).toStringAsFixed(2)} kHz'
                    '   •   Toniqlik: ${r.prominence.toStringAsFixed(0)}×'),
                const SizedBox(height: 8),
                SizedBox(height: 56, child: CustomPaint(painter: _SpecPainter(r.spectrum))),
                const Text('10 — 24 kHz spektri', style: TextStyle(fontSize: 11)),
              ],
            ],
            const SizedBox(height: 8),
            const Text("Telefon mikrofoni ~23 kHz gacha yetadi. Undan yuqori chin ultratovush "
                "uchun detektor qurilmasining maxsus datchigi kerak. Televizor, LED lampa va "
                "zaryadlovchilar ham shu diapazonda shovqin chiqaradi — bu yagona dalil emas."),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    icon: Icon(_us.running ? Icons.stop : Icons.mic),
                    label: Text(_us.running ? "To'xtatish" : 'Boshlash'),
                    onPressed: () => _us.running ? _us.stop() : _us.start(),
                  ),
                ),
                if (_us.running) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.tune),
                    label: const Text('Kalibrovka'),
                    onPressed: _us.calibrate,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SpecPainter extends CustomPainter {
  final List<double> spec;
  _SpecPainter(this.spec);
  @override
  void paint(Canvas canvas, Size size) {
    if (spec.isEmpty) return;
    var mx = 1e-9;
    for (final v in spec) {
      if (v > mx) mx = v;
    }
    final bw = size.width / spec.length;
    final p = Paint()..color = Colors.cyan;
    for (var i = 0; i < spec.length; i++) {
      final h = (spec[i] / mx) * size.height;
      canvas.drawRect(Rect.fromLTWH(i * bw, size.height - h, max(bw * 0.8, 1), h), p);
    }
  }

  @override
  bool shouldRepaint(covariant _SpecPainter old) => true;
}
