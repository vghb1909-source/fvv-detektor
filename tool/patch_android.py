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

# --- Native audio moduli (ultratovush uchun yuqori chastotali PCM oqimi) ---
# flutter create MainActivity.kt ni har safar qayta yaratadi, shuning uchun
# uni EventChannel qo'shilgan variant bilan almashtiramiz.
MAIN_ACTIVITY = r'''package uz.fvv.fvv_detektor

import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterActivity() {
    @Volatile private var recording = false
    private var thread: Thread? = null
    private val main = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "fvv/audio")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(args: Any?, sink: EventChannel.EventSink?) {
                    if (sink != null) start(sink)
                }
                override fun onCancel(args: Any?) { stop() }
            })
    }

    private fun start(sink: EventChannel.EventSink) {
        if (recording) return
        recording = true
        thread = Thread {
            // Eng yuqori namuna chastotasini tanlaymiz (48k -> 44.1k)
            var rate = 48000
            var minBuf = AudioRecord.getMinBufferSize(rate,
                AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            if (minBuf <= 0) {
                rate = 44100
                minBuf = AudioRecord.getMinBufferSize(rate,
                    AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            }
            if (minBuf <= 0) {
                main.post { sink.error("buf", "AudioRecord bufer xatosi", null) }
                recording = false
                return@Thread
            }
            val bufSize = maxOf(minBuf, 8192)
            // UNPROCESSED — ovoz filtrlarisiz (yuqori chastotalar kesilmaydi)
            var rec = try {
                AudioRecord(MediaRecorder.AudioSource.UNPROCESSED, rate,
                    AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, bufSize * 2)
            } catch (e: Exception) { null }
            if (rec == null || rec.state != AudioRecord.STATE_INITIALIZED) {
                rec?.release()
                rec = try {
                    AudioRecord(MediaRecorder.AudioSource.MIC, rate,
                        AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, bufSize * 2)
                } catch (e: Exception) { null }
            }
            if (rec == null || rec.state != AudioRecord.STATE_INITIALIZED) {
                main.post { sink.error("init", "Mikrofon ochilmadi (ruxsat?)", null) }
                recording = false
                return@Thread
            }
            val sr = rate
            main.post { sink.success(sr) } // birinchi hodisa: namuna chastotasi (Int)
            val buffer = ByteArray(bufSize)
            try {
                rec.startRecording()
                while (recording) {
                    val n = rec.read(buffer, 0, buffer.size)
                    if (n > 0) {
                        val chunk = buffer.copyOf(n)
                        main.post { if (recording) sink.success(chunk) }
                    }
                }
            } catch (e: Exception) {
                main.post { sink.error("read", e.message, null) }
            } finally {
                try { rec.stop() } catch (e: Exception) {}
                rec.release()
            }
        }
        thread!!.start()
    }

    private fun stop() {
        recording = false
        thread = null
    }
}
'''

kt_dir = Path("android/app/src/main/kotlin/uz/fvv/fvv_detektor")
if kt_dir.exists():
    (kt_dir / "MainActivity.kt").write_text(MAIN_ACTIVITY, encoding="utf-8")
    print("MainActivity.kt (native audio) yozildi")
else:
    # paket yo'li boshqacha bo'lsa, mavjud MainActivity.kt ni topib almashtiramiz
    for p in Path("android/app/src/main/kotlin").rglob("MainActivity.kt"):
        p.write_text(MAIN_ACTIVITY, encoding="utf-8")
        print(f"MainActivity.kt yozildi: {p}")
        break
