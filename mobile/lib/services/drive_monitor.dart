import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../core/curve_announcer.dart';
import '../core/curve_detector.dart';
import '../core/geo.dart';
import '../core/physics.dart';
import '../core/road_graph.dart';
import '../core/road_info.dart';
import '../core/speed_filter.dart';
import '../data/avatars.dart';
import '../data/local_store.dart';
import '../data/models.dart';
import 'alert_player.dart';
import 'elevation_service.dart';
import 'road_service.dart';
import 'weather_service.dart';

enum AlertLevel { info, warn, danger }

/// Oldindagi yo'l: burilishlar, yo'l turi va qoplamasi (xaritada va kartada ko'rsatiladi).
class AheadState {
  AheadState({
    required this.pts,
    required this.path,
    required this.curves,
    required this.length,
    required this.roadTitle,
    required this.roadType,
    required this.surfaceKind,
    required this.surfaceLabel,
    required this.maxSpeed,
    required this.lanes,
    required this.roundaboutAtM,
    required this.bridgeAtM,
    required this.unpavedAtM,
    required this.unpavedKind,
    required this.unpavedLat,
    required this.unpavedLon,
    required this.proj,
  });

  /// Har 5 m dagi nuqtalar (mahalliy metr koordinatada), 0 — mashina.
  final List<XY> pts;

  /// Xaritadagi chiziq uchun.
  final List<LatLng> path;
  final List<CurveView> curves;
  final double length;
  final String roadTitle;
  final String roadType;
  final SurfaceKind surfaceKind;
  final String surfaceLabel;
  final int? maxSpeed;
  final int? lanes;
  final double? roundaboutAtM;
  final double? bridgeAtM;
  final double? unpavedAtM;
  final SurfaceKind? unpavedKind;
  final double? unpavedLat;
  final double? unpavedLon;
  final Projection proj;

  LatLng latLngAt(double m) {
    if (pts.isEmpty) return const LatLng(0, 0);
    final i = (m / CurveDetector.step).round().clamp(0, pts.length - 1);
    return LatLng(proj.latOf(pts[i]), proj.lonOf(pts[i]));
  }

  List<LatLng> slice(double fromM, double toM) {
    if (pts.isEmpty) return const [];
    final a = (fromM / CurveDetector.step).floor().clamp(0, pts.length - 1);
    final b = (toM / CurveDetector.step).ceil().clamp(0, pts.length - 1);
    return [for (var i = a; i <= b; i++) LatLng(proj.latOf(pts[i]), proj.lonOf(pts[i]))];
  }
}

/// Haydash paytidagi asosiy mantiq:
/// 1) internetdan (OpenStreetMap) olingan yo'l geometriyasi bo'yicha oldindagi 2 km dagi burilishlar
///    topiladi, har biri uchun xavfsiz tezlik hisoblanadi va oldindan ovoz bilan aytiladi;
/// 2) yo'l turi, qoplamasi, aylanma harakat, pastlik oldindan aytiladi;
/// 3) yo'l ma'lumoti bo'lmasa ham GPS izidan joriy burilish radiusi kuzatiladi;
/// 4) hodisalar va haydash bahosi safar yakunida ko'rsatiladi.
class DriveMonitor extends ChangeNotifier {
  DriveMonitor({required this.store, required this.alerts, required this.weather, required this.road});

  final LocalStore store;
  final AlertPlayer alerts;
  final WeatherService weather;
  final RoadService road;
  final ElevationService _elevation = ElevationService();

  StreamSubscription<Position>? _sub;
  StreamSubscription<Position>? _preview;

  final CurvatureEstimator _curvature = CurvatureEstimator();
  final SpeedFilter _speed = SpeedFilter();
  final CurveAnnouncer _announcer = CurveAnnouncer();
  final Map<String, DateTime> _cooldown = {};
  final Set<String> _eventSaid = {};

  /// Yurilgan masofa (safar va oldindan ko'rish rejimida ham), metr: oldindagi burilishlar va
  /// hodisalar yo'l bo'ylab shu o'lchov bilan taniladi.
  double _odo = 0;
  final List<_Mark> _marks = [];

