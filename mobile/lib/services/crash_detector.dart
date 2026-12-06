import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Akselerometr orqali keskin zarbani aniqlaydi.
///
/// Diqqat: telefon qo'ldan tushib ketsa ham chegara oshishi mumkin, shuning uchun
/// SOS darhol yuborilmaydi — avval 20 soniyalik ortga sanash ko'rsatiladi.
class CrashDetector {
  StreamSubscription<AccelerometerEvent>? _sub;
  DateTime _cooldownUntil = DateTime.fromMillisecondsSinceEpoch(0);

  final ValueNotifier<double> currentG = ValueNotifier<double>(1.0);
  final ValueNotifier<bool> active = ValueNotifier<bool>(false);

  double thresholdG = 4.0;
  void Function(double g)? onCrash;

  void start() {
    if (_sub != null) return;
    _sub = accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen(
      _onEvent,
      onError: (Object _) => stop(),
    );
    active.value = true;
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    active.value = false;
  }

  /// Sinov uchun zarbani qo'lda ishga tushirish.
  void simulate() => onCrash?.call(thresholdG);

  void _onEvent(AccelerometerEvent e) {
    final g = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z) / 9.81;
    currentG.value = g;
    final now = DateTime.now();
    if (g >= thresholdG && now.isAfter(_cooldownUntil)) {
      _cooldownUntil = now.add(const Duration(seconds: 30));
      onCrash?.call(g);
    }
  }
}
