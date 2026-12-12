// Yo'l grafi (OpenStreetMap ma'lumoti): GPS nuqtani yo'lga moslash va harakat yo'nalishida
// oldindagi yo'lni qurish. Faqat dart:math — testlarda va CI probasida ham ishlaydi.
import 'dart:math' as math;

/// Mahalliy tekis koordinata, metr: x — sharqqa, y — shimolga.
class XY {
  const XY(this.x, this.y);
  final double x;
  final double y;

  double dist(XY o) {
    final dx = x - o.x, dy = y - o.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  String toString() => '(${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)})';
}

/// Teng oraliqli proyeksiya: bir necha km hududda xatolik 0,1% dan kam.
class Projection {
  Projection(this.lat0, this.lon0) : kx = 111320.0 * math.cos(lat0 * math.pi / 180);
  final double lat0;
  final double lon0;
  final double kx;
  static const double ky = 110540.0;

  XY toXY(double lat, double lon) => XY((lon - lon0) * kx, (lat - lat0) * ky);
  double latOf(XY p) => lat0 + p.y / ky;
  double lonOf(XY p) => lon0 + p.x / kx;
}

/// Ikki nuqta orasidagi masofa (Yer sferasi bo'yicha), metr.
double haversineM(double la1, double lo1, double la2, double lo2) {
  const r = 6371000.0;
  final p1 = la1 * math.pi / 180, p2 = la2 * math.pi / 180;
  final dp = p2 - p1, dl = (lo2 - lo1) * math.pi / 180;
  final a = math.sin(dp / 2) * math.sin(dp / 2) + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) * math.sin(dl / 2);
  return 2 * r * math.asin(math.min(1.0, math.sqrt(a)));
}

/// [a] dan [b] ga azimut: shimoldan soat mili yo'nalishida, gradus (0..360).
double bearingDeg(XY a, XY b) {
  final d = math.atan2(b.x - a.x, b.y - a.y) * 180 / math.pi;
  return (d + 360) % 360;
}

/// Ikki azimut farqi, −180..180 gradus.
double angleDiff(double a, double b) {
  var d = (a - b) % 360;
  if (d > 180) d -= 360;
  return d;
}

/// Yo'l turi bo'yicha daraja: katta yo'l — katta son.
int highwayRank(String hw) {
  switch (hw.replaceAll('_link', '')) {
    case 'motorway':
      return 8;
    case 'trunk':
      return 7;
    case 'primary':
      return 6;
    case 'secondary':
      return 5;
    case 'tertiary':
      return 4;
    case 'unclassified':
      return 3;
    case 'residential':
    case 'living_street':
      return 2;
    default:
      return 1;
  }
}

/// OpenStreetMap yo'li (Overpass javobidagi "way"): tugunlar, koordinatalar, teglar.
class OsmWay {
  OsmWay(this.id, this.nodes, this.lats, this.lons, this.tags);

  final int id;
  final List<int> nodes;
  final List<double> lats;
  final List<double> lons;
  final Map<String, String> tags;

  /// Overpass `out geom;` javobidagi element.
  static OsmWay? fromOverpass(Map<String, dynamic> e) {
    if (e['type'] != 'way') return null;
    final rawNodes = e['nodes'];
    final geom = e['geometry'];
    if (rawNodes is! List || geom is! List || rawNodes.length != geom.length || rawNodes.length < 2) return null;
    final nodes = <int>[];
    final lats = <double>[];
    final lons = <double>[];
    for (var i = 0; i < geom.length; i++) {
      final g = geom[i];
      final n = rawNodes[i];
      if (g is! Map || n is! num) return null;
      final la = g['lat'], lo = g['lon'];
      if (la is! num || lo is! num) return null;
      nodes.add(n.toInt());
      lats.add(la.toDouble());
      lons.add(lo.toDouble());
    }
    final tags = <String, String>{};
    final t = e['tags'];
    if (t is Map) t.forEach((k, v) => tags['$k'] = '$v');
    final id = e['id'];
    if (id is! num) return null;
    return OsmWay(id.toInt(), nodes, lats, lons, tags);
  }

