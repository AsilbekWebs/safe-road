import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:yandex_maps_mapkit/directions.dart' as ym;
import 'package:yandex_maps_mapkit/mapkit.dart' as ym;
import 'package:yandex_maps_mapkit/search.dart' as ym;

import '../nav/models.dart';

/// Yandex MapKit kaliti yig'ish paytida beriladi: --dart-define=MAPKIT_API_KEY=...
/// (GitHub'da MAPKIT_API_KEY maxfiy o'zgaruvchisi). Kalit bo'lmasa ilova OpenStreetMap xaritasi bilan ishlaydi.
const String mapkitApiKey = String.fromEnvironment('MAPKIT_API_KEY');
bool get yandexEnabled => mapkitApiKey.isNotEmpty;

/// Yandex qidiruvi va marshrut xizmati: natijalarni ilovaning o'z turlariga (Place, RouteOption) o'giradi.
class YandexApi {
  YandexApi._();
  static final YandexApi instance = YandexApi._();

  late final ym.SearchManager _searchManager =
      ym.SearchFactory.instance.createSearchManager(ym.SearchManagerType.Online);
  late final ym.DrivingRouter _router =
      ym.DirectionsFactory.instance.createDrivingRouter(ym.DrivingRouterType.Online);

  // MapKit tinglovchilarga zaif havola saqlaydi: kuchli havolalar shu yerda turadi.
  ym.SearchSession? _searchSession;
  ym.SearchSessionSearchListener? _searchListener;
  ym.DrivingSession? _drivingSession;
  ym.DrivingSessionRouteListener? _routeListener;

  /// Oxirgi marshrutlar (xaritada probka ranglarini chizish uchun).
  List<ym.DrivingRoute> lastRoutes = const [];

  static ym.Point point(GeoPoint p) => ym.Point(latitude: p.lat, longitude: p.lon);

  /// Matn bo'yicha qidiruv: "АЗС", "пропан", "Chorsu bozori" va h.k. [along] berilsa — marshrut bo'ylab.
  Future<List<Place>> search(String text, GeoPoint near, {double radiusKm = 20, List<GeoPoint>? along}) {
    final completer = Completer<List<Place>>();
    final d = radiusKm / 111.0;
    final box = ym.BoundingBox(
      ym.Point(latitude: near.lat - d, longitude: near.lon - d * 1.35),
      ym.Point(latitude: near.lat + d, longitude: near.lon + d * 1.35),
    );
    final options = ym.SearchOptions(
      searchTypes: ym.SearchType(ym.SearchType.Biz.value | ym.SearchType.Geo.value),
      resultPageSize: 25,
      userPosition: point(near),
    );
    _searchListener = ym.SearchSessionSearchListener(
      onSearchResponse: (response) {
        final out = <Place>[];
        for (final item in response.collection.children) {
          final g = item.asGeoObject();
          if (g == null || g.geometry.isEmpty) continue;
          final pt = g.geometry.first.asPoint();
          if (pt == null) continue;
          final biz = g.metadataContainer.get(ym.SearchBusinessObjectMetadata.factory);
          final topo = g.metadataContainer.get(ym.SearchToponymObjectMetadata.factory);
          out.add(Place(
            name: biz?.name ?? g.name ?? 'Joy',
            point: GeoPoint(pt.latitude, pt.longitude),
            address: biz?.address.formattedAddress ?? topo?.address.formattedAddress ?? g.descriptionText,
            category: (biz == null || biz.categories.isEmpty) ? null : biz.categories.first.name,
            distanceM: biz?.distance?.value,
            hours: biz?.workingHours?.text,
          ));
        }
        if (!completer.isCompleted) completer.complete(out);
      },
      onSearchError: (error) {
        debugPrint('SR search error: $error');
        if (!completer.isCompleted) completer.completeError(error);
      },
    );
    _searchSession?.cancel();
    _searchSession = along != null && along.length > 1
        ? _searchManager.submitAlongPolyline(
            ym.Polyline(along.map(point).toList()),
            ym.Geometry.fromBoundingBox(box),
            options,
            _searchListener!,
            text: text,
          )
        : _searchManager.submit(ym.Geometry.fromBoundingBox(box), options, _searchListener!, text: text);
    return completer.future.timeout(const Duration(seconds: 15));
  }

