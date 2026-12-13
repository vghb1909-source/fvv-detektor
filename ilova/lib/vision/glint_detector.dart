// Linza aks etishini aniqlash ("chiroq farqi" usuli).
//
// G'oya: kamera linzasi yorug'likni aynan manbaga qaytaradi (retro-aks etish).
// Telefon chirog'i YONIQ paytda linza kichik, juda yorqin nuqta bo'lib ko'rinadi,
// chiroq O'CHIQ paytda esa bu nuqta yo'qoladi. Ikki kadrni solishtirib,
// faqat chiroqqa "javob beradigan" kichik nuqtalarni ajratamiz.
// Katta yaltiroq yuzalar (oyna, deraza, lak) o'lcham bo'yicha chiqarib tashlanadi.
//
// Bu birinchi, SI siz usul. Keyingi bosqichda topilgan nuqtalarni
// TFLite modeli bilan qo'shimcha tekshirish mumkin.

import 'dart:math';
import 'dart:typed_data';

import 'package:camera/camera.dart';

class LumaFrame {
  final int w, h;
  final Uint8List data;
  LumaFrame(this.w, this.h, this.data);
}

/// Kadrni kichraytirib yorqinlik xaritasiga aylantiradi.
/// Har bir step x step blokdan ENG YORQIN pikselni oladi — shunda
/// 1–2 pikselli kichik yaltirash ham yo'qolmaydi.
LumaFrame? lumaFromImage(CameraImage img, {int step = 4}) {
  if (img.planes.isEmpty) return null;
  final p = img.planes[0];
  final bytes = p.bytes;
  final rowStride = p.bytesPerRow;
  final isBgra = img.format.group == ImageFormatGroup.bgra8888;
  final pixStride = isBgra ? 4 : (p.bytesPerPixel ?? 1);
  final ch = isBgra ? 1 : 0; // BGRA da yashil kanal yorqinlikka eng yaqin

  final w = img.width ~/ step, h = img.height ~/ step;
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var m = 0;
      for (var dy = 0; dy < step; dy++) {
        final row = (y * step + dy) * rowStride;
        for (var dx = 0; dx < step; dx++) {
          final idx = row + (x * step + dx) * pixStride + ch;
          if (idx < bytes.length) {
            final v = bytes[idx];
            if (v > m) m = v;
          }
        }
      }
      out[y * w + x] = m;
    }
  }
  return LumaFrame(w, h, out);
}

class Glint {
  final double x, y; // 0..1, kadr koordinatalarida
  final int size; // necha katakdan iborat
  final int strength; // chiroq yoniq/o'chiq farqi
  bool confirmed = false;
  Glint(this.x, this.y, this.size, this.strength);
}

/// Chiroq yoniq (on) va o'chiq (off) kadrlardan shubhali nuqtalarni topadi.
List<Glint> findGlints(
  LumaFrame on,
  LumaFrame off, {
  int minOn = 245, // yoniq kadrda deyarli to'yingan (linza retro-aksi juda yorqin)
  int minDiff = 110, // o'chiq kadrga nisbatan katta farq (plastik yaltirashini kesadi)
  int maxSize = 6, // undan katta dog' — oyna/yaltiroq yuza, linza emas
  int maxResults = 8,
}) {
  if (on.w != off.w || on.h != off.h) return [];
  final w = on.w, h = on.h, n = w * h;
  final mask = Uint8List(n);
  for (var i = 0; i < n; i++) {
    // Linza: yoniqда to'yingan VA o'chiqда qorong'i (katta farq).
    // Plastik/metall yaltirashi o'chiqда ham yorqin qoladi — shuni chiqaramiz.
    if (on.data[i] >= minOn && on.data[i] - off.data[i] >= minDiff && off.data[i] < 160) {
      mask[i] = 1;
    }
  }

  final res = <Glint>[];
  final stack = <int>[];
  for (var i = 0; i < n; i++) {
    if (mask[i] != 1) continue;
    mask[i] = 2;
    stack
      ..clear()
      ..add(i);
    var size = 0, sx = 0, sy = 0, best = 0;
    while (stack.isNotEmpty) {
      final j = stack.removeLast();
      final x = j % w, y = j ~/ w;
      size++;
      sx += x;
      sy += y;
      best = max(best, on.data[j] - off.data[j]);
      if (x > 0 && mask[j - 1] == 1) { mask[j - 1] = 2; stack.add(j - 1); }
      if (x < w - 1 && mask[j + 1] == 1) { mask[j + 1] = 2; stack.add(j + 1); }
      if (y > 0 && mask[j - w] == 1) { mask[j - w] = 2; stack.add(j - w); }
      if (y < h - 1 && mask[j + w] == 1) { mask[j + w] = 2; stack.add(j + w); }
    }
    if (size <= maxSize) {
      res.add(Glint((sx / size + 0.5) / w, (sy / size + 0.5) / h, size, best));
    }
  }
  res.sort((a, b) => b.strength.compareTo(a.strength));
  return res.length > maxResults ? res.sublist(0, maxResults) : res;
}

/// Bir necha sikl davomida bir joyda takrorlangan nuqtani "tasdiqlangan" deb belgilaydi.
/// Tasodifiy yaltirash (harakat, yorug'lik o'zgarishi) shu bilan kamayadi.
class GlintTracker {
  static const grid = 16;
  final Map<int, int> _score = {};

  int _bucket(Glint g) =>
      (g.y * grid).floor().clamp(0, grid - 1) * grid + (g.x * grid).floor().clamp(0, grid - 1);

  List<Glint> update(List<Glint> glints) {
    final hit = <int>{};
    for (final g in glints) {
      final b = _bucket(g);
      // qo'shni kataklardagi oldingi natijani ham hisobga olamiz (qo'l qimirlashi)
      var target = b;
      for (final d in [0, -1, 1, -grid, grid, -grid - 1, -grid + 1, grid - 1, grid + 1]) {
        if ((_score[b + d] ?? 0) > 0) { target = b + d; break; }
      }
      hit.add(target);
    }
    for (final k in _score.keys.toList()) {
      if (!hit.contains(k)) {
        final v = _score[k]! - 1;
        if (v <= 0) {
          _score.remove(k);
        } else {
          _score[k] = v;
        }
      }
    }
    for (final k in hit) {
      _score[k] = min((_score[k] ?? 0) + 1, 5);
    }
    for (final g in glints) {
      final b = _bucket(g);
      for (final d in [0, -1, 1, -grid, grid, -grid - 1, -grid + 1, grid - 1, grid + 1]) {
        if ((_score[b + d] ?? 0) >= 3) { g.confirmed = true; break; } // 3 sikl takror
      }
    }
    return glints;
  }

  void reset() => _score.clear();
}

/// Kadrning o'rtacha yorqinligi (0..255). Xona qorong'imi — shuni bilish uchun.
int avgBrightness(LumaFrame f) {
  if (f.data.isEmpty) return 0;
  var sum = 0;
  for (final v in f.data) {
    sum += v;
  }
  return sum ~/ f.data.length;
}

/// Kadr koordinatasini ekran (tik holat) koordinatasiga o'tkazadi.
(double, double) toPreview(double x, double y, int sensorOrientation) {
  switch (sensorOrientation) {
    case 90:
      return (1 - y, x);
    case 180:
      return (1 - x, 1 - y);
    case 270:
      return (y, 1 - x);
    default:
      return (x, y);
  }
}
