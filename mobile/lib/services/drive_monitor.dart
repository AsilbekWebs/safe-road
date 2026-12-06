import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../config.dart';
import '../core/geo.dart';
import '../core/physics.dart';
import '../core/radar_tracker.dart';
import '../data/api_client.dart';
import '../data/local_store.dart';
import '../data/models.dart';
import '../data/radar_db.dart';
import 'alert_player.dart';

enum AlertLevel { info, warn, danger }

/// Haydash paytidagi asosiy mantiq:
/// 1) GPS izidan joriy burilish radiusi topiladi va xavfsiz tezlik bilan solishtiriladi;
/// 2) backenddan olingan xavfli zonalarga yaqinlashganda oldindan ogohlantiriladi;
/// 3) hodisalar va haydash bahosi safar hisobotiga yoziladi.
class DriveMonitor extends ChangeNotifier {
  DriveMonitor({required this.api, required this.store, required this.alerts});

  final ApiClient api;
  final LocalStore store;
  final AlertPlayer alerts;

  StreamSubscription<Position>? _sub;
  final CurvatureEstimator _curvature = CurvatureEstimator();
  final Map<int, double> _zoneDistance = {};
  final Map<String, DateTime> _cooldown = {};
  Position? _zonesFetchedAt;
  DateTime _zoneRetryAfter = DateTime.fromMillisecondsSinceEpoch(0);
  bool _fetchingZones = false;

  List<DangerZone> zones = [];

  /// Statsionar radar va kameralar (assets/radars.json, IIV ro'yxati).
  final RadarTracker _radar = RadarTracker();
  List<RadarPoint> get radars => _radar.points;
  set radars(List<RadarPoint> v) => _radar.points = v;
  Position? _headingFrom;
  double _speedSmooth = 0;

  /// Holat qatori uchun: GPS aniqligi (m), yo'nalish ma'lummi, eng yaqin radar/kamera (m).
  double? gpsAccuracy;
  bool get headingKnown => _heading != null;
  double? get nearestRadarM => _radar.nearestM;
  double? _heading; // gradus, shimoldan soat yo'nalishida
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
  String subtitle = "«Boshlash» tugmasini bosing. Telefonni mahkamlang va yo'lda ekranga qaramang.";

  DateTime? startedAt;
  double distanceM = 0;
  double maxSpeedKmh = 0;
  int warnings = 0;
  int dangerous = 0;
  int score = 100;
  final List<TripEventData> events = [];

  Vehicle get vehicle => vehicleById(store.vehicleId);
  Surface get surface => surfaceById(store.surfaceId);
  Duration get elapsed => startedAt == null ? Duration.zero : DateTime.now().difference(startedAt!);

