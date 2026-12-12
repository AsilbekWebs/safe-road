import 'package:flutter_test/flutter_test.dart';
import 'package:safe_road/core/curve_announcer.dart';
import 'package:safe_road/core/curve_detector.dart';

CurveView view(double start, {int severity = 2, bool left = false, int? advised = 40, double lat = 41.0, bool series = false}) {
  final c = RoadCurve(
    startM: start,
    endM: start + 60,
    apexM: start + 30,
    radius: 60,
    turnDeg: 80,
    left: left,
    severity: severity,
  )..seriesNext = series;
  return CurveView(
    curve: c,
    apexLat: lat,
    apexLon: 69.0,
    advised: advised,
    limitKmh: 55,
    rollsFirst: false,
    surfaceName: 'Quruq asfalt',
  );
}

void main() {
  group('Ovozli xabarlar', () {
    test('60 km/soatda 300 m qolganda aytiladi, bir marta', () {
      final a = CurveAnnouncer();
      expect(a.update(speedKmh: 60, curves: [view(500)]), isEmpty);
      final p = a.update(speedKmh: 60, curves: [view(310)], odometer: 190);
      expect(p, hasLength(1));
      expect(p.first.clips, ['d300', 'turn_r2', 'speed', 'n40']);
      expect(p.first.text, "Uch yuz metrdan keyin o'ngga keskin burilish. Tavsiya etilgan tezlik qirq.");
      expect(a.update(speedKmh: 60, curves: [view(290)], odometer: 210), isEmpty);
      // eng keskin nuqtasi siljigan va ikkiga bo'lingan bo'lsa ham qayta aytilmaydi
      expect(a.update(speedKmh: 60, curves: [view(270), view(300)], odometer: 230), isEmpty);
    });

    test('Tezlik kamaymasa, yaqinlashganda "Tezlikni pasaytiring"', () {
      final a = CurveAnnouncer();
      a.update(speedKmh: 70, curves: [view(480)]);
      expect(a.update(speedKmh: 70, curves: [view(300)], odometer: 180), isEmpty);
      expect(a.update(speedKmh: 70, curves: [view(120)], odometer: 360), isEmpty);
      final p = a.update(speedKmh: 70, curves: [view(95)], odometer: 385);
      expect(p.single.clips, ['slowdown']);
      expect(p.single.critical, isTrue);
      expect(a.update(speedKmh: 70, curves: [view(60)], odometer: 420), isEmpty);
    });

    test('Sekin ketayotganda tezlik aytilmaydi (yumshoq burilish uchun)', () {
      final a = CurveAnnouncer();
      final p = a.update(speedKmh: 30, curves: [view(190, severity: 1, left: true, advised: 70)]);
      expect(p.single.clips, ['d200', 'turn_l1']);
    });

    test('Ketma-ket burilishlar bitta xabar', () {
      final a = CurveAnnouncer();
      final p = a.update(speedKmh: 50, curves: [
        view(280, series: true, advised: 45),
        view(380, lat: 41.01, advised: 35),
      ]);
      expect(p.single.clips, ['d300', 'series', 'speed', 'n35']);
      // ikkinchisi alohida aytilmaydi
      expect(a.update(speedKmh: 50, curves: [view(250, lat: 41.01, advised: 35)], odometer: 130), isEmpty);
      // keyingi, yangi burilish aytiladi
      expect(a.update(speedKmh: 50, curves: [view(290, lat: 41.02)], odometer: 400), hasLength(1));
    });

    test("Joyida turganda gapirmaydi", () {
      expect(CurveAnnouncer().update(speedKmh: 3, curves: [view(50)]), isEmpty);
    });

    test('Sonlar', () {
      expect(numberWords(40), 'qirq');
      expect(numberWords(65), 'oltmish besh');
      expect(numberWords(15), "o'n besh");
      expect(numberWords(100), 'yuz');
      expect(voiceClipTexts['n90'], "to'qson");
    });
  });
}
