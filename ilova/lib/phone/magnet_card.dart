// Telefonning magnit datchigi: kamera, mikrofon va dinamik ichidagi magnitni
// 1–3 sm masofadan sezadi. Kuchsiz, lekin qo'shimcha belgi.
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';

class MagnetCard extends StatefulWidget {
  const MagnetCard({super.key});
  @override
  State<MagnetCard> createState() => _MagnetCardState();
}

class _MagnetCardState extends State<MagnetCard> {
  StreamSubscription<MagnetometerEvent>? _sub;
  double _value = 0, _base = -1;
  bool _unavailable = false;
  DateTime _lastBuzz = DateTime(2000);

  @override
  void initState() {
    super.initState();
    _sub = magnetometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) {
      final m = sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
      if (_base < 0) _base = m;
      final now = DateTime.now();
      if ((m - _base).abs() > 30 && now.difference(_lastBuzz).inMilliseconds > 600) {
        HapticFeedback.heavyImpact();
        _lastBuzz = now;
      }
      if (mounted) setState(() => _value = m);
    }, onError: (_) {
      if (mounted) setState(() => _unavailable = true);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final delta = _base < 0 ? 0.0 : (_value - _base).abs();
    final color = delta < 15 ? Colors.green : (delta < 40 ? Colors.orange : Colors.red);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: _unavailable
            ? const Text("Bu telefonda magnit datchigi yo'q.")
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Magnit datchik (telefon)',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('${delta.toStringAsFixed(0)} µT',
                      style: TextStyle(fontSize: 36, fontWeight: FontWeight.bold, color: color)),
                  LinearProgressIndicator(
                      value: (delta / 100).clamp(0.0, 1.0), minHeight: 8, color: color),
                  const SizedBox(height: 8),
                  const Text("Telefonning yuqori qismini shubhali buyumga 1–3 sm yaqinlashtiring. "
                      "Kamera, mikrofon va dinamik ichidagi magnit ko'rsatkichni oshiradi. "
                      "Metall buyumlar va elektr simlari ham ta'sir qiladi."),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.exposure_zero),
                    label: const Text('Nolga tushirish'),
                    onPressed: () => setState(() => _base = _value),
                  ),
                ],
              ),
      ),
    );
  }
}
