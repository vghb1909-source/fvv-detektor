# FVV Detektor ilovasi — o'rnatish va ishga tushirish

## 1. Loyiha yaratish

```bash
flutter create --org uz.fvv fvv_detektor
cd fvv_detektor
```

Keyin shu arxivdagi `pubspec.yaml` va `lib/` papkasini loyihaga ko'chirib, eskisining o'rniga qo'ying va:

```bash
flutter pub get
```

## 2. Android ruxsatlari

`android/app/src/main/AndroidManifest.xml` faylida `<manifest …>` tegiga
`xmlns:tools="http://schemas.android.com/tools"` qo'shing va `<application>` dan oldin yozing:

```xml
<uses-permission android:name="android.permission.BLUETOOTH_SCAN"
    android:usesPermissionFlags="neverForLocation" tools:targetApi="s" />
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
<!-- Telefonning o'zi Wi-Fi tarmoqlarni skanerlashi uchun (Android talabi) -->
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_WIFI_STATE" />
<uses-permission android:name="android.permission.CHANGE_WIFI_STATE" />
<uses-permission android:name="android.permission.NEARBY_WIFI_DEVICES"
    android:usesPermissionFlags="neverForLocation" tools:targetApi="tiramisu" />
<!-- Faqat ulangan mahalliy tarmoqdagi qurilmalarni topish uchun (internetga chiqmaydi) -->
<uses-permission android:name="android.permission.INTERNET" />
```

`neverForLocation` — Bluetooth skan joylashuvni kuzatish uchun ishlatilmasligini bildiradi.
Android Wi-Fi tarmoqlar ro'yxatini faqat joylashuv ruxsati va GPS yoqilganda beradi —
bu Android qoidasi, ilova joylashuvni hech qayerga yubormaydi. Foydalanuvchiga shuni tushuntiring.

`android/app/build.gradle` da `minSdkVersion` kamida **21** bo'lsin.

## 3. iPhone (iOS) uchun

`ios/Runner/Info.plist` ga qo'shing:

```xml
<key>NSBluetoothAlwaysUsageDescription</key>
<string>Detektor qurilmasiga ulanish uchun Bluetooth kerak</string>
<key>NSCameraUsageDescription</key>
<string>Yashirin kamera linzasini qidirish uchun kamera kerak</string>
```

Android uchun kamera ruxsatini `camera` plagini o'zi qo'shadi va so'raydi.

## 4. Ishga tushirish

```bash
flutter run
```

1. Detektorni yoqing → ilovada **Qurilmani qidirish** → `FVV-D1` ni tanlang.
2. **Radar** → telefon va routerdan uzoqroqda **Kalibrovka**.
3. **Qurilmalar** → **Skanerlash**. Qizil — yuqori xavf, sariq — o'rta.

## 5. Fayllar tuzilishi

```
lib/
  main.dart                 — ulanish ekrani va asosiy menyu
  ble/detector_service.dart — BLE bilan ishlash (PROTOKOL.md ga mos)
  data/risk.dart            — xavf bahosi, kamera MAC ro'yxati
  screens/radar_screen.dart — signal kuchi va grafik
  screens/devices_screen.dart — Wi-Fi/Bluetooth qurilmalar ro'yxati
```

## 6. Linza qidirish (v0.2)

`lib/vision/glint_detector.dart` — "chiroq farqi" usuli: chiroq yoniq va o'chiq kadrlar
solishtiriladi, faqat chiroqqa javob beradigan kichik yorqin nuqtalar qoladi.
`lib/screens/lens_screen.dart` — ekran: sariq doira — shubhali, qizil — bir necha
sikl takrorlangan (tasdiqlangan) nuqta, telefon titraydi.

**Sozlash:** belgilar joyi ekranda siljib chiqsa — `toPreview()` funksiyasidagi burilishni
tekshiring. Yolg'on nuqta ko'p bo'lsa — `findGlints()` dagi `minOn`/`minDiff` ni oshiring,
linza topilmasa — kamaytiring.

