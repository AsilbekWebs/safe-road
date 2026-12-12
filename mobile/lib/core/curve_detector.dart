// Oldindagi yo'l geometriyasidan burilishlarni aniqlash.
//
// Yo'l har 5 m da qayta nuqtalanadi, har bir joyda egrilik (κ = yo'nalish o'zgarishi / masofa)
// 30 m oynada hisoblanadi. R = 1/κ < 350 m bo'lgan bir tomonga yo'nalgan qismlar — burilish.
// Burilish radiusi 40 m oynadagi eng katta egrilikdan olinadi (siyrak nuqtali yo'llarda ham barqaror).
import 'dart:math' as math;

import 'road_graph.dart';

class RoadCurve {
  RoadCurve({
    required this.startM,
    required this.endM,
    required this.apexM,
    required this.radius,
    required this.turnDeg,
    required this.left,
    required this.severity,
  });

  /// Boshlanishi, tugashi va eng keskin joyi — oldindagi yo'l boshidan (mashinadan), metr.
  final double startM;
  final double endM;
  final double apexM;

  /// Eng kichik radius, metr.
  final double radius;

  /// Yo'nalishning umumiy o'zgarishi, gradus (musbat).
  final double turnDeg;

  /// true — chapga, false — o'ngga.
  final bool left;

  /// 0 — yumshoq, 1 — burilish, 2 — keskin, 3 — juda keskin.
  final int severity;

  /// Keyingi burilish bilan ketma-ket (oralig'i 60 m dan kam): ilon izi yoki S-shakl.
  bool seriesNext = false;
  bool seriesPrev = false;

  double get lengthM => endM - startM;
}

class CurveDetector {
  static const double step = 5;
  static const int detectHalf = 3; // ±15 m
  static const int radiusHalf = 4; // ±20 m
  static const double maxRadius = 350;
  static const double minTurnDeg = 12;
  static const double seriesGapM = 60;

  /// Siniq chiziqni teng [step] oraliqda qayta nuqtalash.
  static List<XY> resample(List<XY> pts, [double spacing = 5]) {
    if (pts.length < 2) return List.of(pts);
    final out = <XY>[pts.first];
    var carry = 0.0; // oxirgi chiqarilgan nuqtadan bo'lak boshigacha
    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i], b = pts[i + 1];
      final segLen = a.dist(b);
      if (segLen < 1e-9) continue;
      var pos = spacing - carry;
      while (pos <= segLen + 1e-9) {
        final t = pos / segLen;
        out.add(XY(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t));
        pos += spacing;
      }
      carry = segLen - (pos - spacing);
    }
    return out;
  }

  /// Bo'laklar yo'nalishi (radian, uzluksiz): h[i] — q[i] dan q[i+1] ga.
  static List<double> headings(List<XY> q) {
    final m = q.length - 1;
    final h = List<double>.filled(m < 0 ? 0 : m, 0);
    var prevRaw = 0.0;
    for (var i = 0; i < m; i++) {
      final a = math.atan2(q[i + 1].y - q[i].y, q[i + 1].x - q[i].x);
      if (i == 0) {
        h[0] = a;
      } else {
        var d = a - prevRaw;
        while (d > math.pi) {
          d -= 2 * math.pi;
        }
        while (d <= -math.pi) {
          d += 2 * math.pi;
        }
        h[i] = h[i - 1] + d;
      }
      prevRaw = a;
    }
    return h;
  }

  /// Oynali egrilik, 1/m: musbat — chapga.
  static List<double> curvature(List<double> h, int half) {
    final m = h.length;
    final k = List<double>.filled(m, 0);
    for (var i = 0; i < m; i++) {
      final lo = math.max(0, i - half);
      final hi = math.min(m - 1, i + half);
      if (hi == lo) continue;
      k[i] = (h[hi] - h[lo]) / ((hi - lo) * step);
    }
    return k;
  }

  /// [points] — mashinadan boshlanuvchi oldindagi yo'l (istalgan zichlikda).
  static List<RoadCurve> detect(List<XY> points) => detectResampled(resample(points));

  static List<RoadCurve> detectResampled(List<XY> q) {
    if (q.length < 2 * detectHalf + 3) return <RoadCurve>[];
    final h = headings(q);
    final m = h.length;
    final kd = curvature(h, detectHalf);
    final kr = curvature(h, radiusHalf);
    const thr = 1 / maxRadius;

    // Bir tomonga egilgan ketma-ket bo'laklar.
    final runs = <List<int>>[]; // [ishora, boshi, oxiri]
    for (var i = 0; i < m; i++) {
      final s = kd[i] > thr ? 1 : (kd[i] < -thr ? -1 : 0);
      if (s == 0) continue;
      if (runs.isNotEmpty && runs.last[0] == s && i - runs.last[2] <= 4) {
        runs.last[2] = i; // kichik uzilish (≤ 15 m) qo'shib yuboriladi
      } else {
        runs.add([s, i, i]);
      }
    }

    final curves = <RoadCurve>[];
    for (var r = 0; r < runs.length; r++) {
      final a = runs[r][1], b = runs[r][2];
      var lo = math.max(0, a - detectHalf);
      var hi = math.min(m - 1, b + detectHalf);
      if (r > 0) lo = math.max(lo, (runs[r - 1][2] + a) ~/ 2);
      if (r < runs.length - 1) hi = math.min(hi, (b + runs[r + 1][1]) ~/ 2);
      final turn = h[hi] - h[lo];
      final turnDeg = turn.abs() * 180 / math.pi;
      if (turnDeg < minTurnDeg) continue;
      var kmax = 0.0;
      var apex = a;
      for (var i = a; i <= b; i++) {
        final v = kr[i].abs();
        if (v > kmax) {
          kmax = v;
          apex = i;
        }
      }
      // Oyna 40 m bo'lgani uchun juda qisqa burilishda egrilik "yoyiladi": kd dan ham tekshiramiz.
      for (var i = a; i <= b; i++) {
        kmax = math.max(kmax, kd[i].abs() * 0.9);
      }
      if (kmax <= 0) continue;
      var radius = math.max(8.0, 1 / kmax);
      // Siyrak nuqtali bir xil yoyda eng kichik radius cho'qqilarda kichrayib ketadi: o'rtacha
      // radius (uzunlik / burchak) unga yaqin bo'lsa, 0,75 qismigacha ko'tariladi. Murakkab
      // burilishda (yumshoq + keskin qism) o'rtacha radius ancha katta bo'ladi va hisobga olinmaydi.
      final avg = (b + 1 - a) * step / turn.abs();
      if (avg / radius < 1.8) radius = math.max(radius, 0.75 * avg);
      if (radius > maxRadius) continue;
      curves.add(RoadCurve(
        startM: a * step,
        endM: (b + 1) * step,
        apexM: (apex + 0.5) * step,
        radius: radius,
        turnDeg: turnDeg,
        left: turn > 0,
        severity: severityOf(radius, turnDeg),
      ));
    }
    for (var i = 0; i + 1 < curves.length; i++) {
      if (curves[i + 1].startM - curves[i].endM < seriesGapM) {
        curves[i].seriesNext = true;
        curves[i + 1].seriesPrev = true;
      }
    }
    return curves;
  }

  /// Keskinlik darajasi: radius va burilish burchagi bo'yicha.
  static int severityOf(double radius, double turnDeg) {
    var s = radius < 40 ? 3 : (radius < 100 ? 2 : (radius < 250 ? 1 : 0));
    if (turnDeg < 25 && s > 0) s -= 1;
    if (turnDeg >= 120 && radius < 80) s = 3;
    return s;
  }
}
