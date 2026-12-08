import 'dart:math' as math;

import 'models.dart';

/// Marshrut bo'yicha yo'l ko'rsatish: qolgan masofa, keyingi manevr, marshrutdan chiqish,
/// joriy tezlik cheklovi. Xarita xizmatidan mustaqil (testlanadi).
class GuideState {
  const GuideState({
    required this.remainingM,
    required this.remainingS,
    this.next,
    this.nextDistanceM,
    required this.offRoute,
    this.speedLimitKmh,
    required this.arrived,
    required this.segmentIndex,
    this.alongM = 0,
  });

  final double remainingM;
  final double remainingS;
  final Maneuver? next;
  final double? nextDistanceM;
  final bool offRoute;
  final double? speedLimitKmh;
  final bool arrived;
  final int segmentIndex;

  /// Marshrut boshidan bosib o'tilgan masofa, m.
  final double alongM;
}

class NavigationGuide {
  NavigationGuide(this.route) : _cum = _cumulative(route.points);

  final RouteOption route;
  final List<double> _cum;
  int _seg = 0;
  int _offCount = 0;

  double get totalM => _cum.isEmpty ? 0 : _cum.last;

  /// Marshrut boshidan [pointIndex] nuqtagacha masofa, m.
  double cumAt(int pointIndex) => _cum.isEmpty ? 0 : _cum[pointIndex.clamp(0, _cum.length - 1)];

  static List<double> _cumulative(List<GeoPoint> pts) {
    final out = <double>[0];
    for (var i = 1; i < pts.length; i++) {
      out.add(out.last + distanceM(pts[i - 1], pts[i]));
    }
    return out;
  }

  /// [accuracyM] — GPS aniqligi: marshrutdan chiqish shunga qarab aniqlanadi.
  GuideState update(GeoPoint p, {double accuracyM = 10}) {
    final pts = route.points;
    if (pts.length < 2) {
      return GuideState(remainingM: 0, remainingS: 0, offRoute: false, arrived: true, segmentIndex: 0);
    }
    // Oldingi joydan biroz orqaga va oldinga qarab eng yaqin bo'lakni topish.
    var best = double.infinity;
    var bestSeg = _seg;
    var bestT = 0.0;
    final from = math.max(0, _seg - 3);
    final to = math.min(pts.length - 2, _seg + 60);
    for (var i = from; i <= to; i++) {
      final (d, t) = _project(p, pts[i], pts[i + 1]);
      if (d < best) {
        best = d;
        bestSeg = i;
        bestT = t;
      }
    }
    if (best > 80) {
      // Uzoqlashib ketgan bo'lsa, butun marshrut bo'yicha qidirish.
      for (var i = 0; i < pts.length - 1; i++) {
        final (d, t) = _project(p, pts[i], pts[i + 1]);
        if (d < best) {
          best = d;
          bestSeg = i;
          bestT = t;
        }
      }
    }
    _seg = bestSeg;
    final along = _cum[bestSeg] + (_cum[bestSeg + 1] - _cum[bestSeg]) * bestT;
    final remaining = math.max(0.0, totalM - along);
    final offLimit = math.max(45.0, accuracyM * 1.5);
    _offCount = best > offLimit ? _offCount + 1 : 0;

    Maneuver? next;
    double? nextD;
    for (final m in route.maneuvers) {
      final at = _cum[math.min(m.pointIndex, _cum.length - 1)];
      if (at > along + 5) {
        next = m;
        nextD = at - along;
        break;
      }
    }
    final frac = totalM <= 0 ? 0.0 : remaining / totalM;
    double? limit;
    if (route.speedLimits.length > bestSeg) limit = route.speedLimits[bestSeg];
    return GuideState(
      remainingM: remaining,
      remainingS: route.bestTimeS * frac,
      next: next,
      nextDistanceM: nextD,
      offRoute: _offCount >= 3,
      speedLimitKmh: limit,
      arrived: remaining < 30,
      segmentIndex: bestSeg,
      alongM: along,
    );
  }

  /// Nuqtadan bo'lakkacha masofa va bo'lakdagi nisbiy o'rin (0..1).
  static (double, double) _project(GeoPoint p, GeoPoint a, GeoPoint b) {
    final k = math.cos(p.lat * math.pi / 180) * 111320.0;
    final ax = (a.lon - p.lon) * k, ay = (a.lat - p.lat) * 110540.0;
    final bx = (b.lon - p.lon) * k, by = (b.lat - p.lat) * 110540.0;
    final dx = bx - ax, dy = by - ay;
    final len2 = dx * dx + dy * dy;
    var t = len2 == 0 ? 0.0 : -(ax * dx + ay * dy) / len2;
    t = t.clamp(0.0, 1.0);
    final x = ax + dx * t, y = ay + dy * t;
    return (math.sqrt(x * x + y * y), t);
  }

  static double distanceM(GeoPoint a, GeoPoint b) {
    const r = 6371000.0;
    final p1 = a.lat * math.pi / 180, p2 = b.lat * math.pi / 180;
    final dp = p2 - p1, dl = (b.lon - a.lon) * math.pi / 180;
    final h = math.sin(dp / 2) * math.sin(dp / 2) + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) * math.sin(dl / 2);
    return 2 * r * math.asin(math.min(1.0, math.sqrt(h)));
  }
}

/// Manevr matni va masofa: "300 m dan keyin o'ngga buriling".
String maneuverPhrase(Maneuver m, double distanceM) {
  final d = distanceM < 1000 ? '${(distanceM / 10).round() * 10} m' : '${(distanceM / 1000).toStringAsFixed(1)} km';
  final act = switch (m.action) {
    'left' => 'chapga buriling',
    'right' => "o'ngga buriling",
    'slight_left' => 'chapga qiyshaying',
    'slight_right' => "o'ngga qiyshaying",
    'hard_left' => 'keskin chapga buriling',
    'hard_right' => "keskin o'ngga buriling",
    'uturn' => 'orqaga qayriling',
    'roundabout' => 'aylanma harakatga kiring',
    'finish' => 'manzilga yetasiz',
    _ => "to'g'riga yuring",
  };
  return '$d dan keyin $act';
}
