// Linza qidirish ekrani — detektor qurilmasisiz, faqat telefon bilan ishlaydi.
import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../vision/glint_detector.dart';

class LensScreen extends StatefulWidget {
  /// Tasdiqlangan nuqtalar sonini hisobotga yozish uchun (ixtiyoriy)
  final void Function(int confirmed)? onResult;
  const LensScreen({super.key, this.onResult});
  @override
  State<LensScreen> createState() => _LensScreenState();
}

class _LensScreenState extends State<LensScreen> with WidgetsBindingObserver {
  CameraController? _ctrl;
  List<CameraDescription> _cams = [];
  bool _front = false; // true = IR rejim (old kamera)
  bool _running = false;
  bool _redFilter = false;
  CameraImage? _latest;
  List<Glint> _glints = [];
  bool _tooBright = false;
  int _confirmedBefore = 0;
  String? _error;
  final _tracker = GlintTracker();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _running = false;
    _stopCamera();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.inactive || s == AppLifecycleState.paused) {
      _running = false;
      _stopCamera();
    } else if (s == AppLifecycleState.resumed && _ctrl == null) {
      _init();
    }
  }

  Future<void> _stopCamera() async {
    final c = _ctrl;
    _ctrl = null;
    if (c == null) return;
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
      await c.setFlashMode(FlashMode.off);
    } catch (_) {}
    await c.dispose();
  }

  Future<void> _init() async {
    try {
      _cams = await availableCameras();
      final dir = _front ? CameraLensDirection.front : CameraLensDirection.back;
      final cam = _cams.firstWhere((c) => c.lensDirection == dir, orElse: () => _cams.first);
      final c = CameraController(
        cam,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420, // iOS da plagin o'zi BGRA beradi
      );
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      _ctrl = c;
      _tracker.reset();
      _glints = [];
      if (!_front) {
        await c.startImageStream((img) => _latest = img);
        _running = true;
        unawaited(_loop());
      }
      setState(() => _error = null);
    } catch (e) {
      setState(() => _error = 'Kamera ochilmadi: $e');
    }
  }

  // Chiroqni yoqib-o'chirib, ikki kadrni solishtirish sikli
  Future<void> _loop() async {
    while (_running && mounted && _ctrl != null) {
      final c = _ctrl!;
      try {
        await c.setFlashMode(FlashMode.torch);
        await Future.delayed(const Duration(milliseconds: 350));
        final imgOn = _latest;
        await c.setFlashMode(FlashMode.off);
        await Future.delayed(const Duration(milliseconds: 350));
        final imgOff = _latest;
        if (imgOn == null || imgOff == null || !_running) continue;

        final on = lumaFromImage(imgOn);
        final off = lumaFromImage(imgOff);
        if (on == null || off == null) continue;

        // Xona juda yorug' bo'lsa usul ishonchsiz — ogohlantiramiz,
        // va yolg'on signallarni ko'rsatmaymiz.
        final bright = avgBrightness(off);
        final tooBright = bright > 90;

        final gs = tooBright ? <Glint>[] : _tracker.update(findGlints(on, off));
        final confirmed = gs.where((g) => g.confirmed).length;
        if (confirmed > _confirmedBefore) HapticFeedback.mediumImpact();
        _confirmedBefore = confirmed;
        widget.onResult?.call(confirmed);
        if (mounted) setState(() {
          _glints = gs;
          _tooBright = tooBright;
        });
      } catch (_) {
        await Future.delayed(const Duration(milliseconds: 300));
      }
    }
  }

  Future<void> _toggleFront() async {
    _running = false;
    await _stopCamera();
    setState(() => _front = !_front);
    await _init();
  }

  Future<void> _togglePause() async {
    if (_front || _ctrl == null) return;
    if (_running) {
      _running = false;
      try { await _ctrl!.setFlashMode(FlashMode.off); } catch (_) {}
      setState(() {});
    } else {
      _running = true;
      _tracker.reset();
      setState(() {});
      unawaited(_loop());
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _ctrl;
    if (_error != null) return Center(child: Text(_error!));
    if (c == null || !c.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }
    final confirmed = _glints.where((g) => g.confirmed).length;
    final sensor = c.description.sensorOrientation;

    Widget preview = CameraPreview(c);
    if (_redFilter) {
      preview = ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          1, 0, 0, 0, 0, //
          0, 0, 0, 0, 0, //
          0, 0, 0, 0, 0, //
          0, 0, 0, 1, 0,
        ]),
        child: preview,
      );
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        AspectRatio(
          aspectRatio: 1 / c.value.aspectRatio, // tik holat
          child: Stack(
            fit: StackFit.expand,
            children: [
              preview,
              if (!_front)
                CustomPaint(painter: _GlintPainter(_glints, sensor)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (!_front && _tooBright)
          Container(
            padding: const EdgeInsets.all(10),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: Colors.orange.withOpacity(0.2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              "Xona juda yorug'. Bu usul faqat qorong'ida ishlaydi — "
              "pardani torting va chiroqni o'chiring, so'ng qayta qarang.",
              style: TextStyle(color: Colors.orange),
            ),
          ),
        if (!_front)
          Text(
            !_running
                ? 'Pauza'
                : _tooBright
                    ? 'Qorong\'i kutilmoqda…'
                    : 'Shubhali nuqtalar: ${_glints.length}   •   Tasdiqlangan: $confirmed',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: confirmed > 0 ? Colors.red : null,
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!_front)
              FilledButton.icon(
                icon: Icon(_running ? Icons.pause : Icons.play_arrow),
                label: Text(_running ? 'Pauza' : 'Davom etish'),
                onPressed: _togglePause,
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.filter_alt),
              label: Text(_redFilter ? 'Filtr: yoqiq' : 'Qizil filtr'),
              onPressed: () => setState(() => _redFilter = !_redFilter),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.nightlight),
              label: Text(_front ? 'Linza rejimi' : 'IR rejim (old kamera)'),
              onPressed: _toggleFront,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_front
                ? "IR rejim: xonani to'liq qorong'ilashtiring va old kamera bilan "
                    "atrofga qarang. Binafsha yoki oq miltillagan nuqta — tungi kameraning "
                    "infraqizil chirog'i bo'lishi mumkin. (Hamma telefonlarda ham ishlamaydi.)"
                : "Xonani qorong'ilashtiring. Telefonni ko'z balandligida ushlab, har bir "
                    "burchak, soat, zaryadlovchi, tutun datchigi, rozetka va javonlarga 2–3 "
                    "soniyadan qimirlatmay qarating. Qizil doira — linza bo'lishi mumkin: "
                    "yaqinroq borib, ko'z bilan tekshiring. Ko'z qorachig'i, shisha va metall "
                    "ham yaltirashi mumkin."),
          ),
        ),
      ],
    );
  }
}

class _GlintPainter extends CustomPainter {
  final List<Glint> glints;
  final int sensor;
  _GlintPainter(this.glints, this.sensor);

  @override
  void paint(Canvas canvas, Size size) {
    for (final g in glints) {
      final (px, py) = toPreview(g.x, g.y, sensor);
      final center = Offset(px * size.width, py * size.height);
      final color = g.confirmed ? Colors.red : Colors.yellow;
      canvas.drawCircle(
        center,
        g.confirmed ? 22 : 16,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GlintPainter old) => true;
}
