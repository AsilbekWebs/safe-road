import 'package:flutter/material.dart';
import 'package:yandex_maps_mapkit/init.dart' as ymk;

import 'ai/assistant.dart';
import 'data/local_store.dart';
import 'data/radar_db.dart';
import 'map/yandex_api.dart';
import 'screens/home_shell.dart';
import 'services/alert_player.dart';
import 'services/app_scope.dart';
import 'services/crash_detector.dart';
import 'services/drive_monitor.dart';
import 'services/nav_state.dart';
import 'services/weather_service.dart';
import 'widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (yandexEnabled) {
    // Yandex xaritasi, probka, qidiruv va marshrut (o'zbek tilida).
    await ymk.initMapkit(apiKey: mapkitApiKey, locale: 'uz_UZ');
  }
  final store = await LocalStore.open();
  final alerts = AlertPlayer();
  await alerts.init();
  final crash = CrashDetector()..thresholdG = store.crashThresholdG;
  final weather = WeatherService();
  final nav = NavState(alerts: alerts);
  final monitor = DriveMonitor(store: store, alerts: alerts, weather: weather)..radars = await RadarDb.load();
  final services = AppServices(
    store: store,
    alerts: alerts,
    monitor: monitor,
    crash: crash,
    weather: weather,
    nav: nav,
    assistant: Assistant(monitor: monitor, nav: nav, weather: weather),
  );
  nav.attach(monitor);
  initAi();
  runApp(AppScope(services: services, child: const SafeRoadApp()));
  // Telegram va boshqa ilovalardan kelgan lokatsiya havolalari.
  nav.listenForLinks();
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