  /// Telefondagi kesh uchun ixcham ko'rinish.
  Map<String, dynamic> toCompact() => {
        'i': id,
        'n': nodes,
        'g': [
          for (var k = 0; k < nodes.length; k++) ...[
            double.parse(lats[k].toStringAsFixed(6)),
            double.parse(lons[k].toStringAsFixed(6)),
          ]
        ],
        't': tags,
      };

  static OsmWay? fromCompact(Map<String, dynamic> m) {
    try {
      final nodes = (m['n'] as List).map((e) => (e as num).toInt()).toList();
      final g = (m['g'] as List).map((e) => (e as num).toDouble()).toList();
      if (g.length != nodes.length * 2 || nodes.length < 2) return null;
      final lats = [for (var k = 0; k < nodes.length; k++) g[2 * k]];
      final lons = [for (var k = 0; k < nodes.length; k++) g[2 * k + 1]];
      final tags = <String, String>{};
      (m['t'] as Map?)?.forEach((k, v) => tags['$k'] = '$v');
      return OsmWay((m['i'] as num).toInt(), nodes, lats, lons, tags);
    } catch (_) {
      return null;
    }
  }
}

/// Proyeksiyalangan yo'l.
class RoadWay {
  RoadWay(this.osm, this.pts) {
    var x0 = double.infinity, y0 = double.infinity, x1 = -double.infinity, y1 = -double.infinity;
    for (final p in pts) {
      x0 = math.min(x0, p.x);
      y0 = math.min(y0, p.y);
      x1 = math.max(x1, p.x);
      y1 = math.max(y1, p.y);
    }
    minX = x0;
    minY = y0;
    maxX = x1;
    maxY = y1;
  }

  final OsmWay osm;
  final List<XY> pts;
  late final double minX, minY, maxX, maxY;

  int get id => osm.id;
  Map<String, String> get tags => osm.tags;
  String get highway => tags['highway'] ?? '';
  bool get isLink => highway.endsWith('_link');
  bool get isRoundabout => tags['junction'] == 'roundabout' || tags['junction'] == 'circular';
  int get rank => highwayRank(highway);
  String? get ref => tags['ref'];
  String? get name => tags['name:uz'] ?? tags['name'] ?? tags['name:ru'];

  /// 1 — faqat tugunlar tartibida, −1 — teskari, 0 — ikki tomonlama.
  int get oneway {
    final o = tags['oneway'];
    if (o == '-1' || o == 'reverse') return -1;
    if (o == 'yes' || o == 'true' || o == '1') return 1;
    if (o == 'no' || o == 'false' || o == '0') return 0;
    if (isRoundabout || highway == 'motorway') return 1;
    return 0;
  }
}

class NodeRef {
  const NodeRef(this.way, this.pos);
  final int way;
  final int pos;
}

/// GPS nuqtasining yo'ldagi o'rni.
class RoadMatch {
  const RoadMatch({
    required this.way,
    required this.wayId,
    required this.seg,
    required this.t,
    required this.dir,
    required this.dist,
    required this.point,
  });

  /// [RoadGraph.ways] dagi indeks.
  final int way;
  final int wayId;

  /// pts[seg] — pts[seg+1] bo'lagi.
  final int seg;
  final double t;

  /// 1 — tugunlar tartibida harakat, −1 — teskari.
  final int dir;

  /// GPS nuqtadan yo'lgacha, metr.
  final double dist;
  final XY point;
}

/// Oldindagi yo'l: nuqtalar, har bir nuqtaga qaysi yo'l orqali kelingani va masofa.
class RoadPath {
  RoadPath({required this.points, required this.wayAt, required this.cum, this.roundaboutAtM});

  final List<XY> points;
  final List<int> wayAt;
  final List<double> cum;

