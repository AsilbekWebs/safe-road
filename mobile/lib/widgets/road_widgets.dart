import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/curve_announcer.dart';
import '../core/curve_detector.dart';
import '../core/road_graph.dart';
import 'common.dart';

/// "320 m", "1,2 km".
String formatDistance(double m) {
  if (m < 0) m = 0;
  if (m < 950) return '${(m / 10).round() * 10} m';
  return '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
}

/// Burilishning haqiqiy shakli (yo'l geometriyasidan): harakat yo'nalishi yuqoriga qaragan.
class CurveGlyph extends StatelessWidget {
  const CurveGlyph({super.key, required this.points, required this.color, this.size = 88});

  /// Mahalliy metr koordinatalari (x — sharq, y — shimol). Bo'sh bo'lsa — to'g'ri yo'l strelkasi.
  final List<XY> points;
  final Color color;
  final double size;

  /// [pts] dan burilish atrofidagi qism (40 m oldin, 40 m keyin).
  static List<XY> sliceFor(List<XY> pts, RoadCurve c) {
    if (pts.isEmpty) return const [];
    final a = (math.max(0.0, c.startM - 45) / CurveDetector.step).floor().clamp(0, pts.length - 1);
    final b = ((c.endM + 45) / CurveDetector.step).ceil().clamp(0, pts.length - 1);
    return pts.sublist(a, b + 1);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF060A10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.55), width: 1.5),
      ),
      child: CustomPaint(painter: _GlyphPainter(points, color)),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.points, this.color);
  final List<XY> points;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    List<Offset> pts;
    if (points.length < 2) {
      pts = [Offset(size.width / 2, size.height * 0.85), Offset(size.width / 2, size.height * 0.18)];
    } else {
      final p0 = points.first;
      var k = 1;
      while (k < points.length - 1 && points[k].dist(p0) < 20) {
        k++;
      }
      final a0 = math.atan2(points[k].y - p0.y, points[k].x - p0.x);
      final beta = math.pi / 2 - a0;
      final cb = math.cos(beta), sb = math.sin(beta);
      final rot = [
        for (final p in points)
          Offset((p.x - p0.x) * cb - (p.y - p0.y) * sb, -((p.x - p0.x) * sb + (p.y - p0.y) * cb)),
      ];
      var minX = 0.0, maxX = 0.0, minY = 0.0, maxY = 0.0;
      for (final o in rot) {
        minX = math.min(minX, o.dx);
        maxX = math.max(maxX, o.dx);
        minY = math.min(minY, o.dy);
        maxY = math.max(maxY, o.dy);
      }
      const pad = 16.0;
      final w = math.max(1.0, maxX - minX), h = math.max(1.0, maxY - minY);
      final s = math.min((size.width - 2 * pad) / w, (size.height - 2 * pad) / h);
      final ox = (size.width - w * s) / 2 - minX * s;
      final oy = (size.height - h * s) / 2 - minY * s;
      pts = [for (final o in rot) Offset(ox + o.dx * s, oy + o.dy * s)];
    }
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final o in pts.skip(1)) {
      path.lineTo(o.dx, o.dy);
    }
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, stroke..color = const Color(0xFF2A3446)..strokeWidth = 15);
    canvas.drawPath(path, stroke..color = color..strokeWidth = 8);

    // Strelka uchi.
    final end = pts.last;
    var j = pts.length - 2;
    while (j > 0 && (pts[j] - end).distance < 10) {
      j--;
    }
    final d = end - pts[j];
    final ang = math.atan2(d.dy, d.dx);
    const len = 15.0, half = 0.55;
    final tip = end + Offset(math.cos(ang), math.sin(ang)) * 4;
    final arrow = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(tip.dx - len * math.cos(ang - half), tip.dy - len * math.sin(ang - half))
      ..lineTo(tip.dx - len * math.cos(ang + half), tip.dy - len * math.sin(ang + half))
      ..close();
    canvas.drawPath(arrow, Paint()..color = color);
    // Boshlanish nuqtasi (mashina).
    canvas.drawCircle(pts.first, 5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _GlyphPainter old) => old.points != points || old.color != color;
}

