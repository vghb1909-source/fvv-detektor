// "Toza xona" — xona holatini saqlash va keyingi tekshiruvda solishtirish.
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'risk.dart';

class RoomProfile {
  final String name;
  final DateTime savedAt;
  final Map<String, String> devices; // kalit ("w:MAC") -> nomi
  final double rfMed; // saqlash paytidagi o'rtacha doimiy signal, dB

  RoomProfile(this.name, this.savedAt, this.devices, this.rfMed);

  Map<String, dynamic> toJson() => {
        'name': name,
        'at': savedAt.toIso8601String(),
        'dev': devices,
        'rf': rfMed,
      };

  factory RoomProfile.fromJson(Map<String, dynamic> j) => RoomProfile(
        j['name'] as String,
        DateTime.parse(j['at'] as String),
        Map<String, String>.from(j['dev'] as Map),
        (j['rf'] as num).toDouble(),
      );
}

class RoomDiff {
  final List<FoundDevice> added; // namunada yo'q, hozir bor
  final List<String> missing; // namunada bor, hozir yo'q
  final double rfDelta; // doimiy signal farqi, dB
  RoomDiff(this.added, this.missing, this.rfDelta);

  bool get suspicious => added.isNotEmpty || rfDelta >= 6;
}

// Telefonlar Bluetooth manzilini doim almashtiradi — ular har safar "yangi"
// bo'lib chiqmasligi uchun tasodifiy manzilli, xavfi past BLE qurilmalarni
// solishtirishga qo'shmaymiz.
bool _comparable(FoundDevice d) =>
    !(d.kind == 'b' && isRandomMac(d.mac) && d.risk.level == RiskLevel.low);

Map<String, String> snapshotDevices(Map<String, FoundDevice> now) => {
      for (final e in now.entries)
        if (_comparable(e.value)) e.key: e.value.name,
    };

RoomDiff compareRoom(RoomProfile p, Map<String, FoundDevice> now, double rfMed) {
  final added = <FoundDevice>[
    for (final e in now.entries)
      if (_comparable(e.value) && !p.devices.containsKey(e.key)) e.value,
  ];
  final missing = <String>[
    for (final e in p.devices.entries)
      if (!now.containsKey(e.key)) e.value.isEmpty ? e.key : '${e.value} (${e.key})',
  ];
  return RoomDiff(added, missing, rfMed - p.rfMed);
}

class RoomStore {
  static const _key = 'rooms_v1';

  Future<List<RoomProfile>> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => RoomProfile.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveAll(List<RoomProfile> rooms) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_key, jsonEncode(rooms.map((r) => r.toJson()).toList()));
  }

  Future<String> lastInspector() async =>
      (await SharedPreferences.getInstance()).getString('inspector') ?? '';

  Future<void> setInspector(String v) async =>
      (await SharedPreferences.getInstance()).setString('inspector', v);
}
