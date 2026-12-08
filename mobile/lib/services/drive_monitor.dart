import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../core/geo.dart';
import '../core/physics.dart';
import '../core/radar_tracker.dart';
import '../core/speed_filter.dart';
import '../data/avatars.dart';
import '../data/local_store.dart';
import '../data/models.dart';
import '../data/radar_db.dart';
import 'alert_player.dart';
import 'weather_service.dart';

enum AlertLevel { info, warn, danger }

/// Haydash paytidagi asosiy mantiq (hammasi telefonda, internet va hisobsiz):
/// 1) GPS izidan joriy burilish radiusi topiladi va xavfsiz tezlik bilan solishtiriladi;
/// 2) statsionar radar va kameralar ovoz bilan oldindan aytiladi;
/// 3) haydovchi xaritada belgilagan xavfli joylarga yaqinlashganda ogohlantiriladi;
/// 4) hodisalar va haydash bahosi safar yakunida ko'rsatiladi.
class DriveMonitor extends ChangeNotifier {
  DriveMonitor({required this.store, required this.alerts, required this.weather}) : hazards = store.hazards;

  final LocalStore store;
  final AlertPlayer alerts;

  /// Yo'l holati ob-havodan avtomatik aniqlanadi (haydovchi tanlamaydi).
  final WeatherService weather;

  /// Radar oldida shu tezlikdan oshsa "Tezlikni pasaytiring" deyiladi (aholi punktidagi cheklov).
  static const double radarSpeedWarnKmh = 70;

  final Set<int> _slowWarned = {};

  /// Marshrutning joriy bo'lagidagi tezlik cheklovi (Yandex), navigatsiya paytida NavState yozadi.
  double? routeSpeedLimitKmh;
  DateTime _lastLimitVoice = DateTime.fromMillisecondsSinceEpoch(0);
  String? _weatherWarned;
  DateTime _lastSlowVoice = DateTime.fromMillisecondsSinceEpoch(0);

  /// Safar davomidagi kuzatuv (Androidda foreground service).
  StreamSubscription<Position>? _sub;

  /// Safar boshlanmaganda ham xaritada joylashuvni ko'rsatish uchun.
  StreamSubscription<Position>? _preview;

  final CurvatureEstimator _curvature = CurvatureEstimator();
  final Map<String, DateTime> _cooldown = {};

  final RadarTracker _radar = RadarTracker();
  List<RadarPoint> _baseRadars = const [];

  /// IIV ro'yxatidagi radarlar (xaritada ko'rsatiladi).
  List<RadarPoint> get radars => _baseRadars;
  set radars(List<RadarPoint> v) {
    _baseRadars = v;
    _radar.points = v;
  }

  /// Yandex marshrutidagi kameralar (tezlik cheklovi bilan) IIV ro'yxatiga qo'shiladi.
  /// Ro'yxatdagi radarga 80 m dan yaqin bo'lsa, o'sha radarga tezlik cheklovi biriktiriladi.
  void setRouteCameras(List<RadarPoint> cams) {
    if (cams.isEmpty) {
      _radar.points = _baseRadars;
      return;
    }
    final merged = List<RadarPoint>.of(_baseRadars);
    var nextId = 100000;
    for (final c in cams) {
      var matched = false;
      for (var i = 0; i < merged.length; i++) {
        final b = merged[i];
        if ((b.lat - c.lat).abs() > 0.001 || (b.lon - c.lon).abs() > 0.0013) continue;
        if (RadarTracker.distanceM(b.lat, b.lon, c.lat, c.lon) < 80) {
          merged[i] = RadarPoint(b.id, b.lat, b.lon, b.isRadar, speedLimitKmh: c.speedLimitKmh ?? b.speedLimitKmh);
          matched = true;
          break;
        }
      }
      if (!matched) merged.add(RadarPoint(nextId++, c.lat, c.lon, c.isRadar, speedLimitKmh: c.speedLimitKmh));
    }
    _radar.points = merged;
  }

