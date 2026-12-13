// Topilgan qurilmalar va ularning xavf bahosi.
// Natija "aniq kamera" emas — "shubhali" degan ogohlantirish.

enum RiskLevel { low, medium, high }

class Risk {
  final RiskLevel level;
  final List<String> reasons;
  const Risk(this.level, this.reasons);
}

class FoundDevice {
  final String kind; // 'w' = Wi-Fi, 'b' = Bluetooth, 'n' = mahalliy tarmoq (LAN)
  final String mac; // 'n' uchun — IP manzil
  final int rssi; // 'n' uchun 0
  final String name;
  final int channel;
  final int manuf; // Bluetooth ishlab chiqaruvchi kodi, -1 = yo'q
  final String source; // 'Detektor', 'Telefon', 'Tarmoq'
  final bool onvif; // ONVIF video qurilma (IP-kamera/registrator)
  final String info; // tarmoq javobidagi qo'shimcha ma'lumot
  late final Risk risk;

  FoundDevice({
    required this.kind,
    required this.mac,
    required this.rssi,
    required this.name,
    this.channel = 0,
    this.manuf = -1,
    this.source = 'Detektor',
    this.onvif = false,
    this.info = '',
  }) {
    risk = assessRisk(this);
  }
}

// Kamera ishlab chiqaruvchilarining MAC prefikslari (OUI).
// DIQQAT: ro'yxatni rasmiy IEEE bazasi bilan tekshirib, kengaytirib boring:
// https://standards-oui.ieee.org
const Map<String, String> cameraOui = {
  '28:57:BE': 'Hikvision', '44:19:B6': 'Hikvision', '4C:BD:8F': 'Hikvision',
  'C0:56:E3': 'Hikvision', 'BC:AD:28': 'Hikvision', '54:C4:15': 'Hikvision',
  '18:68:CB': 'Hikvision',
  '3C:EF:8C': 'Dahua', '90:02:A9': 'Dahua', '4C:11:BF': 'Dahua',
  'E0:50:8B': 'Dahua', '14:A7:8B': 'Dahua', '38:AF:29': 'Dahua',
};

// Arzon mini-kameralarda ko'p uchraydigan IoT modul (Espressif)
const Set<String> iotOui = {
  '24:0A:C4', '30:AE:A4', '84:CC:A8', 'A4:CF:12', '7C:9E:BD', '24:6F:28',
  '8C:AA:B5', 'C8:2B:96', 'EC:FA:BC', '3C:71:BF', '10:52:1C', '48:3F:DA',
};

// Kameralarga xos Wi-Fi tarmoq nomlari
const List<String> camKeywords = [
  'cam', 'ipc', 'v380', 'hdwifi', 'lookcam', 'ezviz', 'imou', 'yoosee',
  'p2p', 'dvr', 'nvr', 'spy', 'tapo_c', 'hikvision', 'dahua',
];

// MAC tasodifiy (o'zgaruvchan) bo'lsa — ishlab chiqaruvchini aniqlab bo'lmaydi
bool isRandomMac(String mac) {
  // iPhone MAC o'rniga UUID beradi; IP manzil ham MAC emas
  if (mac.length != 17 || mac[2] != ':') return true;
  final b = int.tryParse(mac.substring(0, 2), radix: 16) ?? 0;
  return (b & 0x02) != 0;
}

Risk assessRisk(FoundDevice d) {
  final reasons = <String>[];
  var score = 0;

  if (d.mac.length >= 8 && !isRandomMac(d.mac)) {
    final oui = d.mac.substring(0, 8).toUpperCase();
    final cam = cameraOui[oui];
    if (cam != null) {
      score += 3;
      reasons.add('Kamera ishlab chiqaruvchisi: $cam');
    } else if (iotOui.contains(oui)) {
      score += 1;
      reasons.add("IoT modul — arzon kameralarda ko'p uchraydi");
    }
  }

  if (d.kind == 'n') {
    final text = '${d.name} ${d.info}'.toLowerCase();
    if (d.onvif) {
      score += 3;
      reasons.add('ONVIF video qurilma (IP-kamera yoki registrator)');
    } else if (camKeywords.any(text.contains)) {
      score += 2;
      reasons.add('Tarmoq javobi kameraga xos');
    }
  } else if (d.kind == 'w') {
    final n = d.name.toLowerCase();
    if (camKeywords.any(n.contains)) {
      score += 2;
      reasons.add('Tarmoq nomi kameraga xos: "${d.name}"');
    }
    if (d.name.isEmpty) {
      score += 1;
      reasons.add('Yashirin tarmoq');
    }
  } else {
    if (d.manuf == 76) {
      score += 1;
      reasons.add("Apple qurilma — AirTag bo'lishi mumkin");
    } else if (d.manuf == 117) {
      score += 1;
      reasons.add("Samsung qurilma — SmartTag bo'lishi mumkin");
    }
  }

  if (score > 0 && d.rssi < 0 && d.rssi > -50) {
    score += 1;
    reasons.add('Juda yaqin (${d.rssi} dBm)');
  }

  final level = score >= 3
      ? RiskLevel.high
      : score >= 1
          ? RiskLevel.medium
          : RiskLevel.low;
  return Risk(level, reasons);
}
