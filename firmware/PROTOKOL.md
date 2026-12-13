# FVV Detektor — 1-bosqich: ulanish sxemasi va BLE protokoli

## 1. Ulanish sxemasi (ESP32-S3 DevKitC-1)

| Modul | Modul chiqishi | ESP32-S3 |
|---|---|---|
| AD8317 (yoki AD8318) | VOUT | GPIO4 |
| AD8317 | VCC / GND | 5V (yoki modul talabiga ko'ra 3.3V) / GND |
| Batareya (+) | 100k + 100k bo'luvchi o'rtasi | GPIO5 |
| Passiv buzzer | + / − | GPIO17 / GND |
| LED | anod (220 Om orqali) / katod | GPIO16 / GND |
| 18650 + TP4056 (himoyali) | OUT+ / OUT− | 5V (yoki 3.3V stabilizator orqali) / GND |

**Eslatma:** AD8317 chiqishi 2,5 V dan oshmasligini multimetr bilan tekshiring (ESP32 ADC ~3,1 V gacha o'qiydi). AD8318 ishlatsangiz, koddagi `RF_SLOPE_MV_PER_DB` ni `25.0f` ga o'zgartiring.

## 2. Dasturni yuklash (Arduino IDE)

1. Boards Manager → **esp32 by Espressif** o'rnating.
2. Library Manager → **NimBLE-Arduino** (h2zero), **2.x versiya**.
3. Plata: **ESP32S3 Dev Module**, USB CDC On Boot: Enabled.
4. `fvv_detektor.ino` ni oching → Upload.
5. Serial Monitor (115200) da `FVV Detektor 0.1.0 tayyor` chiqishi kerak.

## 3. BLE protokoli (Flutter ilova shu bo'yicha yoziladi)

Qurilma nomi: `FVV-D1`
Servis: `7a3e1000-4c2b-4f8e-9d1a-2b6c5e8f0a01`

### 3.1 RF — `7a3e1001-…` (NOTIFY, 10 marta/soniya, 8 bayt, little-endian)

| Bayt | Tur | Maydon | Ma'nosi |
|---|---|---|---|
| 0–1 | uint16 | medMv | median kuchlanish, mV |
| 2–3 | uint16 | peakMv | eng past kuchlanish (eng kuchli lahzali signal), mV |
| 4–5 | int16 | medDb10 | fon ustidan dB × 10 (doimiy signal) |
| 6–7 | int16 | peakDb10 | fon ustidan dB × 10 (portlab uzatuvchilar, GSM) |

Kalibrovka qilinmagan bo'lsa (`base = 0`), dB qiymatlari ~0 bo'ladi.

### 3.2 Qurilmalar — `7a3e1002-…` (NOTIFY, JSON matn)

Wi-Fi tarmoq:
```json
{"t":"w","m":"AA:BB:CC:DD:EE:FF","r":-61,"c":6,"e":3,"s":"TP-LINK_1234"}
```
`m` — BSSID, `r` — RSSI (dBm), `c` — kanal, `e` — shifrlash turi, `s` — tarmoq nomi.

Bluetooth qurilma:
```json
{"t":"b","m":"aa:bb:cc:dd:ee:ff","r":-72,"n":"","mf":76}
```
`n` — nomi (bo'lsa), `mf` — ishlab chiqaruvchi kodi (76 = Apple, AirTag bo'lishi mumkin; -1 = yo'q).

Skan tugadi: `{"t":"end","k":"w"}` (Wi-Fi) yoki `{"t":"end","k":"b"}` (Bluetooth).

### 3.3 Boshqaruv — `7a3e1003-…` (WRITE, matn)

| Buyruq | Vazifasi |
|---|---|
| `SCAN` | Wi-Fi, keyin Bluetooth skan |
| `SCANW` | faqat Wi-Fi |
| `SCANB` | faqat Bluetooth (8 soniya) |
| `CAL` | toza joyda fonni o'lchash (2 soniya), xotiraga saqlanadi |
| `MUTE1` / `MUTE0` | buzzerni o'chirish / yoqish |

### 3.4 Holat — `7a3e1004-…` (READ + NOTIFY, har 5 soniyada)

```json
{"v":"0.1.0","bat":3950,"base":1480,"mute":0,"scan":0,"cal":0}
```
`scan`: 0 — bo'sh, 1 — Wi-Fi skan, 2 — Bluetooth skan.

## 4. Sinov tartibi

1. Yoqing → LED sekin miltillaydi.
2. Telefonda **nRF Connect** ilovasini oching → `FVV-D1` ga ulaning (LED doim yonadi).
3. Telefon va routerdan 3–4 m uzoqda `CAL` yozing (UTF-8 matn).
4. RF xarakteristikasida Notify ni yoqing → telefonni qurilmaga yaqinlashtirib qo'ng'iroq qiling: `medDb10`/`peakDb10` oshishi va buzzer chiqillashi kerak.
5. `SCAN` yozing → Qurilmalar xarakteristikasida Wi-Fi va Bluetooth ro'yxati keladi.

## 5. Bu versiyaning cheklovlari

- Wi-Fi skan faqat **tarmoq tarqatayotgan** (AP rejimidagi) qurilmalarni ko'radi. Routerga **ulangan** kameralarni ko'rish uchun 2-bosqichda "promiscuous" tinglash rejimi qo'shiladi.
- Telefon ulanganida uning o'z Bluetooth signali `peak` qiymatini biroz ko'taradi — `med` qiymatiga tayaning yoki telefonni 1–2 m uzoqda ushlang.
- Telefonlar Bluetooth manzilini vaqti-vaqti bilan almashtiradi — ilova buni hisobga oladi.
