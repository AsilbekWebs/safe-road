import 'package:flutter_test/flutter_test.dart';
import 'package:safe_road/core/fatigue.dart';
import 'package:safe_road/core/physics.dart';

void main() {
  group('Burilish fizikasi (backend testlari bilan bir xil qiymatlar)', () {
    test("Ho'l asfalt, R = 100 m, yengil avtomobil", () {
      final l = curveLimitsFor(100, vehicleById('car'), surfaceById('wet'));
      expect(l.skidKmh, closeTo(75.6, 0.1));
      expect(l.rollKmh, closeTo(127.2, 0.2));
      expect(l.rollsFirst, isFalse);
      expect(l.advised(), 60);
    });

    test("Yuklangan yuk mashinasi quruq yo'lda avval ag'dariladi", () {
      final l = curveLimitsFor(100, vehicleById('truck'), surfaceById('dry'));
      expect(l.rollsFirst, isTrue);
      expect(l.advised(), 70);
    });

    test("To'xtash yo'li 100 km/soat, quruq", () {
      expect(stoppingDistanceM(100, 0.7), closeTo(84.0, 0.3));
    });

    test('Tavsiya kamida 5 km/soat, cheksizda null', () {
      expect(advisedKmh(4), 5);
      expect(advisedKmh(double.infinity), isNull);
    });
  });

  group('Charchoq', () {
    test('Median va xulosa', () {
      expect(medianOf([300, 320, 310, 900, 305]), 310);
      expect(fatigueLevel(medianMs: 310, kss: 3), FatigueLevel.ok);
      expect(fatigueLevel(medianMs: 420), FatigueLevel.warn);
      expect(fatigueLevel(kss: 8), FatigueLevel.bad);
      expect(fatigueLevel(), FatigueLevel.unknown);
    });
  });
}
