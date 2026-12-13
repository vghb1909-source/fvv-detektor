"""AndroidManifest.xml ga FVV Detektor uchun kerakli ruxsatlarni qo'shadi.
Qayta ishga tushirilsa, takror qo'shmaydi."""
from pathlib import Path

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
    <uses-permission android:name="android.permission.VIBRATE" />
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
    manifest.write_text(text, encoding="utf-8")
    print("AndroidManifest.xml yangilandi")
else:
    print("Ruxsatlar allaqachon bor")
