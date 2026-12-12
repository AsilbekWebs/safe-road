// CI uchun: real yo'lda (Qamchiq dovoni, A373) burilish aniqlagichni tekshirish.
// 1) OSRM'dan Angren → Pop marshruti olinadi; 2) eng ko'p keskin burilishli 4 km tanlanadi;
// 3) Overpass'dan yo'llar yuklanib, ilovadagidek moslash + oldinga yurish + aniqlash bajariladi;
// 4) natija marshrut geometriyasining o'zidan topilgan burilishlar bilan solishtiriladi.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:safe_road/core/curve_detector.dart';
import 'package:safe_road/core/road_graph.dart';

Future<String> _send(Future<HttpClientRequest> Function(HttpClient) open, [String? body]) async {
  final c = HttpClient()..userAgent = 'SafeRoad-CI/0.4 (github.com/AsilbekWebs/safe-road)';
  c.connectionTimeout = const Duration(seconds: 30);
  try {
    final req = await open(c);
    if (body != null) {
      req.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
      req.write(body);
    }
    final res = await req.close().timeout(const Duration(seconds: 90));
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}: ${text.substring(0, math.min(300, text.length))}');
    }
    return text;
  } finally {
    c.close(force: true);
  }
}

String fmt(List<RoadCurve> cs, {double upTo = 2000}) => cs
    .where((c) => c.startM <= upTo)
    .map((c) => '[${c.startM.round()}-${c.endM.round()} R${c.radius.round()} ${c.turnDeg.round()}° '
        '${c.left ? 'L' : 'R'} s${c.severity}${c.seriesNext ? ' ~' : ''}]')
    .join(' ');

Future<void> main() async {
  const osrm = 'https://router.project-osrm.org/route/v1/driving/70.1436,41.0162;71.1066,40.8747'
      '?overview=full&geometries=geojson';
  final j = jsonDecode(await _send((c) => c.getUrl(Uri.parse(osrm)))) as Map<String, dynamic>;
  final coords = ((j['routes'] as List).first['geometry']['coordinates'] as List)
      .map((c) => [((c as List)[1] as num).toDouble(), (c[0] as num).toDouble()])
      .toList();
  stdout.writeln('OSRM: ${coords.length} nuqta');
  final proj = Projection(coords.first[0], coords.first[1]);
  final route = [for (final c in coords) proj.toXY(c[0], c[1])];
  final q = CurveDetector.resample(route);
  final all = CurveDetector.detectResampled(q);
  stdout.writeln('Marshrut ${(q.length * 5 / 1000).toStringAsFixed(1)} km, burilishlar: ${all.length}, '
      'keskin (s>=2): ${all.where((c) => c.severity >= 2).length}');

  // Eng ko'p keskin burilishli 4 km.
  var bestStart = 0.0, bestCount = -1;
  for (var s = 0.0; s < q.length * 5 - 4000; s += 250) {
    final n = all.where((c) => c.startM >= s && c.startM < s + 4000 && c.severity >= 2).length;
    if (n > bestCount) {
      bestCount = n;
      bestStart = s;
    }
  }
  stdout.writeln('Tanlangan oyna: ${bestStart.round()} m dan, keskin burilishlar: $bestCount');
  XY at(double m) => q[(m / 5).round().clamp(0, q.length - 1)];
  final mid = at(bestStart + 2000);
  final midLat = proj.latOf(mid), midLon = proj.lonOf(mid);

  const endpoints = [
    'https://overpass-api.de/api/interpreter',
    'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
    'https://overpass.private.coffee/api/interpreter',
  ];
  const filter = '^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|track|'
      'motorway_link|trunk_link|primary_link|secondary_link|tertiary_link)\$';
  final dLat = 4000 / 110540, dLon = 4000 / (111320 * math.cos(midLat * math.pi / 180));
  String f(double v) => v.toStringAsFixed(5);
  final query = '[out:json][timeout:60];way["highway"~"$filter"]'
      '(${f(midLat - dLat)},${f(midLon - dLon)},${f(midLat + dLat)},${f(midLon + dLon)});out geom;';
  String? body;
  for (final e in endpoints) {
    try {
      final t0 = DateTime.now();
      body = await _send((c) => c.postUrl(Uri.parse(e)), 'data=${Uri.encodeQueryComponent(query)}');
      stdout.writeln('Overpass: $e, ${(body.length / 1024).round()} KB, ${DateTime.now().difference(t0).inMilliseconds} ms');
      break;
    } catch (err) {
      stdout.writeln('Overpass xato ($e): $err');
    }
  }
  if (body == null) {
    stdout.writeln('Overpass ishlamadi');
    exit(0);
  }
  final ways = <OsmWay>[];
  for (final e in (jsonDecode(body) as Map<String, dynamic>)['elements'] as List) {
    final w = OsmWay.fromOverpass(e as Map<String, dynamic>);
    if (w != null) ways.add(w);
  }
  final g = RoadGraph(Projection(midLat, midLon), ways);
  stdout.writeln("Graf: ${g.ways.length} yo'l, ${g.nodeIndex.length} tugun");

  for (var k = 0; k <= 6; k++) {
    final s = bestStart + k * 500;
    final p = at(s), p2 = at(s + 15);
    final lat = proj.latOf(p), lon = proj.lonOf(p);
    final heading = bearingDeg(p, p2);
    final t0 = DateTime.now();
    final m = g.match(g.proj.toXY(lat, lon), heading, maxDist: 40);
    stdout.writeln('\n== ${k + 1}) s=${s.round()} m  ${lat.toStringAsFixed(5)},${lon.toStringAsFixed(5)}  azimut ${heading.round()}°');
    if (m == null) {
      stdout.writeln('  moslanmadi');
      continue;
    }
    final path = g.walk(m, maxLen: 2000);
    final cs = CurveDetector.detect(path.points);
    final ms = DateTime.now().difference(t0).inMilliseconds;
    final w = g.ways[m.way];
    stdout.writeln('  yo\'l: ${w.tags['ref'] ?? ''} ${w.name ?? ''} (${w.highway}) masofa ${m.dist.toStringAsFixed(1)} m, '
        'dir ${m.dir}, oldinda ${path.length.round()} m, ${ms} ms');
    stdout.writeln('  OSM yurish : ${fmt(cs)}');
    final ref = CurveDetector.detectResampled(q.sublist((s / 5).round(), math.min(q.length, (s / 5).round() + 401)));
    stdout.writeln('  OSRM chizig\'i: ${fmt(ref)}');
  }
}
