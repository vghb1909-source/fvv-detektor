// Tekshiruv natijasini PDF dalolatnoma qilib tayyorlash va ulashish.
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../ble/detector_service.dart';
import '../data/risk.dart';
import '../data/room_store.dart';
import '../pro/audit_log.dart';

String _two(int v) => v.toString().padLeft(2, '0');
String fmtDate(DateTime d) =>
    '${_two(d.day)}.${_two(d.month)}.${d.year} ${_two(d.hour)}:${_two(d.minute)}';

String _riskName(RiskLevel l) => switch (l) {
      RiskLevel.high => 'Yuqori',
      RiskLevel.medium => "O'rta",
      RiskLevel.low => 'Past',
    };

// O'zbek apostroflarini oddiy apostrofga aylantirish
String _norm(String s) => s.replaceAll(RegExp('[ʻʼ‘’`]'), "'");

/// Kirillni ham chiqarish uchun assets/fonts/ ga NotoSans shriftlarini qo'ying
/// (SOZLASH.md ga qarang). Shrift bo'lmasa, standart shrift ishlatiladi
/// va lotin bo'lmagan harflar "?" bilan almashtiriladi.
Future<(pw.ThemeData, bool)> _theme() async {
  try {
    final reg = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    return (pw.ThemeData.withFont(base: reg, bold: bold), true);
  } catch (_) {
    return (pw.ThemeData.base(), false);
  }
}

