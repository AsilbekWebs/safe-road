import 'package:flutter_test/flutter_test.dart';
import 'package:safe_road/nav/guide.dart';
import 'package:safe_road/nav/models.dart';

/// Shimolga 1 km, keyin sharqqa 500 m (o'ngga burilish).
RouteOption lRoute() {
  const lat0 = 41.30, lon0 = 69.25;
  final pts = <GeoPoint>[];
  for (var i = 0; i <= 10; i++) {
    pts.add(GeoPoint(lat0 + i * 100 / 110540, lon0));
  }
  final k = 111320 * 0.7513; // cos(41.3°)
  for (var i = 1; i <= 5; i++) {
    pts.add(GeoPoint(lat0 + 1000 / 110540, lon0 + i * 100 / k));
  }
  return RouteOption(
    points: pts,
    distanceM: 1500,
    timeS: 180,
    maneuvers: const [
      Maneuver(pointIndex: 10, action: 'right', text: "O'ngga"),
      Maneuver(pointIndex: 15, action: 'finish', text: 'Manzil'),
    ],
    speedLimits: List<double?>.filled(15, 60),
  );
}

void main() {
  test('boshida: qolgan masofa ~1500 m, keyingi manevr — 1000 m dan keyin o\'ngga', () {
    final g = NavigationGuide(lRoute());
    final s = g.update(const GeoPoint(41.30, 69.25));
    expect(s.remainingM, closeTo(1500, 15));
    expect(s.next!.action, 'right');
    expect(s.nextDistanceM, closeTo(1000, 15));
    expect(s.speedLimitKmh, 60);
    expect(s.offRoute, isFalse);
  });

  test("yarim yo'lda va burilishdan keyin", () {
    final g = NavigationGuide(lRoute());
    final s1 = g.update(const GeoPoint(41.30 + 700 / 110540, 69.2501));
    expect(s1.nextDistanceM, closeTo(300, 20));
    final s2 = g.update(const GeoPoint(41.30 + 1000 / 110540, 69.25 + 200 / (111320 * 0.7513)));
    expect(s2.next!.action, 'finish');
    expect(s2.remainingM, closeTo(300, 20));
  });

  test('marshrutdan chiqish uch marta ketma-ket aniqlanganda', () {
    final g = NavigationGuide(lRoute());
    g.update(const GeoPoint(41.30, 69.25));
    final far = const GeoPoint(41.30 + 500 / 110540, 69.25 + 300 / (111320 * 0.7513));
    expect(g.update(far).offRoute, isFalse);
    expect(g.update(far).offRoute, isFalse);
    expect(g.update(far).offRoute, isTrue);
  });

  test('manzilga yetish', () {
    final g = NavigationGuide(lRoute());
    final s = g.update(const GeoPoint(41.30 + 1000 / 110540, 69.25 + 490 / (111320 * 0.7513)));
    expect(s.arrived, isTrue);
  });

  test("ibora: 300 m dan keyin o'ngga buriling", () {
    expect(maneuverPhrase(const Maneuver(pointIndex: 1, action: 'right', text: ''), 296),
        "300 m dan keyin o'ngga buriling");
  });
}
