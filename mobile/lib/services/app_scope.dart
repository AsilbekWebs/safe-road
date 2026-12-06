import 'package:flutter/widgets.dart';

import '../data/api_client.dart';
import '../data/local_store.dart';
import 'alert_player.dart';
import 'crash_detector.dart';
import 'drive_monitor.dart';

/// Istalgan joydan sahifa ochish uchun (masalan, zarba aniqlanganda SOS oynasi).
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// Ilova bo'ylab umumiy servislar.
class AppServices {
  AppServices({
    required this.store,
    required this.api,
    required this.alerts,
    required this.monitor,
    required this.crash,
  });

  final LocalStore store;
  final ApiClient api;
  final AlertPlayer alerts;
  final DriveMonitor monitor;
  final CrashDetector crash;
}

class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope topilmadi');
    return scope!.services;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) => services != oldWidget.services;
}
