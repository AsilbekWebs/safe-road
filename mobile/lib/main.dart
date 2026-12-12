import 'package:flutter/material.dart';

import 'data/local_store.dart';
import 'screens/home_shell.dart';
import 'services/alert_player.dart';
import 'services/app_scope.dart';
import 'services/crash_detector.dart';
import 'services/drive_monitor.dart';
import 'services/road_service.dart';
import 'services/weather_service.dart';
import 'widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await LocalStore.open();
  final alerts = AlertPlayer();
  await alerts.init();
  alerts.enabled = store.voiceEnabled;
  final crash = CrashDetector()..thresholdG = store.crashThresholdG;
  final weather = WeatherService();
  final road = RoadService();
  final monitor = DriveMonitor(store: store, alerts: alerts, weather: weather, road: road);
  final services = AppServices(
    store: store,
    alerts: alerts,
    monitor: monitor,
    crash: crash,
    weather: weather,
    road: road,
  );
  runApp(AppScope(services: services, child: const SafeRoadApp()));
}

class SafeRoadApp extends StatelessWidget {
  const SafeRoadApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.cyan,
      brightness: Brightness.dark,
    ).copyWith(
      primary: AppColors.cyan,
      onPrimary: Colors.black,
      secondary: AppColors.amber,
      error: AppColors.red,
      surface: AppColors.panel,
    );
    return MaterialApp(
      title: 'Safe Road',
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: AppColors.background,
        appBarTheme: const AppBarTheme(backgroundColor: AppColors.background, centerTitle: false),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: AppColors.background,
          indicatorColor: AppColors.cyan.withValues(alpha: 0.18),
          labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ),
        inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      ),
      home: const HomeShell(),
    );
  }
}
