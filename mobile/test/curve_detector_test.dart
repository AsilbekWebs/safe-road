import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:safe_road/core/curve_detector.dart';
import 'package:safe_road/core/road_graph.dart';

/// To'g'ri bo'laklar va yoylardan yo'l: ('s', uzunlik) yoki ('a', R, burchak, chapga).
List<XY> road(List<List<Object>> segs) {
  var x = 0.0, y = 0.0, hd = math.pi / 2;
  final pts = <XY>[const XY(0, 0)];
  for (final s in segs) {
    if (s[0] == 's') {
      final len = (s[1] as num).toDouble();
      final n = math.max(1, len ~/ 10);
      for (var k = 0; k < n; k++) {
        x += math.cos(hd) * len / n;
        y += math.sin(hd) * len / n;
        pts.add(XY(x, y));
      }
    } else {
      final r = (s[1] as num).toDouble(), deg = (s[2] as num).toDouble(), left = s[3] as bool;
      final rad = deg * math.pi / 180;
      final n = math.max(2, (rad * r / 8).round());
      for (var k = 0; k < n; k++) {
        hd += (rad / n) * (left ? 1 : -1);
        x += math.cos(hd) * rad * r / n;
        y += math.sin(hd) * rad * r / n;
        pts.add(XY(x, y));
      }
    }
  }
  return pts;
}

void main() {
  group('Burilishlarni aniqlash', () {
    test("To'g'ri yo'lda burilish yo'q", () {
      expect(CurveDetector.detect(road([['s', 1500]])), isEmpty);
    });

    test('R=60 m, 90° o\'ngga, 300 m dan keyin', () {
      final c = CurveDetector.detect(road([['s', 300], ['a', 60, 90, false], ['s', 300]]));
      expect(c, hasLength(1));
      expect(c.first.left, isFalse);
      expect(c.first.radius, inInclusiveRange(52, 66));
      expect(c.first.turnDeg, closeTo(90, 4));
      expect(c.first.startM, inInclusiveRange(275, 315));
      expect(c.first.severity, 2);
    });

    test('R=150 m chapga — oddiy burilish', () {
      final c = CurveDetector.detect(road([['s', 200], ['a', 150, 60, true], ['s', 300]]));
      expect(c, hasLength(1));
      expect(c.first.left, isTrue);
      expect(c.first.radius, inInclusiveRange(135, 165));
      expect(c.first.severity, 1);
    });

    test('Juda yumshoq (R=500 m) burilish hisobga olinmaydi', () {
      expect(CurveDetector.detect(road([['s', 200], ['a', 500, 30, true], ['s', 300]])), isEmpty);
    });

    test('S-shakl: ikki burilish ketma-ket', () {
      final c = CurveDetector.detect(road([['s', 200], ['a', 50, 70, true], ['s', 20], ['a', 50, 70, false], ['s', 300]]));
      expect(c, hasLength(2));
      expect(c[0].left, isTrue);
      expect(c[1].left, isFalse);
      expect(c[0].seriesNext, isTrue);
      expect(c[1].seriesPrev, isTrue);
    });

    test('Ilon izi (R=20 m, 170°) — juda keskin', () {
      final c = CurveDetector.detect(road([['s', 200], ['a', 20, 170, true], ['s', 300]]));
      expect(c, hasLength(1));
      expect(c.first.severity, 3);
      expect(c.first.radius, lessThan(30));
    });

    test('Bitta tugunda 90° burilish (chorraha burchagi)', () {
      final c = CurveDetector.detect([const XY(0, 0), const XY(0, 300), const XY(300, 300)]);
      expect(c, hasLength(1));
      expect(c.first.left, isFalse);
      expect(c.first.severity, 3);
    });

    test('Qayta nuqtalash: 5 m oraliq', () {
      final q = CurveDetector.resample([const XY(0, 0), const XY(0, 12), const XY(13, 12)]);
      for (var i = 1; i < q.length; i++) {
        expect(q[i].dist(q[i - 1]), lessThanOrEqualTo(5.0001));
      }
      expect(q.length, 6);
    });
  });
}