  /// Haydovchi belgilagan xavfli joylar.
  List<HazardMark> hazards;
  final Map<int, double> _hazardDist = {};
  final Set<int> _hazardWarned = {};

  /// Safar izi (xaritada chiziq).
  final List<LatLng> trail = [];

  Position? _headingFrom;
  double? _heading; // gradus, shimoldan soat yo'nalishida
  final SpeedFilter _speed = SpeedFilter();

  String? radarKind; // 'Radar' yoki 'Kamera', oldinda bo'lsa
  double? radarDistance;
  bool radarIsRadar = false;
  bool running = false;
  String? error;
  Position? position;
  double speedKmh = 0;
  double? curveRadius;
  int? advisedKmh;
  AlertLevel level = AlertLevel.info;
  String title = 'Haydash boshlanmagan';
  String subtitle = "Pastdagi sariq tugmani bosing: radar, kamera va burilishlar ovoz bilan aytiladi.";

  /// Holat qatori uchun: GPS aniqligi (m), yo'nalish, eng yaqin radar/kamera (m).
  double? gpsAccuracy;
  double? get heading => _heading;
  bool get headingKnown => _heading != null;
  double? get nearestRadarM => _radar.nearestM;

  DateTime? startedAt;
  double distanceM = 0;
  double maxSpeedKmh = 0;
  int warnings = 0;
  int dangerous = 0;
  int score = 100;
  final List<TripEventData> events = [];

  CarAvatar get avatar => avatarById(store.avatarId);
  Vehicle get vehicle => vehicleById(avatar.vehicle);
  Surface get surface => surfaceById(weather.current?.surfaceId ?? 'dry');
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

