// Ultratovush aniqlagich — native audio moduli (EventChannel "fvv/audio") orqali
// yuqori chastotali PCM oqimini oladi, FFT bilan tahlil qiladi.
// Telefon mikrofoni ~23 kHz gacha yetadi; undan yuqorisi detektor datchigi ishi.
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class UltrasoundReading {
  final double peakFreqHz; // yuqori diapazondagi eng kuchli chastota
  final double prominence; // cho'qqi / median (tiniq tonmi yoki shovqinmi)
  final double bandDb; // 15–23 kHz energiya, fon ustidan dB
  final List<double> spectrum; // 10–24 kHz ko'rinishi
  final double minHz, maxHz;
  UltrasoundReading(this.peakFreqHz, this.prominence, this.bandDb, this.spectrum,
      this.minHz, this.maxHz);
}

class Ultrasound extends ChangeNotifier {
  static const _ch = EventChannel('fvv/audio');
  static const _fftSize = 4096; // yaxshi chastota aniqligi

  StreamSubscription? _sub;
  int _sampleRate = 48000;
  final _buf = <double>[];
  bool running = false;
  String? error;
  UltrasoundReading? reading;

  // Kalibrovka: tinch xonaning 15–23 kHz fon darajasi
  double? _baseline;
  bool get calibrated => _baseline != null;
  bool _calibrating = false;
  final _calSamples = <double>[];

  double _lowHz = 15000, _highHz = 23000;

  late final List<int> _rev = _bitReversal(_fftSize);
  late final List<double> _cosT = List.generate(_fftSize ~/ 2, (i) => cos(-2 * pi * i / _fftSize));
  late final List<double> _sinT = List.generate(_fftSize ~/ 2, (i) => sin(-2 * pi * i / _fftSize));
  late final List<double> _hann =
      List.generate(_fftSize, (i) => 0.5 - 0.5 * cos(2 * pi * i / (_fftSize - 1)));

  Future<void> start() async {
    if (running) return;
    error = null;
    if (!(await Permission.microphone.request()).isGranted) {
      error = 'Mikrofon ruxsati berilmadi';
      notifyListeners();
      return;
    }
    try {
      _sub = _ch.receiveBroadcastStream().listen(_onEvent, onError: (e) {
        error = 'Mikrofon xatosi: $e';
        running = false;
        notifyListeners();
      });
      running = true;
      notifyListeners();
    } catch (e) {
      error = 'Audio oqim ochilmadi: $e';
      notifyListeners();
    }
  }

  Future<void> stop() async {
    running = false;
    await _sub?.cancel();
    _sub = null;
    _buf.clear();
    notifyListeners();
  }

  void calibrate() {
    _calibrating = true;
    _calSamples.clear();
    notifyListeners();
  }

  void _onEvent(dynamic e) {
    if (e is int) {
      // birinchi hodisa — namuna chastotasi
      _sampleRate = e;
      final nyq = _sampleRate / 2;
      _highHz = min(23000, nyq - 500);
      _lowHz = min(15000, _highHz - 4000);
      return;
    }
    if (e is! Uint8List) return;
    final bd = ByteData.sublistView(e);
    for (var i = 0; i + 1 < e.length; i += 2) {
      _buf.add(bd.getInt16(i, Endian.little) / 32768.0);
    }
    while (_buf.length >= _fftSize) {
      final frame = _buf.sublist(0, _fftSize);
      _buf.removeRange(0, _fftSize ~/ 2);
      _analyze(frame);
    }
    if (_buf.length > _fftSize * 4) _buf.removeRange(0, _buf.length - _fftSize);
  }

  void _analyze(List<double> frame) {
    final re = Float64List(_fftSize);
    final im = Float64List(_fftSize);
    for (var i = 0; i < _fftSize; i++) {
      re[_rev[i]] = frame[i] * _hann[i];
    }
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
    final binHz = _sampleRate / _fftSize;
    final loBin = (_lowHz / binHz).floor();
    final hiBin = min((_highHz / binHz).floor(), _fftSize ~/ 2 - 1);

    final mags = <double>[];
    var bandSum = 0.0, peakMag = 0.0, peakHz = 0.0;
    for (var i = loBin; i <= hiBin; i++) {
      final mag = sqrt(re[i] * re[i] + im[i] * im[i]);
      mags.add(mag);
      bandSum += mag;
      if (mag > peakMag) {
        peakMag = mag;
        peakHz = i * binHz;
      }
    }
    if (mags.isEmpty) return;
    final sorted = [...mags]..sort();
    final median = sorted[sorted.length ~/ 2] + 1e-9;
    final prominence = peakMag / median; // tiniq ton -> katta

    // Kalibrovka yoki fon ustidan dB
    final bandRms = bandSum / mags.length;
    if (_calibrating) {
      _calSamples.add(bandRms);
      if (_calSamples.length >= 20) {
        _baseline = _calSamples.reduce((a, b) => a + b) / _calSamples.length;
        _calibrating = false;
      }
    }
    final base = _baseline ?? bandRms;
    final bandDb = 20 * (log(bandRms / (base + 1e-9)) / ln10);

    // Ko'rsatish uchun 10–24 kHz spektri (downsample)
    final spec = <double>[];
    final sLo = (10000 / binHz).floor();
    final sHi = min((24000 / binHz).floor(), _fftSize ~/ 2 - 1);
    for (var i = sLo; i <= sHi; i += 2) {
      spec.add(sqrt(re[i] * re[i] + im[i] * im[i]));
    }

    reading = UltrasoundReading(peakHz, prominence, bandDb, spec, _lowHz, _highHz);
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
