import 'dart:math' as math;

import 'radar_tracker.dart';

/// GPS tezligini tozalaydi: joyida turganda shovqin "5 km/soat" ko'rsatmasligi uchun.
///
/// * Telefon GPS tezligini bersa, o'shandan foydalaniladi; tezlik o'z xatoligidan (speedAccuracy)
///   kichik bo'lsa, 0 deb olinadi. Telefon bir marta tezlik bergach, keyingi 0 qiymatlari ham to'g'ri hisoblanadi.
/// * Tezlikni bermaydigan qurilmada (masalan, emulyator) kamida max(5 m, GPS aniqligi) yurilgan
///   masofa va vaqtdan hisoblanadi; 4 soniyada shuncha yurilmasa — 0.
/// * Harakat 7,2 km/soatdan oshganda boshlanadi va 3,6 km/soatdan pasayganda to'xtagan deb olinadi.
class SpeedFilter {
  bool _deviceSpeed = false;
  bool _moving = false;
  double? _aLat, _aLon;
  DateTime? _aTime;
  double _calc = 0;

  bool get moving => _moving;

  void reset() {
    _moving = false;
    _aLat = _aLon = null;
    _aTime = null;
    _calc = 0;
  }

  /// m/s qaytaradi.
  double update({
    required double lat,
    required double lon,
    required DateTime time,
    required double speed,
    double speedAccuracy = 0,
    double accuracy = 0,
  }) {
    double raw;
    if (speed.isFinite && speed > 0) _deviceSpeed = true;
    if (_deviceSpeed) {
      raw = (speed.isFinite && speed > 0) ? speed : 0.0;
      if (speedAccuracy > 0 && raw < speedAccuracy) raw = 0;
    } else {
      final t0 = _aTime;
      if (t0 == null || time.isBefore(t0)) {
        _aLat = lat;
        _aLon = lon;
        _aTime = time;
        _calc = 0;
      } else {
        final dt = time.difference(t0).inMilliseconds / 1000.0;
        final d = RadarTracker.distanceM(_aLat!, _aLon!, lat, lon);
        if (dt > 0.3 && d >= math.max(5.0, accuracy)) {
          _calc = d / dt;
          _aLat = lat;
          _aLon = lon;
          _aTime = time;
        } else if (dt > 4) {
          _calc = 0;
          _aLat = lat;
          _aLon = lon;
          _aTime = time;
        }
      }
      raw = _calc;
    }
    if (accuracy > 40 && !_moving) raw = 0;
    if (_moving) {
      if (raw < 1.0) _moving = false;
    } else if (raw >= 2.0) {
      _moving = true;
    }
    return _moving ? raw : 0.0;
  }
}
