import 'package:flutter_test/flutter_test.dart';
import 'package:safe_road/core/road_info.dart';

void main() {
  test('Qoplama turi', () {
    expect(surfaceKindOf({'highway': 'primary'}), SurfaceKind.paved);
    expect(surfaceKindOf({'highway': 'tertiary', 'surface': 'gravel'}), SurfaceKind.gravel);
    expect(surfaceKindOf({'highway': 'track'}), SurfaceKind.dirt);
    expect(surfaceKindOf({'highway': 'residential'}), SurfaceKind.unknown);
  });

  test('Tezlik cheklovi', () {
    expect(parseMaxSpeed('70'), 70);
    expect(parseMaxSpeed('90 km/h'), 90);
    expect(parseMaxSpeed('RU:urban'), isNull);
    expect(parseMaxSpeed(null), isNull);
  });

  test("Shag'al yo'lda ishqalanish kamroq", () {
    expect(effectiveSurface(SurfaceKind.paved, 'dry').mu, 0.70);
    expect(effectiveSurface(SurfaceKind.gravel, 'dry').mu, 0.50);
    expect(effectiveSurface(SurfaceKind.dirt, 'wet').mu, 0.30);
    expect(effectiveSurface(SurfaceKind.paved, 'ice').mu, 0.10);
  });
}
