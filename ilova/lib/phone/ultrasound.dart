// Ultratovush aniqlagich: mikrofondan tovushni olib, 18–22 kHz oralig'idagi
// (quloqqa eshitilmaydigan) energiyani o'lchaydi. Ba'zi yashirin mikrofonlar,
// kameralar va ultratovush "mayoqlari" shu diapazonda signal chiqaradi.
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

class UltrasoundReading {
  final double highLevel; // 18–22 kHz energiya ulushi (0..1)
  final double peakFreqHz; // eng kuchli yuqori chastota
  final List<double> spectrum; // ko'rsatish uchun (soddalashtirilgan)
  UltrasoundReading(this.highLevel, this.peakFreqHz, this.spectrum);
}

class Ultrasound extends ChangeNotifier {
  static const _sampleRate = 44100;
  static const _fftSize = 2048; // bin = 44100/2048 ≈ 21.5 Hz
  static const _lowHz = 18000.0; // yuqori diapazon boshi
  static const _highHz = 21500.0; // Nyquist (22050) dan pastroq

  final _rec = AudioRecorder();
  StreamSubscription<Uint8List>? _sub;
  final _buf = <double>[];
  bool running = false;
  String? error;

  UltrasoundReading? reading;
  double maxHigh = 0; // sessiyadagi eng yuqori daraja

  // FFT uchun oldindan hisoblangan "bit-reversal" va burilish jadvali
  late final List<int> _rev = _bitReversal(_fftSize);
  late final List<double> _cosT = List.generate(_fftSize ~/ 2, (i) => cos(-2 * pi * i / _fftSize));
  late final List<double> _sinT = List.generate(_fftSize ~/ 2, (i) => sin(-2 * pi * i / _fftSize));
  late final List<double> _hann =
      List.generate(_fftSize, (i) => 0.5 - 0.5 * cos(2 * pi * i / (_fftSize - 1)));

  Future<void> start() async {
    if (running) return;
    error = null;
    try {
      if (!await _rec.hasPermission()) {
        error = 'Mikrofon ruxsati berilmadi';
        notifyListeners();
        return;
      }
      final stream = await _rec.startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: _sampleRate,
        numChannels: 1,
      ));
      running = true;
      maxHigh = 0;
      notifyListeners();
      _sub = stream.listen(_onPcm, onError: (e) {
        error = 'Mikrofon xatosi: $e';
        running = false;
        notifyListeners();
      });
    } catch (e) {
      error = 'Mikrofon ochilmadi: $e';
      notifyListeners();
    }
  }

  Future<void> stop() async {
    running = false;
    await _sub?.cancel();
    _sub = null;
    try {
      await _rec.stop();
    } catch (_) {}
    _buf.clear();
    notifyListeners();
  }

  void _onPcm(Uint8List bytes) {
    // PCM16 little-endian -> normallashtirilgan double
    final bd = ByteData.sublistView(bytes);
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      _buf.add(bd.getInt16(i, Endian.little) / 32768.0);
    }
    while (_buf.length >= _fftSize) {
      final frame = _buf.sublist(0, _fftSize);
      _buf.removeRange(0, _fftSize ~/ 2); // 50% ustma-ust
      _analyze(frame);
    }
    // xotira o'smasin
    if (_buf.length > _fftSize * 4) _buf.removeRange(0, _buf.length - _fftSize);
  }

  void _analyze(List<double> frame) {
    final re = Float64List(_fftSize);
    final im = Float64List(_fftSize);
    for (var i = 0; i < _fftSize; i++) {
      re[_rev[i]] = frame[i] * _hann[i];
    }
    // iteratsion radix-2 FFT
    for (var len = 2; len <= _fftSize; len <<= 1) {
      final half = len >> 1;
      final step = _fftSize ~/ len;
      for (var i = 0; i < _fftSize; i += len) {
        var k = 0;
        for (var j = i; j < i + half; j++) {
          final wr = _cosT[k], wi = _sinT[k];
          final tr = re[j + half] * wr - im[j + half] * wi;
          final ti = re[j + half] * wi + im[j + half] * wr;
          re[j + half] = re[j] - tr;
          im[j + half] = im[j] - ti;
          re[j] += tr;
          im[j] += ti;
          k += step;
        }
      }
    }

    final bins = _fftSize ~/ 2;
    final binHz = _sampleRate / _fftSize;
    var total = 1e-9, high = 0.0, peakMag = 0.0, peakHz = 0.0;
    final spec = <double>[];
    for (var i = 1; i < bins; i++) {
      final mag = sqrt(re[i] * re[i] + im[i] * im[i]);
      total += mag;
      final hz = i * binHz;
      if (hz >= _lowHz && hz <= _highHz) {
        high += mag;
        if (mag > peakMag) {
          peakMag = mag;
          peakHz = hz;
        }
      }
      if (i % 16 == 0) spec.add(mag); // ko'rsatish uchun kamaytiramiz
    }
    final level = (high / total).clamp(0.0, 1.0);
    if (level > maxHigh) maxHigh = level;
    reading = UltrasoundReading(level, peakMag > 0 ? peakHz : 0, spec);
    notifyListeners();
  }

  static List<int> _bitReversal(int n) {
    final rev = List<int>.filled(n, 0);
    var j = 0;
    for (var i = 1; i < n; i++) {
      var bit = n >> 1;
      for (; (j & bit) != 0; bit >>= 1) {
        j &= ~bit;
      }
      j |= bit;
      rev[i] = j;
    }
    return rev;
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