  /// Oldinda aylanma harakat (halqa) boshlanadigan masofa.
  final double? roundaboutAtM;

  double get length => cum.isEmpty ? 0 : cum.last;

  /// [m] masofadagi yo'l (graf indeksi).
  int wayAtDistance(double m) {
    if (cum.isEmpty) return -1;
    var lo = 0, hi = cum.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (cum[mid] < m) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return wayAt[lo];
  }
}

class RoadGraph {
  RoadGraph(this.proj, Iterable<OsmWay> raw) {
    for (final w in raw) {
      final pts = [for (var i = 0; i < w.nodes.length; i++) proj.toXY(w.lats[i], w.lons[i])];
      ways.add(RoadWay(w, pts));
    }
    for (var wi = 0; wi < ways.length; wi++) {
      final nodes = ways[wi].osm.nodes;
      for (var p = 0; p < nodes.length; p++) {
        (nodeIndex[nodes[p]] ??= <NodeRef>[]).add(NodeRef(wi, p));
      }
    }
  }

  final Projection proj;
  final List<RoadWay> ways = [];
  final Map<int, List<NodeRef>> nodeIndex = {};

  /// GPS nuqtani eng mos yo'lga moslaydi. [heading] — harakat azimuti (ma'lum bo'lsa).
  /// [preferWayId]/[preferDir] — oldingi moslash (yo'l "sakramasligi" uchun).
  RoadMatch? match(XY p, double? heading, {int? preferWayId, int? preferDir, double maxDist = 35}) {
    RoadMatch? best;
    var bestCost = double.infinity;
    for (var wi = 0; wi < ways.length; wi++) {
      final w = ways[wi];
      if (p.x < w.minX - maxDist || p.x > w.maxX + maxDist || p.y < w.minY - maxDist || p.y > w.maxY + maxDist) {
        continue;
      }
      final pts = w.pts;
      final ow = w.oneway;
      for (var s = 0; s < pts.length - 1; s++) {
        final a = pts[s], b = pts[s + 1];
        final abx = b.x - a.x, aby = b.y - a.y;
        final l2 = abx * abx + aby * aby;
        if (l2 < 1e-6) continue;
        var t = ((p.x - a.x) * abx + (p.y - a.y) * aby) / l2;
        if (t < 0) t = 0;
        if (t > 1) t = 1;
        final q = XY(a.x + abx * t, a.y + aby * t);
        final d = q.dist(p);
        if (d > maxDist) continue;
        final segBearing = bearingDeg(a, b);
        for (final dir in const [1, -1]) {
          if (dir == 1 && ow == -1) continue;
          if (dir == -1 && ow == 1) continue;
          var cost = d;
          if (heading != null) {
            final bd = dir == 1 ? segBearing : (segBearing + 180) % 360;
            final diff = angleDiff(heading, bd).abs();
            if (diff > 70) continue;
            cost += diff * 0.4;
          } else if (w.id == preferWayId && preferDir != null && dir != preferDir) {
            cost += 30;
          } else if (dir == -1) {
            cost += 0.5;
          }
          if (w.id == preferWayId) cost -= 6;
          if (cost < bestCost) {
            bestCost = cost;
            best = RoadMatch(way: wi, wayId: w.id, seg: s, t: t, dir: dir, dist: d, point: q);
          }
        }
      }
    }
    return best;
  }

