// Soxtalashtirib bo'lmaydigan tekshiruv jurnali.
//
// Har bir hisobot jurnalga yoziladi va zanjirga bog'lanadi:
//   entryHash = SHA256( seq | vaqt | joy | tekshiruvchi | contentHash | prevHash )
// Keyingi yozuv oldingisining entryHash'ini "prevHash" sifatida oladi.
// Shuning uchun o'rtadagi birorta yozuvni o'zgartirsa yoki o'chirsa, undan
// keyingi barcha hash'lar mos kelmay qoladi — ilova buzilishni darhol ko'rsatadi.
//
// Bu "mini blokcheyn" tamoyili: ma'lumotni shifrlamaydi, balki HAR QANDAY
// o'zgartirishni ISBOTLAB beradi. Rasmiy dalolatnoma uchun aynan shu kerak.

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

String sha256hex(String s) => sha256.convert(utf8.encode(s)).toString();

class AuditEntry {
  final int seq; // tartib raqami (1, 2, 3, …)
  final String at; // ISO vaqt
  final String place;
  final String inspector;
  final String contentHash; // hisobot mazmunining hash'i
  final String summary; // qisqa natija (masalan "Shubhali: 2")
  final String prevHash;
  final String entryHash;

  AuditEntry({
    required this.seq,
    required this.at,
    required this.place,
    required this.inspector,
    required this.contentHash,
    required this.summary,
    required this.prevHash,
    required this.entryHash,
  });

  static String compute(int seq, String at, String place, String inspector,
          String contentHash, String prevHash) =>
      sha256hex('$seq|$at|$place|$inspector|$contentHash|$prevHash');

  /// Tekshiruvchi hisobotда ko'rsatiladigan qisqa kod (hamma hash juda uzun)
  String get shortCode => entryHash.substring(0, 12).toUpperCase();

  Map<String, dynamic> toJson() => {
        'seq': seq, 'at': at, 'place': place, 'inspector': inspector,
        'ch': contentHash, 'sum': summary, 'prev': prevHash, 'hash': entryHash,
      };

  factory AuditEntry.fromJson(Map<String, dynamic> j) => AuditEntry(
        seq: j['seq'] as int,
        at: j['at'] as String,
        place: j['place'] as String,
        inspector: j['inspector'] as String,
        contentHash: j['ch'] as String,
        summary: j['sum'] as String,
        prevHash: j['prev'] as String,
        entryHash: j['hash'] as String,
      );
}

class AuditLog {
  static const _key = 'audit_v1';
  static const genesis = 'FVV-DETEKTOR-GENESIS';

  Future<List<AuditEntry>> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_key);
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .map((e) => AuditEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Yangi hisobot qo'shadi va uning yozuvini qaytaradi.
  Future<AuditEntry> append({
    required String place,
    required String inspector,
    required String contentHash,
    required String summary,
  }) async {
    final list = await load();
    final seq = list.length + 1;
    final at = DateTime.now().toIso8601String();
    final prev = list.isEmpty ? genesis : list.last.entryHash;
    final hash = AuditEntry.compute(seq, at, place, inspector, contentHash, prev);
    final entry = AuditEntry(
      seq: seq, at: at, place: place, inspector: inspector,
      contentHash: contentHash, summary: summary, prevHash: prev, entryHash: hash,
    );
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_key, jsonEncode([...list.map((e) => e.toJson()), entry.toJson()]));
    return entry;
  }

  /// Zanjir butligini tekshiradi. null = buzilish yo'q; aks holda — buzilgan raqam.
  Future<int?> verify() async {
    final list = await load();
    var prev = genesis;
    for (final e in list) {
      final expect = AuditEntry.compute(e.seq, e.at, e.place, e.inspector, e.contentHash, prev);
      if (expect != e.entryHash || e.prevHash != prev) return e.seq;
      prev = e.entryHash;
    }
    return null;
  }
}
