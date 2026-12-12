import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/road_graph.dart';
import 'net.dart';

enum RoadDataStatus { idle, loading, ready, offline }

class _Area {
  _Area(this.lat, this.lon, this.radius, this.at);
  final double lat;
  final double lon;
  final double radius;
  final DateTime at;

  Map<String, dynamic> toJson() => {'lat': lat, 'lon': lon, 'r': radius, 'at': at.millisecondsSinceEpoch};

  static _Area? fromJson(Object? o) {
    if (o is! Map) return null;
    final la = o['lat'], lo = o['lon'], r = o['r'], at = o['at'];
    if (la is! num || lo is! num || r is! num || at is! num) return null;
    return _Area(la.toDouble(), lo.toDouble(), r.toDouble(), DateTime.fromMillisecondsSinceEpoch(at.toInt()));
  }
}

List<OsmWay> _parseOverpass(String body) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  final remark = j['remark'];
  final elements = j['elements'] as List? ?? const [];
  if (remark is String && remark.contains('error') && elements.isEmpty) {
    throw Exception(remark);
  }
  final out = <OsmWay>[];
  for (final e in elements) {
    if (e is Map<String, dynamic>) {
      final w = OsmWay.fromOverpass(e);
      if (w != null) out.add(w);
    }
  }
  return out;
}