  /// Moslangan joydan harakat yo'nalishida [maxLen] metr oldinga yo'l.
  /// Yo'l tugaganda davomi tanlanadi: o'sha raqam/nomdagi, burilishi eng kichik yo'l.
  RoadPath walk(RoadMatch m, {double maxLen = 2000}) {
    final pts = <XY>[m.point];
    final wayAt = <int>[m.way];
    final cum = <double>[0];
    double? roundaboutAt;
    var wi = m.way;
    var dir = m.dir;
    var idx = dir == 1 ? m.seg + 1 : m.seg;
    final visited = <int>{wi * 2 + (dir == 1 ? 1 : 0)};
    final startOnRoundabout = ways[wi].isRoundabout;
    var guard = 0;
    while (guard++ < 400) {
      final w = ways[wi];
      while (idx >= 0 && idx < w.pts.length) {
        final q = w.pts[idx];
        final d = q.dist(pts.last);
        if (d > 0.01) {
          pts.add(q);
          wayAt.add(wi);
          cum.add(cum.last + d);
          if (cum.last >= maxLen) {
            return RoadPath(points: pts, wayAt: wayAt, cum: cum, roundaboutAtM: roundaboutAt);
          }
        }
        idx += dir;
      }
      final endPos = dir == 1 ? w.pts.length - 1 : 0;
      final node = w.osm.nodes[endPos];
      final next = _chooseNext(node, wi, _bearingBack(pts, cum, 20), w);
      if (next == null) break;
      final key = next.way * 2 + (next.dir == 1 ? 1 : 0);
      if (!visited.add(key)) break;
      if (ways[next.way].isRoundabout && !startOnRoundabout) {
        roundaboutAt = cum.last;
        break;
      }
      wi = next.way;
      dir = next.dir;
      idx = next.pos + next.dir;
    }
    return RoadPath(points: pts, wayAt: wayAt, cum: cum, roundaboutAtM: roundaboutAt);
  }

  _Next? _chooseNext(int node, int fromWay, double inBearing, RoadWay from) {
    final refs = nodeIndex[node];
    if (refs == null) return null;
    final others = refs.where((r) => r.way != fromWay).toList();
    if (others.isEmpty) return null;
    // Tugunda faqat bitta davom bo'lsa, u keskin burilish bo'lsa ham (masalan, ilon izi) olinadi.
    final distinctWays = others.map((r) => r.way).toSet().length;
    _Next? best;
    var bestScore = double.infinity;
    for (final r in others) {
      final w = ways[r.way];
      final ow = w.oneway;
      for (final dir in const [1, -1]) {
        if (dir == 1 && (r.pos >= w.pts.length - 1 || ow == -1)) continue;
        if (dir == -1 && (r.pos <= 0 || ow == 1)) continue;
        final outB = _bearingForward(w, r.pos, dir, 20);
        final turn = angleDiff(outB, inBearing).abs();
        final sameRef = (from.ref ?? '').isNotEmpty && w.ref == from.ref;
        final sameName = (from.name ?? '').isNotEmpty && w.name == from.name;
        final maxTurn = (distinctWays == 1 && others.length <= 2) || sameRef || sameName ? 178.0 : 125.0;
        if (turn > maxTurn) continue;
        var score = turn;
        if (sameRef) score -= 35;
        if (sameName) score -= 25;
        score += (from.rank - w.rank).abs() * 6;
        if (w.isLink && !from.isLink) score += 25;
        if (score < bestScore) {
          bestScore = score;
          best = _Next(r.way, r.pos, dir);
        }
      }
    }
    return best;
  }

  /// Yo'lning oxirgi ~[len] metri azimuti.
  static double _bearingBack(List<XY> pts, List<double> cum, double len) {
    final last = pts.length - 1;
    var i = last;
    while (i > 0 && cum[last] - cum[i] < len) {
      i--;
    }
    if (i == last) return 0;
    return bearingDeg(pts[i], pts[last]);
  }

  /// [pos] tugundan [dir] yo'nalishda ~[len] metr azimuti.
  static double _bearingForward(RoadWay w, int pos, int dir, double len) {
    final a = w.pts[pos];
    var i = pos + dir;
    var b = w.pts[i];
    while (a.dist(b) < len) {
      final j = i + dir;
      if (j < 0 || j >= w.pts.length) break;
      i = j;
      b = w.pts[i];
    }
    return bearingDeg(a, b);
  }
}

class _Next {
  const _Next(this.way, this.pos, this.dir);
  final int way;
  final int pos;
  final int dir;
}
