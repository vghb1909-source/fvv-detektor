import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

/// Bluetooth skan va ulanish ruxsatlari (Android). iOS o'zi so'raydi.
Future<bool> ensureBlePermissions() async {
  if (!Platform.isAndroid) return true;
  final r = await [
    Permission.bluetoothScan,
    Permission.bluetoothConnect,
    Permission.locationWhenInUse, // Android 11 va eski, hamda Wi-Fi ro'yxati uchun
  ].request();
  return (r[Permission.bluetoothScan]?.isGranted ?? false) &&
      (r[Permission.bluetoothConnect]?.isGranted ?? false);
}