Map<String, dynamic>? _decodeCache(String s) {
  try {
    return jsonDecode(s) as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
}

/// Oldindagi yo'l geometriyasi: OpenStreetMap (Overpass API, bepul, kalitsiz) dan internet orqali olinadi.
///
/// Mashina atrofidagi 2,5 km radiusdagi yo'llar yuklanadi (harakat yo'nalishida 900 m oldinga
/// surilgan holda), mashina hududning chetiga yaqinlashganda keyingi qism olinadi. Yuklangan yo'llar
/// telefonda saqlanadi: shu yo'ldan qayta yurilganda internet bo'lmasa ham ishlaydi.
class RoadService extends ChangeNotifier {
  static const double fetchRadius = 2500;
  static const double needAround = 1600;
  static const List<String> endpoints = [
    'https://overpass-api.de/api/interpreter',
    'https://overpass.private.coffee/api/interpreter',
    'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
  ];
  static const int raceCount = 3;
  static const String highwayFilter = '^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|'
      'living_street|track|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link)\$';

  final Map<int, OsmWay> _ways = {};
  final List<_Area> _areas = [];
  RoadGraph? graph;
  RoadDataStatus status = RoadDataStatus.idle;
  String? message;
  DateTime? lastFetchAt;
  int fetches = 0;

  bool _loading = false;
  bool _cacheLoaded = false;
  Future<void>? _cacheFuture;
  DateTime _retryAt = DateTime.fromMillisecondsSinceEpoch(0);
  double? _builtLat, _builtLon;
  int _builtWays = -1;
  DateTime _savedAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _endpoint = 0;

  int get wayCount => _ways.length;
  bool get loading => _loading;

  bool covers(double lat, double lon, double margin, {Duration? maxAge}) {
    final now = DateTime.now();
    for (final a in _areas) {
      if (maxAge != null && now.difference(a.at) > maxAge) continue;
      if (haversineM(a.lat, a.lon, lat, lon) + margin <= a.radius) return true;
    }
    return false;
  }

  /// Joriy joy uchun yo'l ma'lumoti borligini ta'minlaydi (kerak bo'lsa internetdan yuklaydi).
  void ensure(double lat, double lon, double? heading) => unawaited(_ensure(lat, lon, heading));

  Future<void> _ensure(double lat, double lon, double? heading) async {
    if (!_cacheLoaded) {
      _cacheFuture ??= _loadCache();
      await _cacheFuture;
    }
    final fresh = covers(lat, lon, needAround, maxAge: const Duration(days: 30));
    if (_ways.isNotEmpty && _needsRebuild(lat, lon)) _rebuild(lat, lon);
    if (fresh) {
      if (status != RoadDataStatus.ready && graph != null) {
        status = RoadDataStatus.ready;
        message = null;
        notifyListeners();
      }
      return;
    }
    if (_loading || DateTime.now().isBefore(_retryAt)) return;
    _loading = true;
    if (graph == null || !covers(lat, lon, 300)) {
      status = RoadDataStatus.loading;
      message = "Yo'l xaritasi yuklanmoqda…";
    }
    notifyListeners();
    var cLat = lat, cLon = lon;
    if (heading != null) {
      const d = 900.0;
      final h = heading * math.pi / 180;
      cLat += d * math.cos(h) / 110540;
      cLon += d * math.sin(h) / (111320 * math.cos(lat * math.pi / 180));
    }
    try {
      final ways = await _fetch(cLat, cLon, fetchRadius);
      for (final w in ways) {
        _ways[w.id] = w;
      }
      _areas.add(_Area(cLat, cLon, fetchRadius, DateTime.now()));
      fetches++;
      lastFetchAt = DateTime.now();
      _trim(lat, lon);
      _rebuild(lat, lon);
      status = RoadDataStatus.ready;
      message = null;
      debugPrint('SR road fetched ${ways.length} ways (total ${_ways.length}) at ${cLat.toStringAsFixed(4)},${cLon.toStringAsFixed(4)}');
      if (DateTime.now().difference(_savedAt) > const Duration(minutes: 2)) unawaited(saveCache());
    } catch (e) {
      debugPrint('SR road fetch error: $e');
      _retryAt = DateTime.now().add(const Duration(seconds: 20));
      if (graph != null && covers(lat, lon, 400)) {
        status = RoadDataStatus.ready;
        message = null;
      } else {
        status = RoadDataStatus.offline;
        message = e is SocketException || e is TimeoutException
            ? "Internet yo'q: yo'l xaritasi yuklanmadi"
            : "Yo'l xaritasi serveri javob bermadi, qayta urinilmoqda";
      }
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<List<OsmWay>> _fetch(double lat, double lon, double radius) async {
    // To'rtburchak (bbox) so'rovi Overpass'da "around" dan ancha tez bajariladi; doira shu kvadrat ichida.
    final dLat = radius / 110540;
    final dLon = radius / (111320 * math.cos(lat * math.pi / 180));
    String f(double v) => v.toStringAsFixed(5);
    final q = '[out:json][timeout:25];'
        'way["highway"~"$highwayFilter"](${f(lat - dLat)},${f(lon - dLon)},${f(lat + dLat)},${f(lon + dLon)});'
        'out geom;';
    // Serverlar ba'zan band bo'ladi (javob 30–40 s yoki 504): uchtasiga birdan so'rov yuboriladi,
    // birinchi kelgan javob olinadi; hammasi xato bersa, qolgani sinaladi.
    final first = [for (var k = 0; k < raceCount; k++) (_endpoint + k) % endpoints.length];
    try {
      return await _race([for (final i in first) _fetchFrom(i, q)]);
    } catch (e) {
      debugPrint('SR road race failed: $e');
    }
    Object? lastErr;
    for (var k = raceCount; k < endpoints.length; k++) {
      try {
        return await _fetchFrom((_endpoint + k) % endpoints.length, q);
      } catch (e) {
        debugPrint('SR road source failed: $e');
        lastErr = e;
      }
    }
    if (lastErr is Exception) throw lastErr;
    throw Exception('$lastErr');
  }

  Future<List<OsmWay>> _fetchFrom(int i, String q) async {
    final res = await Net.post(Uri.parse(endpoints[i]),
        headers: const {'User-Agent': 'SafeRoad/0.4 (uz.saferoad.safe_road; Android)'},
        body: {'data': q},
        timeout: const Duration(seconds: 50));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode} (${endpoints[i]})');
    final body = res.body;
    if (!body.trimLeft().startsWith('{')) {
      final head = body.substring(0, math.min(120, body.length)).replaceAll(RegExp(r'\s+'), ' ');
      throw Exception('JSON emas (${endpoints[i]}): $head');
    }
    final ways = await compute(_parseOverpass, body);
    debugPrint('SR road source ${endpoints[i]}');
    _endpoint = i;
    return ways;
  }

  /// Birinchi muvaffaqiyatli natija; hammasi xato bo'lsa — oxirgi xato.
  static Future<T> _race<T>(List<Future<T>> futures) {
    final c = Completer<T>();
    var failed = 0;
    for (final f in futures) {
      f.then((v) {
        if (!c.isCompleted) c.complete(v);
      }, onError: (Object e) {
        debugPrint('SR road source failed: $e');
        if (++failed == futures.length && !c.isCompleted) c.completeError(e);
      });
    }
    return c.future;
  }

  bool _needsRebuild(double lat, double lon) {
    if (graph == null || _builtWays != _ways.length) return true;
    return haversineM(_builtLat!, _builtLon!, lat, lon) > 1500;
  }

  /// Mashina atrofidagi ~5 km dagi yo'llardan graf quriladi (moslash tez bo'lishi uchun).
  void _rebuild(double lat, double lon) {
    const span = 5000.0;
    final dLat = span / 110540;
    final dLon = span / (111320 * math.cos(lat * math.pi / 180));
    final near = <OsmWay>[];
    for (final w in _ways.values) {
      var inside = false;
      for (var i = 0; i < w.lats.length; i++) {
        if ((w.lats[i] - lat).abs() < dLat && (w.lons[i] - lon).abs() < dLon) {
          inside = true;
          break;
        }
      }
      if (inside) near.add(w);
    }
    graph = RoadGraph(Projection(lat, lon), near);
    _builtLat = lat;
    _builtLon = lon;
    _builtWays = _ways.length;
  }

  void _trim(double lat, double lon) {
    if (_ways.length < 60000) return;
    _ways.removeWhere((_, w) => haversineM(w.lats.first, w.lons.first, lat, lon) > 30000);
    _areas.removeWhere((a) => haversineM(a.lat, a.lon, lat, lon) > 27000);
  }

  Future<File> _cacheFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/roads_v1.json');
  }

  Future<void> _loadCache() async {
    try {
      final f = await _cacheFile();
      if (await f.exists()) {
        final data = await compute(_decodeCache, await f.readAsString());
        if (data != null) {
          for (final a in (data['areas'] as List? ?? const [])) {
            final area = _Area.fromJson(a);
            if (area != null) _areas.add(area);
          }
          for (final w in (data['ways'] as List? ?? const [])) {
            if (w is Map<String, dynamic>) {
              final way = OsmWay.fromCompact(w);
              if (way != null) _ways[way.id] = way;
            }
          }
          debugPrint('SR road cache loaded: ${_ways.length} ways, ${_areas.length} areas');
        }
      }
    } catch (e) {
      debugPrint('SR road cache error: $e');
    } finally {
      _cacheLoaded = true;
    }
  }

  /// Yuklangan yo'llarni telefonga saqlash (safar tugaganda ham chaqiriladi).
  Future<void> saveCache() async {
    if (_ways.isEmpty) return;
    _savedAt = DateTime.now();
    try {
      final data = {
        'v': 1,
        'areas': [for (final a in _areas) a.toJson()],
        'ways': [for (final w in _ways.values) w.toCompact()],
      };
      final s = await compute(jsonEncode, data);
      final f = await _cacheFile();
      await f.writeAsString(s, flush: true);
    } catch (e) {
      debugPrint('SR road cache save error: $e');
    }
  }
}
