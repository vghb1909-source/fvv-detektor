"""AndroidManifest.xml ga ruxsatlarni, build.gradle ga compileSdk/minSdk ni qo'shadi.
Qayta ishga tushirilsa, takror qo'shmaydi."""
import re
from pathlib import Path

# --- build.gradle: compileSdk 37, minSdk 23 (reactive_ble va camera talabi) ---
COMPILE_SDK = 37
MIN_SDK = 23

for name in ("android/app/build.gradle.kts", "android/app/build.gradle"):
    g = Path(name)
    if not g.exists():
        continue
    t = g.read_text(encoding="utf-8")
    # compileSdk = flutter.compileSdkVersion  ->  compileSdk = 37  (Kotlin DSL)
    t = re.sub(r"compileSdk\s*=\s*flutter\.compileSdkVersion", f"compileSdk = {COMPILE_SDK}", t)
    # compileSdkVersion flutter.compileSdkVersion -> compileSdkVersion 37  (Groovy)
    t = re.sub(r"compileSdkVersion\s+flutter\.compileSdkVersion", f"compileSdkVersion {COMPILE_SDK}", t)
    # minSdk = flutter.minSdkVersion -> minSdk = 23
    t = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", f"minSdk = {MIN_SDK}", t)
    t = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", f"minSdkVersion {MIN_SDK}", t)
    # Lint tekshiruvini o'chirish (camera plaginining lint bug'i yig'ishni to'xtatmasin)
    if "checkReleaseBuilds" not in t:
        if name.endswith(".kts"):
            lint_block = ("android {\n"
                          "    lint {\n"
                          "        checkReleaseBuilds = false\n"
                          "        abortOnError = false\n"
                          "    }")
        else:
            lint_block = ("android {\n"
                          "    lintOptions {\n"
                          "        checkReleaseBuilds false\n"
                          "        abortOnError false\n"
                          "    }")
        t = t.replace("android {", lint_block, 1)
    g.write_text(t, encoding="utf-8")
    print(f"{name}: compileSdk={COMPILE_SDK}, minSdk={MIN_SDK}")

manifest = Path("android/app/src/main/AndroidManifest.xml")
text = manifest.read_text(encoding="utf-8")

PERMISSIONS = """
    <!-- FVV Detektor ruxsatlari -->
    <uses-permission android:name="android.permission.BLUETOOTH_SCAN"
        android:usesPermissionFlags="neverForLocation" tools:targetApi="s" />
    <uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
    <uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
    <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
    <uses-permission android:name="android.permission.ACCESS_WIFI_STATE" />
    <uses-permission android:name="android.permission.CHANGE_WIFI_STATE" />
    <uses-permission android:name="android.permission.NEARBY_WIFI_DEVICES"
        android:usesPermissionFlags="neverForLocation" tools:targetApi="tiramisu" />
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.CAMERA" />
    <uses-permission android:name="android.permission.RECORD_AUDIO" />
    <uses-permission android:name="android.permission.VIBRATE" />
    <!-- Fon rejimi (treker kuzatuvi) uchun -->
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
    <uses-permission android:name="android.permission.WAKE_LOCK" />
    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" />
"""

# flutter_foreground_task xizmati turini (Android 14+) belgilash
SERVICE_TAG = """        <service
            android:name="com.pravera.flutter_foreground_task.service.ForegroundService"
            android:foregroundServiceType="connectedDevice"
            android:exported="false"
            tools:replace="android:foregroundServiceType" />
"""

if "FVV Detektor ruxsatlari" not in text:
    if "xmlns:tools=" not in text:
        text = text.replace(
            'xmlns:android="http://schemas.android.com/apk/res/android"',
            'xmlns:android="http://schemas.android.com/apk/res/android"\n'
            '    xmlns:tools="http://schemas.android.com/tools"',
            1,
        )
    idx = text.index("<application")
    text = text[:idx] + PERMISSIONS.lstrip("\n") + "\n    " + text[idx:]
    # Ilova nomi
    text = text.replace('android:label="fvv_detektor"', 'android:label="FVV Detektor"')
    # Fon xizmati e'loni (</application> dan oldin)
    if "flutter_foreground_task.service.ForegroundService" not in text:
        text = text.replace("</application>", SERVICE_TAG + "    </application>", 1)
    manifest.write_text(text, encoding="utf-8")
    print("AndroidManifest.xml yangilandi")
else:
    print("Ruxsatlar allaqachon bor")
