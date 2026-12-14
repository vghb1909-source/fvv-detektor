import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'ble/detector_service.dart';
import 'permissions.dart';
import 'pro/app_lock.dart';
import 'screens/devices_screen.dart';
import 'screens/journal_screen.dart';
import 'screens/lens_screen.dart';
import 'screens/radar_screen.dart';
import 'screens/rooms_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Fon rejimi (treker kuzatuvi) uchun bildirishnoma xizmati
  FlutterForegroundTask.initCommunicationPort();
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'fvv_tracker',
      channelName: 'Treker kuzatuvi',
      channelDescription: 'Fon rejimida treker kuzatuvi faol',
      channelImportance: NotificationChannelImportance.LOW,
      priority: NotificationPriority.LOW,
    ),
    iosNotificationOptions: const IOSNotificationOptions(),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.repeat(15000),
      autoRunOnBoot: false,
      allowWakeLock: true,
      allowWifiLock: true,
    ),
  );
  runApp(const App());
}

class App extends StatefulWidget {
  const App({super.key});
  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  final svc = DetectorService();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FVV Detektor',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.red,
        brightness: Brightness.dark,
      ),
      // PIN qo'yilgan bo'lsa, ochilishda so'raladi. Ilova detektorsiz to'liq ishlaydi.
      home: LockGate(child: MainTabs(svc: svc)),
    );
  }
}

// ---------------- Detektorga ulanish sahifasi ----------------
class ConnectPage extends StatefulWidget {
  final DetectorService svc;
  const ConnectPage({super.key, required this.svc});
  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  bool _closed = false;
  DetectorService get svc => widget.svc;

  void _onChange() {
    if (!mounted) return;
    if (svc.conn == Conn.connected && !_closed) {
      _closed = true;
      Navigator.of(context).pop(); // ulangach avtomatik yopiladi
    } else {
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    svc.addListener(_onChange);
  }

  @override
  void dispose() {
    svc.removeListener(_onChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connecting = svc.conn == Conn.connecting;
    return Scaffold(
      appBar: AppBar(title: const Text('Detektorga ulanish')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'FVV Detektor radiosignal (RF) bilan GSM "jiyron" va radio mikrofonlarni '
              'topadi — buni telefonning o\'zi qila olmaydi. Detektorni yoqing va qidiring.',
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.bluetooth_searching),
              label: Text(svc.searching ? 'Qidirilmoqda…' : 'Qurilmani qidirish'),
              onPressed: svc.searching || connecting
                  ? null
                  : () async {
                      if (await ensureBlePermissions()) {
                        svc.search();
                      } else if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Bluetooth ruxsati berilmadi')));
                      }
                    },
            ),
            if (svc.searching || connecting)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(),
              ),
            if (connecting)
              const Padding(padding: EdgeInsets.only(top: 8), child: Text('Ulanmoqda…')),
            if (svc.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(svc.error!, style: const TextStyle(color: Colors.redAccent)),
              ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                children: [
                  for (final d in svc.found)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.sensors),
                        title: Text(d.name.isEmpty ? 'FVV Detektor' : d.name),
                        subtitle: Text('Signal: ${d.rssi} dBm'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: connecting ? null : () => svc.connect(d.id),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Asosiy ekran ----------------
class MainTabs extends StatefulWidget {
  final DetectorService svc;
  const MainTabs({super.key, required this.svc});
  @override
  State<MainTabs> createState() => _MainTabsState();
}

class _MainTabsState extends State<MainTabs> {
  int tab = 0;

  void _openConnect() => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => ConnectPage(svc: widget.svc)));

  @override
  Widget build(BuildContext context) {
    final svc = widget.svc;
    return ListenableBuilder(
      listenable: svc,
      builder: (context, _) {
        final connected = svc.conn == Conn.connected;
        final bat = svc.batteryMv;
        return Scaffold(
          appBar: AppBar(
            title: const Text('FVV Detektor'),
            leading: IconButton(
              tooltip: 'Jurnal va himoya',
              icon: const Icon(Icons.shield_outlined),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('Jurnal va himoya')),
                  body: const JournalScreen(),
                ),
              )),
            ),
            actions: connected
                ? [
                    if (bat > 0) Center(child: Text('${(bat / 1000).toStringAsFixed(2)} V')),
                    IconButton(
                      tooltip: svc.muted ? 'Ovozni yoqish' : "Ovozni o'chirish",
                      icon: Icon(svc.muted ? Icons.volume_off : Icons.volume_up),
                      onPressed: svc.toggleMute,
                    ),
                    IconButton(
                      tooltip: 'Detektorni uzish',
                      icon: const Icon(Icons.link_off),
                      onPressed: svc.disconnect,
                    ),
                  ]
                : [
                    TextButton.icon(
                      icon: const Icon(Icons.bluetooth),
                      label: const Text('Detektor'),
                      onPressed: _openConnect,
                    ),
                  ],
          ),
          body: switch (tab) {
            0 => RadarScreen(svc: svc, onConnect: _openConnect),
            1 => DevicesScreen(svc: svc),
            2 => LensScreen(onResult: svc.recordLens),
            _ => RoomsScreen(svc: svc),
          },
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.radar), label: 'Radar'),
              NavigationDestination(icon: Icon(Icons.list), label: 'Qurilmalar'),
              NavigationDestination(icon: Icon(Icons.camera), label: 'Linza'),
              NavigationDestination(icon: Icon(Icons.assignment), label: 'Hisobot'),
            ],
          ),
        );
      },
    );
  }
}