Future<void> shareReport({
  required DetectorService svc,
  required String place,
  required String inspector,
  RoomProfile? room,
  RoomDiff? diff,
}) async {
  final (theme, unicode) = await _theme();
  String t(String s) {
    final n = _norm(s);
    return unicode ? n : n.replaceAll(RegExp(r'[^\x20-\xFF]'), '?');
  }

  final now = DateTime.now();
  final devices = svc.devices.values.toList()
    ..sort((a, b) => b.risk.level.index.compareTo(a.risk.level.index));
  final flagged = devices.where((d) => d.risk.level != RiskLevel.low).toList();
  final high = devices.where((d) => d.risk.level == RiskLevel.high).length;
  final lens = svc.lensConfirmed ?? 0;

  final findings = <String>[
    if (high > 0) 'Kamera ishlab chiqaruvchisiga tegishli yoki kameraga xos $high ta qurilma aniqlandi.',
    if (svc.sessionMaxMed >= 10) 'Doimiy radiosignal fon ustidan ${svc.sessionMaxMed.toStringAsFixed(1)} dB gacha oshdi.',
    if (svc.sessionMaxPeak >= 15) 'Portlab uzatuvchi signal (GSM turidagi) ${svc.sessionMaxPeak.toStringAsFixed(1)} dB gacha qayd etildi.',
    if (lens > 0) 'Linza tekshiruvida $lens ta tasdiqlangan yaltirash nuqtasi topildi.',
    if (diff != null && diff.added.isNotEmpty) 'Namunaga nisbatan ${diff.added.length} ta yangi qurilma paydo bo\'lgan.',
  ];
  final conclusion = findings.isEmpty
      ? 'Tekshiruv davomida shubhali holat aniqlanmadi.'
      : "Shubhali holat aniqlandi. Ko'rsatilgan joylarni qo'shimcha ko'zdan kechirish tavsiya etiladi.";

  // --- Soxtalashtirib bo'lmaydigan jurnalga yozish ---
  // Mazmun hash'i: hisobotning asosiy faktlaridan hisoblanadi
  final contentHash = sha256hex([
    place, inspector, svc.sessionStart.toIso8601String(),
    svc.sessionMaxMed.toStringAsFixed(1), svc.sessionMaxPeak.toStringAsFixed(1),
    lens.toString(),
    for (final d in flagged) '${d.kind}:${d.mac}:${d.risk.level.index}',
  ].join('|'));
  final entry = await AuditLog().append(
    place: place,
    inspector: inspector,
    contentHash: contentHash,
    summary: findings.isEmpty ? 'Toza' : 'Shubhali: ${flagged.length}',
  );

  final doc = pw.Document(theme: theme);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    build: (ctx) => [
      pw.Text(t("Yashirin qurilmalar bo'yicha tekshiruv dalolatnomasi"),
          style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 12),
      pw.TableHelper.fromTextArray(
        cellAlignment: pw.Alignment.centerLeft,
        headerCount: 0,
        data: [
          [t('Joy'), t(place)],
          [t('Tekshiruvchi'), t(inspector)],
          [t('Tekshiruv boshlangan'), fmtDate(svc.sessionStart)],
          [t('Hisobot tuzilgan'), fmtDate(now)],
          [t('Detektor'), t('FVV Detektor, dastur ${svc.status['v'] ?? '-'}')],
          [t('Kalibrovka'), t(svc.calibrated ? 'bajarilgan' : 'bajarilmagan')],
          [t('Dalolatnoma raqami'), '#${entry.seq}'],
          [t('Nazorat kodi'), entry.shortCode],
        ],
      ),
      pw.SizedBox(height: 16),
      pw.Text(t('1. Radiosignal'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      pw.Text(t('Doimiy signal maksimumi: ${svc.sessionMaxMed.toStringAsFixed(1)} dB; '
          "cho'qqi maksimumi: ${svc.sessionMaxPeak.toStringAsFixed(1)} dB (fon ustidan).")),
      pw.SizedBox(height: 12),
      pw.Text(t('2. Wi-Fi, Bluetooth va tarmoq qurilmalari'),
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      pw.Text(t('Jami aniqlangan: ${devices.length}; shubhali: ${flagged.length}.')),
      if (flagged.isNotEmpty) ...[
        pw.SizedBox(height: 6),
        pw.TableHelper.fromTextArray(
          headers: [t('Tur'), t('Nomi'), 'MAC', t('Signal'), t('Xavf'), t('Sabab')],
          cellStyle: const pw.TextStyle(fontSize: 8),
          headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
          data: [
            for (final d in flagged)
              [
                d.kind == 'w' ? 'Wi-Fi' : (d.kind == 'b' ? 'BT' : 'LAN'),
                t(d.name.isEmpty ? '-' : d.name),
                d.mac,
                d.kind == 'n' ? '-' : '${d.rssi} dBm',
                t(_riskName(d.risk.level)),
                t(d.risk.reasons.join('; ')),
              ],
          ],
        ),
      ],
      pw.SizedBox(height: 12),
      pw.Text(t('3. Linza tekshiruvi'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      pw.Text(t(svc.lensConfirmed == null
          ? "O'tkazilmagan."
          : 'Tasdiqlangan yaltirash nuqtalari: $lens.')),
      if (room != null && diff != null) ...[
        pw.SizedBox(height: 12),
        pw.Text(t('4. "Toza xona" namunasi bilan solishtirish'),
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        pw.Text(t('Namuna: ${room.name} (${fmtDate(room.savedAt)}). '
            "Yangi qurilmalar: ${diff.added.length}; yo'qolganlar: ${diff.missing.length}; "
            'signal farqi: ${diff.rfDelta.toStringAsFixed(1)} dB.')),
        for (final d in diff.added)
          pw.Bullet(text: t('Yangi: ${d.name.isEmpty ? '(nomsiz)' : d.name} - ${d.mac}, ${d.rssi} dBm')),
      ],
      pw.SizedBox(height: 16),
      pw.Text(t('Xulosa'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      for (final f in findings) pw.Bullet(text: t(f)),
      pw.Text(t(conclusion)),
      pw.SizedBox(height: 16),
      pw.Text(
        t("Izoh: qurilma shubhali joylarni ko'rsatadi, yakuniy xulosa ko'zdan kechirish "
            "natijasida chiqariladi. Faqat yozib oladigan va hech narsa uzatmaydigan, "
            "linzasi yo'q qurilmalar ushbu usullar bilan aniqlanmasligi mumkin."),
        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
      ),
      pw.SizedBox(height: 6),
      pw.Text(
        t('Nazorat kodi ${entry.shortCode}, dalolatnoma raqami #${entry.seq} ilovaning ichki '
            'jurnalida saqlangan. Hisobot mazmuni o\'zgartirilsa yoki jurnaldan o\'chirilsa, '
            'kod mos kelmay qoladi.'),
        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
      ),
      pw.SizedBox(height: 28),
      pw.Text(t('Tekshiruvchi: ____________________   ${t(inspector)}')),
    ],
  ));

  final stamp = '${now.year}${_two(now.month)}${_two(now.day)}_${_two(now.hour)}${_two(now.minute)}';
  await Printing.sharePdf(bytes: await doc.save(), filename: 'tekshiruv_$stamp.pdf');
}