  Position? _headingFrom;
  double? _heading;
  RoadMatch? _match;
  int _lost = 0;

  bool running = false;
  String? error;
  Position? position;
  double speedKmh = 0;
  double? gpsAccuracy;
  double? traceRadius;

  AheadState? ahead;
  CurveView? nextCurve;
  CurveView? currentCurve;
  GradeInfo? grade;
  double? _gradeAtTrip;
  Position? _gradeFrom;
  bool _gradeLoading = false;
  DateTime _gradeRetry = DateTime.fromMillisecondsSinceEpoch(0);

  AlertLevel level = AlertLevel.info;
  String title = '';
  String subtitle = '';

  DateTime? startedAt;
  double distanceM = 0;
  double maxSpeedKmh = 0;
  int warnings = 0;
  int dangerous = 0;
  int score = 100;
  int curvesPassed = 0;
  final List<TripEventData> events = [];
  String? _weatherWarned;
  DateTime _lastSlowVoice = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastLog = DateTime.fromMillisecondsSinceEpoch(0);

  double? get heading => _heading;
  CarAvatar get avatar => avatarById(store.avatarId);
  Vehicle get vehicle => vehicleById(avatar.vehicle);
  String get weatherSurfaceId => weather.current?.surfaceId ?? 'dry';
  Surface get surface => effectiveSurface(ahead?.surfaceKind ?? SurfaceKind.paved, weatherSurfaceId);
  Duration get elapsed => startedAt == null ? Duration.zero : DateTime.now().difference(startedAt!);

