import 'dart:math' as math;

import '../data/radar_db.dart';

/// Oldindagi radar yoki kamera haqidagi joriy ma'lumot.
class RadarAlert {
  const RadarAlert(this.point, this.distance, this.stage, this.isNewStage);
  final RadarPoint point;
  final double distance;

  /// 1 — birinchi ogohlantirish ("Oldinda radar"), 2 — 100 m qoldi ("Yuz metrdan keyin radar").
  final int stage;

  /// Shu yangilanishda bosqich o'zgardi: ovozli xabar shu paytda aytiladi.
  final bool isNewStage;
}

class _RadarState {
  _RadarState(this.minD) : lastD = minD;
  double minD;
  double lastD;
  int stage = 0;
  bool passed = false;
  int seen = 0;
}

/// Harakat yo'nalishida oldinda turgan statsionar radar va kameralarni kuzatadi.
///
/// Haqiqiy yo'lda ishlashi uchun shartlar ataylab yumshoq:
/// * ro'yxatdagi koordinatalar yo'ldan 20–80 m chetda bo'lishi mumkin;
/// * radar "oldinda" deb hisoblanadi, agar u harakat chizig'idan yon tomonga 60 m dan
///   (uzoqda — masofaning chorak qismidan, ya'ni ~14° dan) ko'p chetlashmagan bo'lsa:
///   yon ko'chalardagi kameralar aytilmaydi, koordinatasi biroz siljigan radar esa aytiladi;
/// * bir marta aytilgan radar, unga yaqinlashib borilayotgan ekan, yo'nalishdan qat'i nazar
///   kuzatilaveradi;
/// * yonidan o'tilgach (masofa yana o'sa boshlasa yoki radar orqada qolsa) ogohlantirish to'xtaydi.
class RadarTracker {
  RadarTracker([this.points = const []]);

  List<RadarPoint> points;

  /// 'all' — radar va kameralar, 'radar' — faqat radarlar, 'off' — o'chiq.
  String mode = 'all';

  static const double radarRangeM = 500;
  static const double cameraRangeM = 300;
  static const double scanM = 800;

  final Map<int, _RadarState> _state = {};
  int _round = 0;

  /// Eng yaqin radar yoki kameragacha masofa (yo'nalishdan qat'i nazar), holat qatori uchun.
  double? nearestM;

  /// Shu yangilanishda yonidan o'tib ketilgan (oldin aytilgan) radar: "Radardan chiqdingiz".
  RadarPoint? justPassed;

  void reset() {
    _state.clear();
    nearestM = null;
  }

  /// [headingDeg] — harakat yo'nalishi (shimoldan soat yo'nalishida, gradus), noma'lum bo'lsa null.
  /// [speedMs] — tezlik, m/s.
  RadarAlert? update(double lat, double lon, double? headingDeg, double speedMs) {
    _round++;
    nearestM = null;
    justPassed = null;
    if (mode == 'off' || points.isEmpty) {
      _state.clear();
      return null;
    }
    RadarPoint? bestP;
    _RadarState? bestS;
    var bestD = double.infinity;

    for (final p in points) {
      if (mode == 'radar' && !p.isRadar) continue;
      final d = distanceM(lat, lon, p.lat, p.lon); // 1376 ta nuqta: har soniyada hisoblash arzon
      if (nearestM == null || d < nearestM!) nearestM = d;
      if (d > scanM) continue;

      final st = _state.putIfAbsent(p.id, () => _RadarState(d));
      final prevD = st.lastD;
      st.lastD = d;
      st.seen = _round;
      if (d < st.minD) st.minD = d;
      if (st.passed) continue;

      // Yaqin kelib, endi uzoqlashyapmiz: yonidan o'tib ketildi.
      if (st.minD < 80 && d > st.minD + 15) {
        st.passed = true;
        if (st.stage > 0) justPassed = p;
        continue;
      }
      if (d > (p.isRadar ? radarRangeM : cameraRangeM)) continue;

      double? diff;
      if (headingDeg != null) {
        diff = angleDiff(bearingDeg(lat, lon, p.lat, p.lon), headingDeg);
        // Aytilgan radar orqada qoldi.
        if (st.stage > 0 && diff > 110 && d > 25) {
          st.passed = true;
          justPassed = p;
          continue;
        }
      }
      var ahead = false;
      if (diff != null) {
        final rad = diff * math.pi / 180;
        final along = d * math.cos(rad); // harakat chizig'i bo'yicha oldinga
        final cross = d * math.sin(rad); // yon tomonga chetlashish
        ahead = along > 0 && cross <= math.max(60.0, along * 0.25);
      }
      final locked = st.stage > 0 && d <= prevD + 3;
      if (!(ahead || locked || d < 30)) continue;
      // Joyida turganda yangi ogohlantirish boshlanmaydi.
      if (st.stage == 0 && speedMs < 1.5) continue;

      if (d < bestD) {
        bestD = d;
        bestP = p;
        bestS = st;
      }
    }
    _state.removeWhere((_, s) => s.seen != _round);

    if (bestP == null || bestS == null) return null;
    final stage = bestD <= 100 + speedMs * 1.2 ? 2 : 1;
    final isNew = bestS.stage < stage;
    if (isNew) bestS.stage = stage;
    return RadarAlert(bestP, bestD, stage, isNew);
  }

  static double distanceM(double la1, double lo1, double la2, double lo2) {
    const r = 6371000.0;
    final p1 = la1 * math.pi / 180, p2 = la2 * math.pi / 180;
    final dp = p2 - p1, dl = (lo2 - lo1) * math.pi / 180;
    final a = math.sin(dp / 2) * math.sin(dp / 2) + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) * math.sin(dl / 2);
    return 2 * r * math.asin(math.min(1.0, math.sqrt(a)));
  }

  static double bearingDeg(double la1, double lo1, double la2, double lo2) {
    final p1 = la1 * math.pi / 180, p2 = la2 * math.pi / 180, dl = (lo2 - lo1) * math.pi / 180;
    final y = math.sin(dl) * math.cos(p2);
    final x = math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  static double angleDiff(double a, double b) {
    var d = (a - b).abs() % 360;
    if (d > 180) d = 360 - d;
    return d;
  }
}