  /// Avtomobil marshrutlari (3 tagacha, probkani hisobga olgan holda).
  Future<List<RouteOption>> routes(GeoPoint from, GeoPoint to, {double? azimuth}) {
    final completer = Completer<List<RouteOption>>();
    _routeListener = ym.DrivingSessionRouteListener(
      onDrivingRoutes: (routes) {
        lastRoutes = routes;
        if (!completer.isCompleted) completer.complete(routes.map(_convert).toList());
      },
      onDrivingRoutesError: (error) {
        debugPrint('SR route error: $error');
        if (!completer.isCompleted) completer.completeError(error);
      },
    );
    _drivingSession?.cancel();
    _drivingSession = _router.requestRoutes(
      ym.DrivingOptions(routesCount: 3, initialAzimuth: azimuth, annotationLanguage: ym.AnnotationLanguage.Uzbek),
      const ym.DrivingVehicleOptions(),
      _routeListener!,
      points: [
        ym.RequestPoint(point(from), ym.RequestPointType.Waypoint, null, null, null),
        ym.RequestPoint(point(to), ym.RequestPointType.Waypoint, null, null, null),
      ],
    );
    return completer.future.timeout(const Duration(seconds: 25));
  }

  /// Yandex tezlik qiymati birligi hujjatda ko'rsatilmagan: 40 dan kichik bo'lsa m/s deb olinadi.
  /// Xato talqin qilinsa cheklov kattaroq chiqadi (ortiqcha ogohlantirish bo'lmaydi).
  static double? _kmh(double? v) => v == null ? null : (v <= 40 ? v * 3.6 : v);

  RouteOption _convert(ym.DrivingRoute r) {
    final pts = r.geometry.points.map((p) => GeoPoint(p.latitude, p.longitude)).toList();
    final w = r.metadata.weight;
    final maneuvers = <Maneuver>[];
    for (final s in r.sections) {
      final a = s.metadata.annotation;
      maneuvers.add(Maneuver(
        pointIndex: s.geometry.begin.segmentIndex,
        action: _action(a.action),
        text: a.descriptionText,
        street: a.toponym,
      ));
    }
    if (maneuvers.isNotEmpty) maneuvers.removeAt(0); // birinchi bo'lim — "yo'lga chiqing"
    maneuvers.add(Maneuver(pointIndex: pts.length - 1, action: 'finish', text: 'Manzilga yetib keldingiz'));
    const cameraTags = {
      ym.RoadEventsEventTag.SpeedControl,
      ym.RoadEventsEventTag.MobileControl,
      ym.RoadEventsEventTag.LaneControl,
      ym.RoadEventsEventTag.CrossRoadControl,
      ym.RoadEventsEventTag.TrafficControl,
      ym.RoadEventsEventTag.Police,
    };
    final cameras = <RouteCamera>[];
    for (final e in r.events) {
      if (!e.tags.any(cameraTags.contains)) continue;
      final lim = _kmh(e.speedLimit);
      cameras.add(RouteCamera(
        point: GeoPoint(e.location.latitude, e.location.longitude),
        pointIndex: e.polylinePosition.segmentIndex,
        speedLimitKmh: lim?.round(),
      ));
    }
    final hazards = <RouteHazard>[
      for (final rr in r.ruggedRoads)
        RouteHazard(
          pointIndex: rr.position.begin.segmentIndex,
          kind: rr.unpaved ? 'unpaved' : 'poor_road',
          text: rr.unpaved ? "Oldinda asfaltsiz (toshli) yo'l, sekinlang" : "Oldinda yo'l yomon holatda, sekinlang",
        ),
      for (final b in r.speedBumps)
        RouteHazard(pointIndex: b.position.segmentIndex, kind: 'speed_bump', text: "Oldinda sun'iy notekislik"),
      for (final c in r.railwayCrossings)
        RouteHazard(pointIndex: c.position.segmentIndex, kind: 'railway', text: "Oldinda temir yo'l kesishmasi"),
    ]..sort((a, b) => a.pointIndex.compareTo(b.pointIndex));
    final limits = r.speedLimits.map(_kmh).toList();
    if (r.speedLimits.isNotEmpty) {
      debugPrint('SR route limits sample: ${r.speedLimits.where((x) => x != null).take(5).toList()} cameras=${cameras.length}');
    }
    return RouteOption(
      points: pts,
      distanceM: w.distance.value,
      timeS: w.time.value,
      timeWithTrafficS: w.timeWithTraffic.value,
      maneuvers: maneuvers,
      cameras: cameras,
      speedLimits: limits,
      hazards: hazards,
    );
  }

  static String _action(ym.DrivingAction a) => switch (a) {
        ym.DrivingAction.Left => 'left',
        ym.DrivingAction.Right => 'right',
        ym.DrivingAction.SlightLeft || ym.DrivingAction.ForkLeft || ym.DrivingAction.ExitLeft => 'slight_left',
        ym.DrivingAction.SlightRight || ym.DrivingAction.ForkRight || ym.DrivingAction.ExitRight => 'slight_right',
        ym.DrivingAction.HardLeft => 'hard_left',
        ym.DrivingAction.HardRight => 'hard_right',
        ym.DrivingAction.UturnLeft || ym.DrivingAction.UturnRight => 'uturn',
        ym.DrivingAction.EnterRoundabout || ym.DrivingAction.LeaveRoundabout => 'roundabout',
        ym.DrivingAction.Finish => 'finish',
        _ => 'straight',
      };
}