  Future<bool> start() async {
    error = null;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return _fail("Telefonda joylashuv (GPS) o'chirilgan. Uni yoqing.");
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        return _fail('Joylashuvga ruxsat berilmadi. Telefon sozlamalarida ruxsat bering.');
      }
    } catch (e) {
      return _fail('GPS xatosi: $e');
    }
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
    speedKmh = 0;
    advisedKmh = null;
    curveRadius = null;
    notifyListeners();
    return summary;
  }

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

  void _resetTrip() {
    distanceM = 0;
    maxSpeedKmh = 0;
    warnings = 0;
    dangerous = 0;
    score = 100;
    events.clear();
    _curvature.reset();
    _cooldown.clear();
    _zoneDistance.clear();
    curveRadius = null;
    advisedKmh = null;
    _radar.reset();
    _speedSmooth = 0;
    gpsAccuracy = null;
    _headingFrom = null;
    _heading = null;
    radarKind = null;
    radarDistance = null;
  }

  bool _fail(String message) {
    error = message;
    notifyListeners();
    return false;
  }

  void _onPosition(Position p) {
    final prev = position;
    position = p;
    gpsAccuracy = p.accuracy;
    final v = _speedOf(p, prev); // m/s
    speedKmh = v * 3.6;
    if (speedKmh > maxSpeedKmh) maxSpeedKmh = speedKmh;
    if (prev != null && v > 1.0) {
      distanceM += Geolocator.distanceBetween(prev.latitude, prev.longitude, p.latitude, p.longitude);
    }
    // Joyida turganda GPS "sakrashi" burilish deb hisoblanmasligi uchun.
    // Aniqligi past (±20 m dan yomon) nuqtalar ham hisobga olinmaydi.
    if (v > 2.0 && p.accuracy <= 20) _curvature.add(p.latitude, p.longitude);
    curveRadius = _curvature.radius();
    _updateHeading(p, v);
    _maybeFetchZones(p);
    _evaluate(p);
    debugPrint('SR pos ${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)} '
        'v=${speedKmh.round()} h=${_heading?.round()} acc=${p.accuracy.round()} near=${_radar.nearestM?.round()}');
    notifyListeners();
  }

  Future<void> _maybeFetchZones(Position p) async {
    if (_fetchingZones || DateTime.now().isBefore(_zoneRetryAfter)) return;
    final last = _zonesFetchedAt;
    if (last != null &&
        Geolocator.distanceBetween(last.latitude, last.longitude, p.latitude, p.longitude) < zoneRefetchDistanceM) {
      return;
    }
    _fetchingZones = true;
    try {
      zones = await api.nearbyZones(p.latitude, p.longitude);
      _zonesFetchedAt = p;
    } catch (_) {
      // Internet bo'lmasa, oldingi zonalar bilan davom etamiz va 30 soniyadan keyin qayta urinamiz.
      _zoneRetryAfter = DateTime.now().add(const Duration(seconds: 30));
    } finally {
      _fetchingZones = false;
    }
  }

  int? _zoneLimit(DangerZone z, Vehicle veh, Surface surf) {
    int? limit = z.speedLimit;
    final r = z.curveRadiusM;
    if (r != null && r > 0) {
      final advised = curveLimitsFor(r, veh, surf).advised();
      if (advised != null) limit = limit == null ? advised : math.min(limit, advised);
    }
    return limit;
  }

  void _evaluate(Position p) {
    final veh = vehicle;
    final surf = surface;
    var lvl = AlertLevel.info;
    var t = "Yo'l to'g'ri";
    var s = 'Burilish aniqlanmadi.';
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

    // 2) Xavfli zonalar (backenddan)
    for (final z in zones) {
      final d = Geolocator.distanceBetween(p.latitude, p.longitude, z.latitude, z.longitude);
      final prevD = _zoneDistance[z.id];
      _zoneDistance[z.id] = d;
      final limit = _zoneLimit(z, veh, surf);
      if (limit == null) continue;
      final inside = d <= z.radiusM;
      final approaching = prevD != null && d < prevD;
      final reach = z.radiusM + brakingNeedM(speedKmh, limit.toDouble()) + 60;
      if (!inside && !(approaching && d <= reach)) continue;

      adv = adv == null ? limit : math.min(adv, limit);
      final left = math.max(0, d - z.radiusM).round();
      if (speedKmh > limit + 3) {
        if (lvl != AlertLevel.danger) {
          lvl = AlertLevel.warn;
          t = inside ? '${z.kindDisplay}: sekinlang' : 'Tezlikni $limit km/soatgacha pasaytiring';
          s = inside
              ? '${z.name}. Tavsiya $limit km/soat, sizda ${speedKmh.round()}.'
              : '$left m dan keyin: ${z.name}.';
        }
        if (inside) {
          _record('zone${z.id}', 'zone_speeding', '${z.name}: ${speedKmh.round()} km/soat', p, limit.toDouble());
        } else {
          _record('pre${z.id}', 'warning', 'Ogohlantirish: ${z.name}', p, limit.toDouble(), penalty: 0);
        }
      } else if (lvl == AlertLevel.info) {
        t = inside ? z.name : 'Oldinda: ${z.kindDisplay.toLowerCase()}';
        s = inside ? "Tavsiya etilgan tezlik $limit km/soat. Ehtiyot bo'ling." : '$left m. Tavsiya $limit km/soat.';
      }
    }

    // 3) Statsionar radar va kameralar (harakat yo'nalishida oldinda)
    radarKind = null;
    radarDistance = null;
    _radar.mode = store.radarMode;
    final hit = _radar.update(p.latitude, p.longitude, _heading, speedKmh / 3.6);
    if (hit != null) {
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

    level = lvl;
    title = t;
    subtitle = s;
    advisedKmh = adv;
    if (lvl != AlertLevel.info) {
      alerts.alert(t, critical: lvl == AlertLevel.danger);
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

  /// Tezlik: GPS bergan qiymat; ayrim telefonlar (va emulyator) tezlikni 0 deb beradi,
  /// shunda ikki nuqta orasidagi masofa va vaqtdan hisoblanadi.
  double _speedOf(Position p, Position? prev) {
    if (p.speed.isFinite && p.speed > 0.3) {
      _speedSmooth = p.speed;
      return p.speed;
    }
    var calc = 0.0;
    if (prev != null) {
      final dt = p.timestamp.difference(prev.timestamp).inMilliseconds / 1000.0;
      if (dt > 0.3 && dt < 10 && p.accuracy < 50) {
        final d = Geolocator.distanceBetween(prev.latitude, prev.longitude, p.latitude, p.longitude);
        if (d >= 3) calc = d / dt;
      }
    }
    _speedSmooth = _speedSmooth * 0.4 + calc * 0.6;
    return _speedSmooth < 0.5 ? 0.0 : _speedSmooth;
  }

  /// Harakat yo'nalishi: tezlik yetarli bo'lsa GPS bergan yo'nalish, aks holda
  /// kamida 10 m yurilgandagi ikki nuqta orasidagi azimut.
  void _updateHeading(Position p, double v) {
    if (v > 2.5 && p.heading.isFinite && p.heading > 0 && (p.headingAccuracy <= 0 || p.headingAccuracy < 45)) {
      _heading = p.heading;
      _headingFrom = p;
      return;
    }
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
    super.dispose();
  }
}