  /// Xaritada turgan joyni ko'rsatish (safar boshlanmagan bo'lsa ham). Ilova ochilganda chaqiriladi.
  Future<void> showLocation() async {
    if (running || _preview != null) return;
    if (!await _ensurePermission()) {
      notifyListeners();
      return;
    }
    if (position == null) {
      try {
        position = await Geolocator.getLastKnownPosition();
      } catch (_) {}
      notifyListeners();
    }
    if (running || _preview != null) return;
    _preview = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 0),
    ).listen(_onPreview, onError: (Object e) {
      error = 'GPS xatosi: $e';
      notifyListeners();
    });
  }

  void _onPreview(Position p) {
    final prev = position;
    position = p;
    weather.update(p.latitude, p.longitude);
    gpsAccuracy = p.accuracy;
    final v = _speedOf(p, prev);
    speedKmh = v * 3.6;
    _updateHeading(p, v);
    error = null;
    notifyListeners();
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
    level = AlertLevel.info;
    title = 'GPS signali kutilmoqda';
    subtitle = 'Bir necha soniya kuting.';
    // Androidda kuzatuv "foreground service" sifatida ishlaydi: ekran o'chsa yoki boshqa ilova
    // (masalan, navigator) ochilsa ham GPS va ovozli ogohlantirishlar to'xtamaydi.
    final LocationSettings settings = defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            distanceFilter: 0,
            intervalDuration: const Duration(seconds: 1),
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'Safe Road ishlayapti',
              notificationText: 'Radar, kamera va burilishlar kuzatilmoqda',
              notificationChannelName: 'Haydash rejimi',
              enableWakeLock: true,
              setOngoing: true,
            ),
          )
        : const LocationSettings(accuracy: LocationAccuracy.bestForNavigation, distanceFilter: 0);
    _sub = Geolocator.getPositionStream(locationSettings: settings).listen(_onPosition, onError: (Object e) {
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
      roadCondition: surface.id,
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
    title = 'Safar tugadi';
    subtitle = 'Masofa ${(distanceM / 1000).toStringAsFixed(2)} km, haydash bahosi $score.';
    advisedKmh = null;
    curveRadius = null;
    radarKind = null;
    radarDistance = null;
    notifyListeners();
    unawaited(showLocation());
    return summary;
  }

  /// Sozlama o'zgarganda (masalan, mashina rasmi) ekranni yangilash.
  void refresh() => notifyListeners();

  /// Tashqaridan hodisa qo'shish (masalan, zarba aniqlanganda).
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

  // ---- Xavfli joylar ----
  Future<void> addHazard(HazardMark h) async {
    hazards = [...hazards, h];
    await _saveHazards();
  }

  Future<void> removeHazard(HazardMark h) async {
    hazards = hazards.where((x) => !identical(x, h)).toList();
    await _saveHazards();
  }

  Future<void> _saveHazards() async {
    _hazardDist.clear();
    _hazardWarned.clear();
    await store.saveHazards(hazards);
    notifyListeners();
  }

  void _resetTrip() {
    distanceM = 0;
    maxSpeedKmh = 0;
    warnings = 0;
    dangerous = 0;
    score = 100;
    events.clear();
    trail.clear();
    _curvature.reset();
    _cooldown.clear();
    _hazardDist.clear();
    _hazardWarned.clear();
    curveRadius = null;
    advisedKmh = null;
    _radar.reset();
    radarKind = null;
    radarDistance = null;
    _slowWarned.clear();
    _weatherWarned = null;
  }

  void _onPosition(Position p) {
    final prev = position;
    position = p;
    weather.update(p.latitude, p.longitude);
    gpsAccuracy = p.accuracy;
    final v = _speedOf(p, prev); // m/s
    speedKmh = v * 3.6;
    if (speedKmh > maxSpeedKmh) maxSpeedKmh = speedKmh;
    if (prev != null && v > 1.0) {
      distanceM += Geolocator.distanceBetween(prev.latitude, prev.longitude, p.latitude, p.longitude);
    }
    if (p.accuracy <= 30) {
      final here = LatLng(p.latitude, p.longitude);
      if (trail.isEmpty ||
          Geolocator.distanceBetween(trail.last.latitude, trail.last.longitude, here.latitude, here.longitude) >= 5) {
        trail.add(here);
        if (trail.length > 5000) trail.removeAt(0);
      }
    }
    // Joyida turganda GPS "sakrashi" burilish deb hisoblanmasligi uchun.
    // Aniqligi past (±20 m dan yomon) nuqtalar ham hisobga olinmaydi.
    if (v > 2.0 && p.accuracy <= 20) _curvature.add(p.latitude, p.longitude);
    curveRadius = _curvature.radius();
    _updateHeading(p, v);
    _evaluate(p);
    debugPrint('SR pos ${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)} '
        'v=${speedKmh.round()} h=${_heading?.round()} acc=${p.accuracy.round()} near=${_radar.nearestM?.round()}');
    notifyListeners();
  }

  void _evaluate(Position p) {
    final veh = vehicle;
    final surf = surface;
    var lvl = AlertLevel.info;
    var t = speedKmh < 1 ? "To'xtab turibsiz" : "Yo'l to'g'ri";
    var s = speedKmh < 1 ? 'Harakatlanganda ogohlantirishlar avtomatik beriladi.' : 'Burilish aniqlanmadi.';
    int? adv;

    // 1) Joriy burilish (GPS izi bo'yicha)
    final r = curveRadius;
    if (r != null) {
      final lim = curveLimitsFor(r, veh, surf);
      adv = lim.advised();
      if (speedKmh > lim.limitKmh) {
        lvl = AlertLevel.danger;
        t = lim.rollsFirst ? "Ag'darilish xavfi!" : 'Sirpanish xavfi!';
        s = 'Burilish R≈${r.round()} m, chegara ${lim.limitKmh.round()} km/soat. Sekinlang!';
        _record('curve', lim.rollsFirst ? 'rollover_risk' : 'skid_risk', t, p, lim.limitKmh, isDangerous: true);
      } else if (adv != null && speedKmh > adv + 3) {
        lvl = AlertLevel.warn;
        t = 'Tezlikni $adv km/soatgacha pasaytiring';
        s = 'Burilish radiusi taxminan ${r.round()} m (${surf.name.toLowerCase()}).';
        _record('curve', 'warning', 'Burilishda tezlik yuqori (tavsiya $adv)', p, adv.toDouble());
      } else {
        t = 'Burilish: R≈${r.round()} m';
        s = 'Xavfsiz tezlik ${adv ?? '—'} km/soat.';
      }
    }

    // 2) Haydovchi belgilagan xavfli joylar: 150 m qolganda, yaqinlashib kelayotgan bo'lsa
    for (var i = 0; i < hazards.length; i++) {
      final h = hazards[i];
      final d = Geolocator.distanceBetween(p.latitude, p.longitude, h.lat, h.lon);
      final prevD = _hazardDist[i];
      _hazardDist[i] = d;
      if (d > 400) {
        _hazardWarned.remove(i);
        continue;
      }
      final approaching = prevD != null && d < prevD - 0.5;
      if (d <= 150 && approaching && speedKmh > 10) {
        if (lvl == AlertLevel.info) {
          lvl = AlertLevel.warn;
          t = 'Oldinda: ${h.title.toLowerCase()}';
          s = '${d.round()} m. Siz belgilagan xavfli joy, sekinlang.';
        }
        if (_hazardWarned.add(i)) {
          _record('haz$i', 'warning', 'Belgilangan xavfli joy: ${h.title}', p, null, penalty: 0);
        }
      }
    }

    // 3) Statsionar radar va kameralar (harakat yo'nalishida oldinda)
    radarKind = null;
    radarDistance = null;
    _radar.mode = store.radarMode;
    final hit = _radar.update(p.latitude, p.longitude, _heading, speedKmh / 3.6);
    final passed = _radar.justPassed;
    if (passed != null) {
      debugPrint('SR radar passed');
      alerts.voice('passed', fallbackText: 'Radardan chiqdingiz');
      events.add(TripEventData(
        kind: 'info',
        message: passed.isRadar ? 'Radardan chiqdingiz' : 'Kameradan chiqdingiz',
        happenedAt: DateTime.now(),
        speedKmh: speedKmh,
        latitude: _round6(p.latitude),
        longitude: _round6(p.longitude),
      ));
    }
    if (hit != null) {
      // Radar yaqin (250 m) va tezlik aholi punktidagi cheklovdan yuqori: "Tezlikni pasaytiring".
      final limit = (hit.point.speedLimitKmh ?? radarSpeedWarnKmh).toDouble();
      if (hit.distance <= 250 && speedKmh > limit + 3 && _slowWarned.add(hit.point.id)) {
        debugPrint('SR radar slowdown v=${speedKmh.round()}');
        alerts.voice('slowdown', fallbackText: 'Tezlikni pasaytiring', critical: true);
        _record('radar-speed${hit.point.id}', 'warning',
            'Radar oldida tezlik ${speedKmh.round()} km/soat (cheklov ${limit.round()})', p, limit);
      }
      final kind = hit.point.isRadar ? 'Radar' : 'Kamera';
      radarKind = kind;
      radarDistance = hit.distance;
      radarIsRadar = hit.point.isRadar;
      if (hit.isNewStage) {
        // 1-bosqich: "Oldinda radar"; 2-bosqich: 100 m qolganda "Yuz metrdan keyin radar".
        final clip = (hit.point.isRadar ? 'radar' : 'camera') + (hit.stage == 2 ? '100' : '');
        debugPrint('SR radar stage=${hit.stage} kind=$kind d=${hit.distance.round()} v=${speedKmh.round()}');
        alerts.voice(clip,
            fallbackText: hit.stage == 2
                ? 'Yuz metrdan keyin ${kind.toLowerCase()}'
                : 'Oldinda ${kind.toLowerCase()}, ${hit.distance.round()} metr',
            critical: hit.stage == 2);
        events.add(TripEventData(
          kind: 'warning',
          message: hit.stage == 2
              ? '100 m dan keyin ${kind.toLowerCase()}, tezlik ${speedKmh.round()} km/soat'
              : 'Oldinda ${kind.toLowerCase()}: ${hit.distance.round()} m',
          happenedAt: DateTime.now(),
          speedKmh: speedKmh,
          latitude: _round6(p.latitude),
          longitude: _round6(p.longitude),
        ));
      }
      if (lvl == AlertLevel.info) {
        t = 'Oldinda ${kind.toLowerCase()}: ${hit.distance.round()} m';
        s = "Tezlik ${speedKmh.round()} km/soat. Yo'l belgisidagi cheklovga rioya qiling.";
      }
    }

    // 4) Yo'ldagi tezlik cheklovi (Yandex marshruti): 10 km/soatdan oshsa "Tezlikni pasaytiring".
    final lim = routeSpeedLimitKmh;
    if (lim != null && speedKmh > lim + 10) {
      if (lvl == AlertLevel.info) {
        lvl = AlertLevel.warn;
        t = 'Tezlik cheklovi ${lim.round()} km/soat';
        s = 'Siz ${speedKmh.round()} km/soat bilan ketyapsiz. Tezlikni pasaytiring.';
      }
      final now = DateTime.now();
      if (now.difference(_lastLimitVoice) > const Duration(seconds: 25)) {
        _lastLimitVoice = now;
        alerts.voice('slowdown', fallbackText: 'Tezlikni pasaytiring');
        _record('speed-limit', 'warning', 'Tezlik ${speedKmh.round()} km/soat (cheklov ${lim.round()})', p, lim);
      }
    }

    // 5) Ob-havo: muz, qor, kuchli yomg'ir yoki tuman — safar davomida bir marta aytiladi.
    final w = weather.current;
    if (w != null && w.warning != null && _weatherWarned != w.warning) {
      _weatherWarned = w.warning;
      alerts.alert(w.warning!, critical: w.dangerous, force: true);
      events.add(TripEventData(kind: 'warning', message: w.warning!, happenedAt: DateTime.now(), speedKmh: speedKmh));
    }
    if (w != null && w.dangerous && lvl == AlertLevel.info && speedKmh > 1) {
      lvl = AlertLevel.warn;
      t = w.surfaceId == 'ice' ? "Yo'l muzlagan bo'lishi mumkin" : 'Qor: yo\'l sirpanchiq';
      s = 'Tezlikni pasaytiring, keskin tormoz va burilishdan saqlaning.';
    }

    level = lvl;
    title = t;
    subtitle = s;
    advisedKmh = adv;
    if (lvl == AlertLevel.danger) {
      // Xavfli burilish: "Tezlikni pasaytiring" (12 soniyada bir martadan ko'p emas).
      final now = DateTime.now();
      if (now.difference(_lastSlowVoice) > const Duration(seconds: 12)) {
        _lastSlowVoice = now;
        alerts.voice('slowdown', fallbackText: t, critical: true);
      }
    } else if (lvl == AlertLevel.warn) {
      alerts.alert(t);
    }
  }

  /// Hodisani yozadi; bir xil hodisa 30 soniyada bir martadan ko'p yozilmaydi.
  void _record(String key, String kind, String message, Position p, double? limit,
      {bool isDangerous = false, int penalty = 5}) {
    final now = DateTime.now();
    final until = _cooldown[key];
    if (until != null && now.isBefore(until)) return;
    _cooldown[key] = now.add(const Duration(seconds: 30));
    if (isDangerous) {
      dangerous++;
      score = math.max(0, score - 15);
    } else {
      warnings++;
      score = math.max(0, score - penalty);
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

  /// Tezlik, m/s (GPS shovqini tozalangan, qarang: [SpeedFilter]).
  double _speedOf(Position p, Position? prev) => _speed.update(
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
    if (v < 1) return; // joyida turganda yo'nalish o'zgarmaydi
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
