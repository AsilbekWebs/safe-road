import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:safe_road/core/road_graph.dart';

final proj = Projection(41.0, 69.0);

/// Metrdagi nuqtalardan OSM yo'li.
OsmWay way(int id, List<int> nodes, List<List<double>> xy, [Map<String, String> tags = const {}]) {
  final lats = [for (final p in xy) proj.latOf(XY(p[0], p[1]))];
  final lons = [for (final p in xy) proj.lonOf(XY(p[0], p[1]))];
  return OsmWay(id, nodes, lats, lons, {'highway': 'primary', ...tags});
}

void main() {
  group("Yo'l grafi", () {
    test('Shimolga ketayotgan mashina yo\'lning davomiga (bir xil raqamli) o\'tadi', () {
      final g = RoadGraph(proj, [
        way(1, [1, 2, 3], [[0, 0], [0, 200], [0, 400]], {'ref': 'A1'}),
        // T-chorraha: A1 shimoli-sharqqa davom etadi, boshqa yo'l g'arbga ketadi
        way(2, [3, 4, 5], [[0, 400], [60, 600], [120, 800]], {'ref': 'A1'}),
        way(3, [3, 6], [[0, 400], [-400, 400]], {'highway': 'residential'}),
      ]);
      final m = g.match(proj.toXY(proj.latOf(const XY(3, 100)), proj.lonOf(const XY(3, 100))), 0);
      expect(m, isNotNull);
      expect(m!.wayId, 1);
      expect(m.dir, 1);
      expect(m.dist, closeTo(3, 0.5));
      final path = g.walk(m, maxLen: 2000);
      expect(path.points.last.x, closeTo(120, 1));
      expect(path.points.last.y, closeTo(800, 1));
      expect(path.length, closeTo(300 + 2 * math.sqrt(60 * 60 + 200 * 200), 1));
    });

    test('Janubga harakat — teskari yo\'nalish', () {
      final g = RoadGraph(proj, [way(1, [1, 2, 3], [[0, 0], [0, 200], [0, 400]])]);
      final m = g.match(const XY(0, 300), 180)!;
      expect(m.dir, -1);
      final path = g.walk(m);
      expect(path.length, closeTo(300, 0.5));
      expect(path.points.last.y, closeTo(0, 0.5));
    });

    test("Bir tomonlama yo'lga teskari yo'nalishda moslanmaydi", () {
      final g = RoadGraph(proj, [
        way(1, [1, 2], [[0, 0], [0, 400]], {'oneway': 'yes'}),
        way(2, [3, 4], [[20, 400], [20, 0]], {'oneway': 'yes'}),
      ]);
      final north = g.match(const XY(8, 200), 0)!;
      expect(north.wayId, 1);
      final south = g.match(const XY(8, 200), 180)!;
      expect(south.wayId, 2);
    });

    test('Ilon izi cho\'qqisida bo\'lingan yo\'l ham davom ettiriladi', () {
      final g = RoadGraph(proj, [
        way(1, [1, 2, 3], [[0, 0], [0, 100], [10, 130]]),
        way(2, [3, 4, 5], [[10, 130], [20, 100], [20, 0]]),
      ]);
      final m = g.match(const XY(0, 20), 0)!;
      final path = g.walk(m);
      expect(path.points.last.y, closeTo(0, 0.5));
      expect(path.points.last.x, closeTo(20, 0.5));
    });

    test('Aylanma harakat oldindan aniqlanadi', () {
      final g = RoadGraph(proj, [
        way(1, [1, 2], [[0, 0], [0, 300]]),
        way(2, [2, 3, 4, 2], [[0, 300], [30, 330], [0, 360], [0, 300]], {'junction': 'roundabout'}),
      ]);
      final m = g.match(const XY(0, 50), 0)!;
      final path = g.walk(m);
      expect(path.roundaboutAtM, closeTo(250, 1));
    });

    test('Ixcham kesh formati', () {
      final w = way(7, [1, 2], [[0, 0], [0, 100]], {'ref': 'A373'});
      final c = OsmWay.fromCompact(w.toCompact())!;
      expect(c.id, 7);
      expect(c.nodes, [1, 2]);
      expect(c.tags['ref'], 'A373');
      expect(c.lats.last, closeTo(w.lats.last, 1e-6));
    });

    test('Overpass javobi', () {
      final w = OsmWay.fromOverpass({
        'type': 'way',
        'id': 5,
        'nodes': [10, 11],
        'geometry': [
          {'lat': 41.0, 'lon': 69.0},
          {'lat': 41.001, 'lon': 69.0},
        ],
        'tags': {'highway': 'trunk', 'surface': 'asphalt'},
      })!;
      expect(w.tags['highway'], 'trunk');
      expect(haversineM(w.lats[0], w.lons[0], w.lats[1], w.lons[1]), closeTo(111, 1));
    });
  });
}