/// Oldingi [window] metr: burilishlar rangli bo'laklar ko'rinishida.
class RoadStrip extends StatelessWidget {
  const RoadStrip({super.key, required this.curves, required this.length, this.window = 1500});

  final List<CurveView> curves;
  final double length;
  final double window;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 34,
        width: double.infinity,
        child: CustomPaint(painter: _StripPainter(curves, length, window)),
      );
}

class _StripPainter extends CustomPainter {
  _StripPainter(this.curves, this.length, this.window);
  final List<CurveView> curves;
  final double length;
  final double window;

  @override
  void paint(Canvas canvas, Size size) {
    const x0 = 16.0;
    final x1 = size.width - 4;
    const top = 4.0, th = 12.0;
    double xOf(double m) => x0 + (x1 - x0) * (m / window).clamp(0.0, 1.0);

    final track = RRect.fromLTRBR(x0, top, x1, top + th, const Radius.circular(6));
    canvas.drawRRect(track, Paint()..color = AppColors.panel2);
    if (length < window) {
      // Ma'lumot tugagan joydan keyin (yo'l oxiri yoki xarita chegarasi).
      final r = RRect.fromLTRBR(xOf(length), top, x1, top + th, const Radius.circular(6));
      canvas.drawRRect(r, Paint()..color = const Color(0xFF0B0F16));
    }
    canvas.save();
    canvas.clipRRect(track);
    for (final c in curves) {
      if (c.startM > window) break;
      final a = xOf(math.max(0.0, c.startM));
      final b = math.max(a + 4, xOf(math.min(window, c.endM)));
      final col = AppColors.severity(c.curve.severity);
      canvas.drawRect(Rect.fromLTRB(a, top, b, top + th),
          Paint()..color = c.curve.severity == 0 ? col.withValues(alpha: 0.45) : col);
    }
    canvas.restore();

    final tick = Paint()
      ..color = AppColors.muted.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (final m in [500.0, 1000.0, 1500.0]) {
      if (m > window) continue;
      final x = xOf(m);
      if (m < window) canvas.drawLine(Offset(x, top - 2), Offset(x, top + th + 2), tick);
      final label = m >= 1000 ? '${(m / 1000).toStringAsFixed(m % 1000 == 0 ? 0 : 1).replaceAll('.', ',')} km' : '${m.round()} m';
      final tp = TextPainter(
        text: TextSpan(text: label, style: const TextStyle(color: AppColors.muted, fontSize: 10.5)),
        textDirection: TextDirection.ltr,
      )..layout();
      final lx = m >= window ? x - tp.width : x - tp.width / 2;
      tp.paint(canvas, Offset(lx, top + th + 3));
    }
    // Mashina.
    final car = Path()
      ..moveTo(x0 - 2, top + th / 2)
      ..lineTo(x0 - 14, top - 1)
      ..lineTo(x0 - 14, top + th + 1)
      ..close();
    canvas.drawPath(car, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _StripPainter old) => true;
}

/// Hozirgi tezlik: rang — tavsiyaga nisbatan.
class SpeedDial extends StatelessWidget {
  const SpeedDial({super.key, required this.speed, required this.color, this.size = 92});
  final int speed;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF060A10),
        border: Border.all(color: color, width: 5),
        boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 16)],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('$speed',
              style: TextStyle(
                fontSize: size * 0.38,
                fontWeight: FontWeight.w900,
                height: 1.0,
                fontFeatures: const [FontFeature.tabularFigures()],
              )),
          const Text('km/soat', style: TextStyle(fontSize: 11, color: AppColors.muted)),
        ],
      ),
    );
  }
}

/// Kichik ma'lumot yorlig'i.
class InfoChip extends StatelessWidget {
  const InfoChip({super.key, required this.icon, required this.text, this.color});
  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: c),
          const SizedBox(width: 5),
          Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color ?? Colors.white)),
        ],
      ),
    );
  }
}
