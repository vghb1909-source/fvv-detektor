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

  void _u() => setState(() {});

  @override
  void dispose() {
    _us.removeListener(_u);
    _us.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = _us.reading;
    final level = r?.highLevel ?? 0;
    // Yuqori chastota energiyasi umumiy tovushning sezilarli qismi bo'lsa — shubhali
    final suspicious = level > 0.08;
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
            const Text('Ultratovush aniqlagich (telefon)',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            if (_us.error != null)
              Text(_us.error!, style: const TextStyle(color: Colors.redAccent)),
            if (_us.running) ...[
              Text(
                suspicious
                    ? 'Shubhali: yuqori chastotali signal bor'
                    : 'Yuqori chastotali signal sezilmadi',
                style: TextStyle(color: color, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: (level / 0.3).clamp(0.0, 1.0),
                minHeight: 10,
                color: color,
              ),
              const SizedBox(height: 6),
              Text(r != null && r.peakFreqHz > 0
                  ? "Eng kuchli chastota: ${(r.peakFreqHz / 1000).toStringAsFixed(1)} kHz"
                  : '18–22 kHz tinglanmoqda…'),
              const SizedBox(height: 8),
              if (r != null && r.spectrum.isNotEmpty)
                SizedBox(height: 50, child: CustomPaint(painter: _SpecPainter(r.spectrum))),
            ],
            const SizedBox(height: 8),
            const Text("Quloqqa eshitilmaydigan 18–22 kHz tovushni o'lchaydi. "
                "Jim xonada yoqing. Diqqat: ba'zi televizor, LED lampa va zaryadlovchilar ham "
                "shu diapazonda shovqin chiqaradi — bu yagona dalil emas."),
            const SizedBox(height: 8),
            FilledButton.icon(
              icon: Icon(_us.running ? Icons.stop : Icons.mic),
              label: Text(_us.running ? "To'xtatish" : 'Tinglashni boshlash'),
              onPressed: () => _us.running ? _us.stop() : _us.start(),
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
      canvas.drawRect(Rect.fromLTWH(i * bw, size.height - h, bw * 0.8, h), p);
    }
  }

  @override
  bool shouldRepaint(covariant _SpecPainter old) => true;
}