## 7. "Hisobot" bo'limi (v0.3)

- **Joriy tekshiruv** — boshlanish vaqti, signal maksimumi, qurilmalar soni, linza natijasi.
  "Yangi tekshiruv" hammasini nolga tushiradi.
- **"Toza xona" namunasi** — xona toza paytida skanerlab saqlanadi. Keyin namunani tanlasangiz,
  yangi paydo bo'lgan qurilmalar qizil bilan ko'rinadi. Telefonlarning o'zgaruvchan
  Bluetooth manzillari solishtirishga qo'shilmaydi (yolg'on "yangi" chiqmasligi uchun).
- **PDF hisobot** — dalolatnoma: joy, tekshiruvchi, vaqt, radiosignal, shubhali qurilmalar
  jadvali, linza natijasi, namuna bilan solishtirish, xulosa va imzo joyi.
  Telefon "Ulashish" oynasi orqali Telegram, pochta yoki printerga yuboriladi.

**Kirill harflari uchun shrift (ixtiyoriy):** Google Fonts saytidan **Noto Sans**ni yuklab,
`NotoSans-Regular.ttf` va `NotoSans-Bold.ttf` fayllarini `assets/fonts/` papkasiga qo'ying,
so'ng `pubspec.yaml` dagi `assets:` qatorlari oldidagi `#` belgisini olib tashlang.
Shriftsiz ham ishlaydi, faqat lotin bo'lmagan harflar "?" bo'lib chiqadi.

## 8. Detektorsiz rejim (v0.4)

Ilova endi detektorsiz to'liq ochiladi. Detektor — yuqoridagi "Detektor" tugmasi orqali ixtiyoriy.

| Vazifa | Telefonning o'zi | Detektor bilan |
|---|---|---|
| Linza qidirish, IR rejim | ✔ | ✔ |
| Bluetooth qurilmalar, AirTag/SmartTag | ✔ | ✔ (+ detektor antennasi) |
| Wi-Fi tarmoqlar ro'yxati | ✔ faqat Android | ✔ (iPhone ham) |
| Ulangan Wi-Fi tarmog'idagi kameralar | ✔ (ONVIF + SSDP) | ✔ |
| Magnit datchik | ✔ | ✔ |
| Radiosignal (GSM, radio mikrofon) | ✘ | ✔ |

Tarmoq skaneri (`lib/phone/lan_discovery.dart`) faqat "kim bor?" so'rovini yuboradi:
IP-kameralar ONVIF orqali o'zini tanitadi (nomi va modeli bilan). Port skanerlash va
qurilmalarga kirishga urinish yo'q.

## 9. Keyingi bosqich

- Topilgan nuqtalarni TFLite SI modeli bilan qo'shimcha tekshirish
- Pullik funksiyalar (namuna va hisobot) uchun obuna
- Routerga ulangan kameralarni ko'rish (proshivka 2-bosqichi)
- Kamera MAC ro'yxatini rasmiy IEEE bazasidan to'ldirish

## 10. Professional himoya (v0.5)

Yuqoridagi qalqon belgisi (chap yuqorida) orqali "Jurnal va himoya" ochiladi.

- **Soxtalashtirib bo'lmaydigan jurnal.** Har bir PDF dalolatnoma jurnalga yoziladi va
  tartib raqami hamda nazorat kodi (hash) oladi. Yozuvlar zanjir bilan bog'langan: biror
  yozuvni o'zgartirsa yoki o'chirsa, "jurnal buzilgan" ko'rsatiladi. `lib/pro/audit_log.dart`.
- **PIN qulfi.** Ilova ochilganda 4 raqamli kod so'raydi. PIN ochiq saqlanmaydi, faqat
  hash'i. `lib/pro/app_lock.dart`.
- Dalolatnomaning o'zida ham dalolatnoma raqami va nazorat kodi chop etiladi — hisobot
  haqiqiyligini shu kod orqali jurnaldagi yozuv bilan solishtirib tekshiriladi.