  Future<bool> _ensurePermission() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        error = "Telefonda joylashuv (GPS) o'chirilgan. Uni yoqing.";
        return false;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        error = 'Joylashuvga ruxsat berilmadi. Telefon sozlamalarida Safe Road uchun joylashuvga ruxsat bering.';
        return false;
      }
    } catch (e) {
      error = 'GPS xatosi: $e';
      return false;
    }
    error = null;
    return true;
  }

  /// Ilova ochilganda: xaritada turgan joy va oldindagi yo'l (safar boshlanmagan bo'lsa ham, ovozsiz).
  Future<void> showLocation() async {
    if (running || _preview != null) return;
    if (!await _ensurePermission()) {
      notifyListeners();
      return;
    }
    if (position == null) {
      try {
        position = await Geolocator.getLastKnownPosition();
        final p = position;
        if (p != null) road.ensure(p.latitude, p.longitude, null);
      } catch (_) {}
      notifyListeners();
    }
    if (running || _preview != null) return;
    _preview = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 0),
    ).listen((p) => _onFix(p, trip: false), onError: (Object e) {
      error = 'GPS xatosi: $e';
      notifyListeners();
    });
  }

  Future<bool> start() async {
    if (!await _ensurePermission()) {
      notifyListeners();
      return false;
    }
    await _preview?.cancel();
    _preview = null;
    _resetTrip();
    running = true;
    startedAt = DateTime.now();
    // Androidda kuzatuv "foreground service": ekran o'chsa yoki boshqa ilova ochilsa ham ishlaydi.
    final LocationSettings settings = defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            distanceFilter: 0,
            intervalDuration: const Duration(seconds: 1),
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'Safe Road ishlayapti',
              notificationText: 'Oldindagi burilishlar kuzatilmoqda',
              notificationChannelName: 'Haydash rejimi',
              enableWakeLock: true,
              setOngoing: true,
            ),
          )
        : const LocationSettings(accuracy: LocationAccuracy.bestForNavigation, distanceFilter: 0);
    _sub = Geolocator.getPositionStream(locationSettings: settings).listen((p) => _onFix(p, trip: true),
        onError: (Object e) {
      error = 'GPS xatosi: $e';
      notifyListeners();
    });
    notifyListeners();
    return true;
  }

  Future<TripSummary?> stop() async {
    await _sub?.cancel();
    _sub = null;
    if (!running) return null;
    running = false;
    final end = DateTime.now();
    final summary = TripSummary(
      vehicleType: vehicle.id,
      roadCondition: weatherSurfaceId,
      startedAt: startedAt ?? end,
      endedAt: end,
      distanceM: distanceM,
      maxSpeedKmh: maxSpeedKmh,
      score: score,
      warnings: warnings,
      dangerousEvents: dangerous,
      events: List.of(events),
    );
    level = AlertLevel.info;
    notifyListeners();
    unawaited(road.saveCache());
    unawaited(showLocation());
    return summary;
  }

  void refresh() {
    final p = position;
    if (p != null) _analyzeRoad(p, speedKmh / 3.6);
    notifyListeners();
  }

  void addEvent(String kind, String message) {
    final p = position;
    events.add(TripEventData(
      kind: kind,
      message: message,
      happenedAt: DateTime.now(),
      speedKmh: speedKmh,
      latitude: p == null ? null : _round6(p.latitude),
      longitude: p == null ? null : _round6(p.longitude),
    ));
  }

  void _resetTrip() {
    distanceM = 0;
    maxSpeedKmh = 0;
    warnings = 0;
    dangerous = 0;
    score = 100;
    curvesPassed = 0;
    events.clear();
    _curvature.reset();
    _cooldown.clear();
    _announcer.reset();
    _eventSaid.clear();
    _marks.clear();
    _weatherWarned = null;
    level = AlertLevel.info;
  }

  void _onFix(Position p, {required bool trip}) {
    final prev = position;
    position = p;
    weather.update(p.latitude, p.longitude);
    gpsAccuracy = p.accuracy;
    final v = _speedOf(p);
    speedKmh = v * 3.6;
    if (prev != null && v > 1.0) {
      _odo += Geolocator.distanceBetween(prev.latitude, prev.longitude, p.latitude, p.longitude);
    }
    if (trip) {
      if (speedKmh > maxSpeedKmh) maxSpeedKmh = speedKmh;
      if (prev != null && v > 1.0) {
        distanceM += Geolocator.distanceBetween(prev.latitude, prev.longitude, p.latitude, p.longitude);
      }
    }
    // Joyida turganda GPS "sakrashi" burilish deb hisoblanmasligi uchun.
    if (v > 2.0 && p.accuracy <= 20) _curvature.add(p.latitude, p.longitude);
    traceRadius = _curvature.radius();
    _updateHeading(p, v);
    road.ensure(p.latitude, p.longitude, _heading);
    _analyzeRoad(p, v);
    _maybeGrade();
    _evaluate(p, trip);
    final now = DateTime.now();
    if (now.difference(_lastLog) >= const Duration(seconds: 1)) {
      _lastLog = now;
      final n = nextCurve;
      debugPrint('SR pos ${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)} '
          'v=${speedKmh.round()} h=${_heading?.round()} acc=${p.accuracy.round()} '
          'road=${road.status.name}/${road.graph?.ways.length ?? 0} match=${_match?.wayId ?? '-'} '
          'd=${_match?.dist.round() ?? '-'} curves=${ahead?.curves.length ?? 0} '
          'next=${n == null ? '-' : '${curveTitle(n.curve)} s=${n.startM.round()} R=${n.curve.radius.round()} '
              '${n.curve.turnDeg.round()}° adv=${n.advised}'}');
    }
    notifyListeners();
  }

  // ---- Oldindagi yo'l ----

  void _analyzeRoad(Position p, double v) {
    final g = road.graph;
    if (g == null) {
      ahead = null;
      return;
    }
    final xy = g.proj.toXY(p.latitude, p.longitude);
    final h = v > 2.0 ? _heading : null;
    final maxD = math.min(60.0, math.max(25.0, p.accuracy * 1.5));
    final m = g.match(xy, h, preferWayId: _match?.wayId, preferDir: _match?.dir, maxDist: maxD);
    if (m == null) {
      if (++_lost > 3) {
        _match = null;
        ahead = null;
      }
      return;
    }
    _lost = 0;
    _match = m;
    final path = g.walk(m, maxLen: 2000);
    final q = CurveDetector.resample(path.points);
    final curves = CurveDetector.detectResampled(q);
    final w = g.ways[m.way];
    final wid = weatherSurfaceId;
    final veh = vehicle;
    final views = <CurveView>[];
    for (final c in curves) {
      final wi = path.wayAtDistance(c.apexM);
      final tags = wi >= 0 ? g.ways[wi].tags : w.tags;
      final surf = effectiveSurface(surfaceKindOf(tags), wid);
      final lim = curveLimitsFor(c.radius, veh, surf);
      var adv = lim.advised();
      // Tavsiya hech qachon yo'ldagi cheklovdan (bo'lmasa 100 km/soat) yuqori bo'lmaydi.
      final legal = parseMaxSpeed(tags['maxspeed']) ?? 100;
      if (adv != null) adv = math.min(adv, legal);
      final ai = (c.apexM / CurveDetector.step).round().clamp(0, q.length - 1);
      views.add(CurveView(
        curve: c,
        apexLat: g.proj.latOf(q[ai]),
        apexLon: g.proj.lonOf(q[ai]),
        advised: adv,
        limitKmh: lim.limitKmh,
        rollsFirst: lim.rollsFirst,
        surfaceName: surf.name,
      ));
    }

    // Oldinda: ko'prik, asfaltsiz yo'l (600 m gacha).
    final kind = surfaceKindOf(w.tags);
    double? bridgeAt, unpavedAt;
    SurfaceKind? unpavedKind;
    XY? unpavedPt;
    for (var i = 1; i < path.points.length && path.cum[i] <= 600; i++) {
      final wt = g.ways[path.wayAt[i]].tags;
      if (bridgeAt == null && (wt['bridge'] ?? 'no') != 'no' && (w.tags['bridge'] ?? 'no') == 'no') {
        bridgeAt = path.cum[i - 1];
      }
      if (unpavedAt == null && (kind == SurfaceKind.paved || kind == SurfaceKind.unknown)) {
        final k = surfaceKindOf(wt);
        if (k == SurfaceKind.gravel || k == SurfaceKind.dirt) {
          unpavedAt = path.cum[i - 1];
          unpavedKind = k;
          unpavedPt = path.points[i - 1];
        }
      }
    }
    final ref = w.ref, name = w.name;
    final label = (name != null && ref != null && name.contains(ref))
        ? name
        : [if (ref != null && ref.isNotEmpty) ref, if (name != null && name.isNotEmpty) name].join(' · ');
    ahead = AheadState(
      pts: q,
      path: [for (var i = 0; i < q.length; i += 2) LatLng(g.proj.latOf(q[i]), g.proj.lonOf(q[i]))],
      curves: views,
      length: path.length,
      roadTitle: label.isEmpty ? roadTypeLabel(w.highway) : label,
      roadType: roadTypeLabel(w.highway),
      surfaceKind: kind,
      surfaceLabel: surfaceLabel(kind, w.tags),
      maxSpeed: parseMaxSpeed(w.tags['maxspeed']),
      lanes: int.tryParse(w.tags['lanes'] ?? ''),
      roundaboutAtM: path.roundaboutAtM,
      bridgeAtM: bridgeAt,
      unpavedAtM: unpavedAt,
      unpavedKind: unpavedKind,
      unpavedLat: unpavedPt == null ? null : g.proj.latOf(unpavedPt),
      unpavedLon: unpavedPt == null ? null : g.proj.lonOf(unpavedPt),
      proj: g.proj,
    );
  }

  /// Oldingi 800 m nishabligi (har 300 m da yangilanadi).
  void _maybeGrade() {
    final a = ahead;
    final p = position;
    if (a == null || p == null || _gradeLoading || a.length < 200) return;
    final now = DateTime.now();
    if (now.isBefore(_gradeRetry)) return;
    final from = _gradeFrom;
    if (from != null && Geolocator.distanceBetween(from.latitude, from.longitude, p.latitude, p.longitude) < 300) return;
    final lats = <double>[], lons = <double>[];
    for (var d = 0.0; d <= 800 && d <= a.length; d += 50) {
      final ll = a.latLngAt(d);
      lats.add(ll.latitude);
      lons.add(ll.longitude);
    }
    if (lats.length < 5) return;
    _gradeLoading = true;
    final tripAt = distanceM;
    _elevation.fetch(lats, lons).then((e) {
      if (e == null) {
        _gradeRetry = DateTime.now().add(const Duration(seconds: 30));
        return;
      }
      grade = GradeInfo.fromProfile(e, 50);
      _gradeFrom = p;
      _gradeAtTrip = tripAt;
      notifyListeners();
    }).whenComplete(() => _gradeLoading = false);
  }

  // ---- Ogohlantirishlar ----

  void _evaluate(Position p, bool trip) {
    final a = ahead;
    CurveView? cur;
    CurveView? next;
    if (a != null) {
      for (final c in a.curves) {
        if (c.startM <= 5 && c.endM > 0) {
          cur ??= c;
          continue;
        }
        if (next == null && c.startM > 5 && CurveAnnouncer.isSignificant(c, math.max(speedKmh, 30))) next = c;
      }
    }
    currentCurve = cur;
    nextCurve = next;

    var lvl = AlertLevel.info;
    var t = '';
    var s = '';
    double? limit;
    int? adv;
    var rolls = false;
    double? r;
    if (cur != null) {
      limit = cur.limitKmh;
      adv = cur.advised;
      rolls = cur.rollsFirst;
      r = cur.curve.radius;
    } else if (traceRadius != null) {
      final lim = curveLimitsFor(traceRadius!, vehicle, surface);
      limit = lim.limitKmh;
      adv = lim.advised();
      rolls = lim.rollsFirst;
      r = traceRadius;
    }
    if (limit != null && speedKmh > limit && speedKmh > 10) {
      lvl = AlertLevel.danger;
      t = rolls ? "Ag'darilish xavfi!" : 'Sirpanish xavfi!';
      s = 'Burilish R≈${r!.round()} m, chegara ${limit.round()} km/soat. Sekinlang!';
      if (trip) _record('curve-danger', rolls ? 'rollover_risk' : 'skid_risk', t, p, limit, isDangerous: true);
    } else if (next != null &&
        next.advised != null &&
        speedKmh > next.advised! + 5 &&
        next.startM <= brakingNeedM(speedKmh, next.advised!.toDouble()) + 40) {
      lvl = AlertLevel.warn;
      t = 'Tezlikni ${next.advised} km/soatgacha pasaytiring';
      s = '${curveTitle(next.curve)}: ${next.startM.round()} m';
      if (trip) {
        _record('curve-${((_odo + next.startM) / 150).round()}', 'warning',
            'Burilish oldidan tezlik ${speedKmh.round()} km/soat (tavsiya ${next.advised})', p,
            next.advised!.toDouble());
      }
    } else if (adv != null && speedKmh > adv + 3 && speedKmh > 10) {
      lvl = AlertLevel.warn;
      t = 'Tezlikni $adv km/soatgacha pasaytiring';
      s = 'Burilish R≈${r!.round()} m';
    }
    level = lvl;
    title = t;
    subtitle = s;

    if (!trip) return;

    // Burilishdan o'tildi: hisob uchun.
    if (cur != null && cur.curve.severity >= 1 && _markNew('curve', _odo + cur.startM, _odo + cur.endM)) {
      curvesPassed++;
    }

    // Ovozli xabarlar.
    for (final ph in _announcer.update(speedKmh: speedKmh, curves: a?.curves ?? const [], odometer: _odo)) {
      alerts.say(ph);
      final first = a?.curves.isNotEmpty == true ? a!.curves.first : null;
      events.add(TripEventData(
        kind: ph.critical ? 'warning' : 'info',
        message: ph.text,
        happenedAt: DateTime.now(),
        speedKmh: speedKmh,
        limitKmh: first?.advised?.toDouble(),
        latitude: _round6(p.latitude),
        longitude: _round6(p.longitude),
      ));
    }
    if (lvl == AlertLevel.danger) {
      final now = DateTime.now();
      if (now.difference(_lastSlowVoice) > const Duration(seconds: 12)) {
        _lastSlowVoice = now;
        alerts.say(Phrase(const ['slowdown'], t, critical: true));
      }
    }
    if (a != null && speedKmh > 15) {
      final un = a.unpavedAtM;
      if (un != null && un <= 300 && a.unpavedLat != null) {
        if (_markNew('unpaved', _odo + un, _odo + un)) {
          final id = a.unpavedKind == SurfaceKind.dirt ? 'dirt' : 'gravel';
          alerts.say(Phrase([id], voiceClipTexts[id]!));
        }
      }
      final rb = a.roundaboutAtM;
      if (rb != null && rb <= 200) {
        if (_markNew('roundabout', _odo + rb, _odo + rb)) {
          final d = CurveAnnouncer.distanceClip(rb);
          alerts.say(Phrase([d, 'roundabout'], '${voiceClipTexts[d]} ${voiceClipTexts['roundabout']}.'));
        }
      }
    }
    final gr = grade;
    if (gr != null && gr.steepestDown <= -0.06) {
      final since = distanceM - (_gradeAtTrip ?? distanceM);
      final at = gr.steepestDownAtM - since;
      final key = 'descent-${(distanceM / 3000).floor()}';
      if (gr.steepestDown <= -0.07 && at >= -50 && at <= 400 && speedKmh > 20 && _eventSaid.add(key)) {
        alerts.say(Phrase(const ['descent'], 'Oldinda tik pastlik'));
      }
    }
    final w = weather.current;
    if (w != null && w.warning != null && _weatherWarned != w.warning) {
      _weatherWarned = w.warning;
      alerts.say(Phrase(w.dangerous ? const ['slippery'] : const [], w.warning!, critical: w.dangerous));
      events.add(TripEventData(kind: 'warning', message: w.warning!, happenedAt: DateTime.now(), speedKmh: speedKmh));
    }
  }

  /// Yo'l bo'ylab [from]–[to] oralig'idagi [kind] hodisasi yangi bo'lsa — true (va eslab qoladi).
  bool _markNew(String kind, double from, double to) {
    _marks.removeWhere((m) => m.to < _odo - 500);
    for (final m in _marks) {
      if (m.kind == kind && from <= m.to + 40 && to >= m.from - 40) return false;
    }
    _marks.add(_Mark(kind, from, to));
    return true;
  }

  /// Hodisani yozadi; bir xil hodisa 30 soniyada bir martadan ko'p yozilmaydi.
  void _record(String key, String kind, String message, Position p, double? limit, {bool isDangerous = false}) {
    final now = DateTime.now();
    final until = _cooldown[key];
    if (until != null && now.isBefore(until)) return;
    _cooldown[key] = now.add(const Duration(seconds: 30));
    if (isDangerous) {
      dangerous++;
      score = math.max(0, score - 15);
    } else {
      warnings++;
      score = math.max(0, score - 5);
    }
    events.add(TripEventData(
      kind: kind,
      message: message,
      happenedAt: now,
      speedKmh: speedKmh,
      limitKmh: limit,
      latitude: _round6(p.latitude),
      longitude: _round6(p.longitude),
    ));
  }

  static double _round6(double v) => double.parse(v.toStringAsFixed(6));

  double _speedOf(Position p) => _speed.update(
        lat: p.latitude,
        lon: p.longitude,
        time: p.timestamp,
        speed: p.speed,
        speedAccuracy: p.speedAccuracy,
        accuracy: p.accuracy,
      );

  /// Harakat yo'nalishi: tezlik yetarli bo'lsa GPS bergan yo'nalish, aks holda
  /// kamida 10 m yurilgandagi ikki nuqta orasidagi azimut.
  void _updateHeading(Position p, double v) {
    if (v > 2.5 && p.heading.isFinite && p.heading > 0 && (p.headingAccuracy <= 0 || p.headingAccuracy < 45)) {
      _heading = p.heading;
      _headingFrom = p;
      return;
    }
    if (v < 1) return;
    final from = _headingFrom;
    if (from == null) {
      _headingFrom = p;
      return;
    }
    if (Geolocator.distanceBetween(from.latitude, from.longitude, p.latitude, p.longitude) >= 10) {
      _heading = (Geolocator.bearingBetween(from.latitude, from.longitude, p.latitude, p.longitude) + 360) % 360;
      _headingFrom = p;
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _preview?.cancel();
    super.dispose();
  }
}

class _Mark {
  _Mark(this.kind, this.from, this.to);
  final String kind;
  final double from;
  final double to;
}
