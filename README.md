# FVV Detektor

Yashirin kamera, "jiyron" va trekerlarni aniqlash tizimi.

- `ilova/` — Flutter telefon ilovasi (Android, iOS)
- `firmware/` — ESP32-S3 detektor proshivkasi va BLE protokoli
- `.github/workflows/build-apk.yml` — har bir `push` da APK ni avtomatik yasaydi

## APK ni olish

1. GitHub'da **Actions** bo'limida "APK yasash" yashil ✓ bo'lishini kuting (~8–10 daqiqa).
2. **Releases** bo'limiga kiring → eng yangi yig'ma → `app-release.apk` ni telefonda yuklab oling.
3. O'rnatishda "Noma'lum manbalardan o'rnatish"ga brauzer uchun ruxsat bering.
