import 'package:flutter/material.dart';

import 'data/api_client.dart';
import 'data/local_store.dart';
import 'data/radar_db.dart';
import 'screens/home_shell.dart';
import 'services/alert_player.dart';
import 'services/app_scope.dart';
import 'services/crash_detector.dart';
import 'services/drive_monitor.dart';
import 'widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await LocalStore.open();
  final api = ApiClient(store);
  final alerts = AlertPlayer();
  await alerts.init();
  final crash = CrashDetector()..thresholdG = store.crashThresholdG;
  final monitor = DriveMonitor(api: api, store: store, alerts: alerts)..radars = await RadarDb.load();
  final services = AppServices(
    store: store,
    api: api,
    alerts: alerts,
    monitor: monitor,
    crash: crash,
  );
  runApp(AppScope(services: services, child: const SafeRoadApp()));
}

class SafeRoadApp extends StatelessWidget {
  const SafeRoadApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.amber,
      brightness: Brightness.dark,
    ).copyWith(primary: AppColors.amber, onPrimary: Colors.black, error: AppColors.red, surface: AppColors.panel);
    return MaterialApp(
      title: 'Safe Road',
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: AppColors.background,
        appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF0B0D10), centerTitle: false),
        navigationBarTheme: const NavigationBarThemeData(backgroundColor: Color(0xFF0B0D10)),
        inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      ),
      home: const HomeShell(),
    );
  }
}
