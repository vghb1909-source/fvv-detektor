// Treker kuzatuvi xizmati (singleton). BLE skanerlashni UI'dan ajratib,
// doimiy ishlatadi. Fon rejimi yoqilganda flutter_foreground_task jarayonni
// tirik saqlaydi, shuning uchun ilova minimallashtirilsa ham skan davom etadi.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';

class SeenDevice {
  final String id;
  String name;
  int manuf;
  final DateTime first;
  DateTime last;
  int count;
  int lastRssi;
  SeenDevice(this.id, this.name, this.manuf, this.first)
      : last = first,
        count = 1,
        lastRssi = 0;

  Duration get span => last.difference(first);
  String? get trackerType {
    if (manuf == 76) return 'Apple (AirTag bo\'lishi mumkin)';
    if (manuf == 117) return 'Samsung (SmartTag bo\'lishi mumkin)';
    if (manuf == 224) return 'Google (Find My Device)';
    return null;
  }
}

@pragma('vm:entry-point')
void trackerForegroundCallback() {
  FlutterForegroundTask.setTaskHandler(_NoopHandler());
}

// Skan asosiy izolatда ishlaydi; bu handler faqat xizmatni tirik tutadi.
class _NoopHandler extends TaskHandler {
  @override
  void onStart(DateTime timestamp, TaskStarter starter) {}
  @override
  void onRepeatEvent(DateTime timestamp) {}
  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

class TrackerService extends ChangeNotifier {
  TrackerService._();
  static final TrackerService instance = TrackerService._();

  final _ble = FlutterReactiveBle();
  StreamSubscription<DiscoveredDevice>? _sub;
  Timer? _tick;

  final Map<String, SeenDevice> seen = {};
  bool monitoring = false;
  bool background = false;
  DateTime? startedAt;
  String? error;
  int _lastAlertCount = 0;

  static const minSpan = Duration(minutes: 3);
  static const minCount = 5;

  bool following(SeenDevice s) => s.span >= minSpan && s.count >= minCount;
  List<SeenDevice> get followers => seen.values.where(following).toList();

  Future<void> start({required bool bg}) async {
    if (monitoring) {
      // faqat fon rejimini o'zgartirish
      await _applyBackground(bg);
      return;
    }
    error = null;
    monitoring = true;
    startedAt = DateTime.now();
    seen.clear();
    _lastAlertCount = 0;
    notifyListeners();

    _sub = _ble.scanForDevices(withServices: [], scanMode: ScanMode.balanced).listen((d) {
      if (d.name == 'FVV-D1') return;
      final md = d.manufacturerData;
      final mf = md.length >= 2 ? md[0] | (md[1] << 8) : -1;
      final s = seen.putIfAbsent(d.id, () => SeenDevice(d.id, d.name, mf, DateTime.now()));
      s.last = DateTime.now();
      s.count++;
      s.lastRssi = d.rssi;
      if (d.name.isNotEmpty) s.name = d.name;
      if (mf >= 0) s.manuf = mf;
    }, onError: (e) {
      error = 'Xato: $e';
      monitoring = false;
      notifyListeners();
    });

    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      _checkAlert();
      notifyListeners();
    });

    await _applyBackground(bg);
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _tick?.cancel();
    _tick = null;
    monitoring = false;
    await _applyBackground(false);
    notifyListeners();
  }

  Future<void> _applyBackground(bool bg) async {
    background = bg;
    try {
      if (bg) {
        if (!await FlutterForegroundTask.isRunningService) {
          await FlutterForegroundTask.startService(
            notificationTitle: 'FVV Detektor',
            notificationText: 'Treker kuzatuvi faol',
            callback: trackerForegroundCallback,
          );
        }
      } else {
        if (await FlutterForegroundTask.isRunningService) {
          await FlutterForegroundTask.stopService();
        }
      }
    } catch (e) {
      error = 'Fon rejimi: $e';
    }
    notifyListeners();
  }

  void _checkAlert() {
    final f = followers.length;
    if (f > _lastAlertCount) {
      HapticFeedback.heavyImpact();
      if (background) {
        FlutterForegroundTask.updateService(
          notificationTitle: 'Diqqat: treker aniqlandi',
          notificationText: '$f ta qurilma sizga ergashyapti',
        );
      }
    } else if (f == 0 && background) {
      FlutterForegroundTask.updateService(
        notificationTitle: 'FVV Detektor',
        notificationText: 'Treker kuzatuvi faol',
      );
    }
    _lastAlertCount = f;
  }
}
