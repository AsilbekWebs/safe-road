import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:yandex_maps_mapkit/image.dart' as ymi;
import 'package:yandex_maps_mapkit/mapkit.dart' as ym;
import 'package:yandex_maps_mapkit/mapkit_factory.dart' as ymf;
import 'package:yandex_maps_mapkit/yandex_map.dart' as ymw;

import '../data/models.dart';
import '../data/radar_db.dart';
import '../nav/models.dart';
import '../services/drive_monitor.dart';
import 'yandex_api.dart';

/// Yandex xaritasini tashqaridan boshqarish (marshrut, qidiruv natijalari, probka).
class YandexMapController {
  _YandexDriveMapState? _state;

  void recenter() => _state?._recenter(force: true);
  void showRoutes(List<RouteOption> routes, int selected) => _state?._showRoutes(routes, selected);
  void clearRoutes() => _state?._showRoutes(const [], 0);
  void showPlaces(List<Place> places) => _state?._showPlaces(places);
  void setDestination(GeoPoint? p) => _state?._setDestination(p);
  void setTrafficVisible(bool on) => _state?._traffic?.setTrafficVisible(on);
  void hidePassed(int segmentIndex) => _state?._hidePassed(segmentIndex);
  void fitPoints(List<GeoPoint> pts) => _state?._fit(pts);
}

/// Yandex xaritasi: Yandex Navigator kabi qiya (3D) ko'rinish, mashina rasmi, probka,
/// radar/kamera va xavfli joy belgilari, marshrut (probka ranglari bilan).
class YandexDriveMap extends StatefulWidget {
  const YandexDriveMap({
    super.key,
    required this.monitor,
    required this.controller,
    required this.follow,
    required this.navigating,
    required this.onFollowChanged,
    required this.onLongTap,
    required this.onTrafficLevel,
    this.onRouteTap,
    this.onPlaceTap,
    this.onHazardTap,
    this.showTraffic = true,
  });

  final DriveMonitor monitor;
  final YandexMapController controller;
  final bool follow;
  final bool navigating;
  final bool showTraffic;
  final ValueChanged<bool> onFollowChanged;
  final void Function(GeoPoint point) onLongTap;
  final ValueChanged<int?> onTrafficLevel;
  final ValueChanged<int>? onRouteTap;
  final ValueChanged<Place>? onPlaceTap;
  final ValueChanged<HazardMark>? onHazardTap;

  @override
  State<YandexDriveMap> createState() => _YandexDriveMapState();
}

class _YandexDriveMapState extends State<YandexDriveMap>
    implements ym.MapCameraListener, ym.MapInputListener, ym.TrafficListener {
  ym.MapWindow? _w;
  ym.TrafficLayer? _traffic;
  late final AppLifecycleListener _lifecycle;
  bool _mapkitActive = false;

  ym.MapObjectCollection? _radarCol, _hazardCol, _routeCol, _placeCol, _destCol;
  ym.PlacemarkMapObject? _me;
  String? _meAsset;
  bool _centeredOnce = false;
  int _hazardHash = -1;
  List<ym.PolylineMapObject> _routeLines = [];
  int _selectedRoute = 0;
  List<Place> _places = const [];
  final List<_TapListener> _tapListeners = [];

  static final _radarIcon = ymi.ImageProvider.fromImageProvider(const AssetImage('assets/map/radar.png'));
  static final _cameraIcon = ymi.ImageProvider.fromImageProvider(const AssetImage('assets/map/camera.png'));
  static final _hazardIcon = ymi.ImageProvider.fromImageProvider(const AssetImage('assets/map/hazard.png'));
  static final _destIcon = ymi.ImageProvider.fromImageProvider(const AssetImage('assets/map/dest.png'));
  static final _placeIcon = ymi.ImageProvider.fromImageProvider(const AssetImage('assets/map/place.png'));
  static final _fuelIcon = ymi.ImageProvider.fromImageProvider(const AssetImage('assets/map/fuel.png'));

  @override
  void initState() {
    super.initState();
    widget.controller._state = this;
    _start();
    _lifecycle = AppLifecycleListener(onResume: _start, onInactive: _stop);
    widget.monitor.addListener(_onMonitor);
  }

  @override
  void didUpdateWidget(covariant YandexDriveMap old) {
    super.didUpdateWidget(old);
    widget.controller._state = this;
    if (old.showTraffic != widget.showTraffic) _traffic?.setTrafficVisible(widget.showTraffic);
    if (old.follow != widget.follow || old.navigating != widget.navigating) _recenter(force: widget.follow);
  }

  @override
  void dispose() {
    widget.monitor.removeListener(_onMonitor);
    _traffic?.removeTrafficListener(this);
    _w?.map.removeCameraListener(this);
    _w?.map.removeInputListener(this);
    _stop();
    _lifecycle.dispose();
    if (widget.controller._state == this) widget.controller._state = null;
    super.dispose();
  }

  void _start() {
    if (_mapkitActive) return;
    _mapkitActive = true;
    ymf.mapkit.onStart();
  }

  void _stop() {
    if (!_mapkitActive) return;
    _mapkitActive = false;
    ymf.mapkit.onStop();
  }

  void _onMapCreated(ym.MapWindow w) {
    _w = w;
    final map = w.map;
    final h = DateTime.now().hour;
    map.nightModeEnabled = h >= 18 || h < 7;
    map.logo.setAlignment(const ym.LogoAlignment(ym.LogoHorizontalAlignment.Left, ym.LogoVerticalAlignment.Top));
    map.addCameraListener(this);
    map.addInputListener(this);
    _traffic = ymf.mapkit.createTrafficLayer(w)
      ..setTrafficVisible(widget.showTraffic)
      ..addTrafficListener(this);
    final root = map.mapObjects;
    _routeCol = root.addCollection();
    _radarCol = root.addCollection();
    _hazardCol = root.addCollection();
    _placeCol = root.addCollection();
    _destCol = root.addCollection();
    _me = root.addPlacemark()..zIndex = 1000;
    _buildRadars();
    _onMonitor();
    final p = widget.monitor.position;
    map.move(ym.CameraPosition(
      p == null ? const ym.Point(latitude: 41.3111, longitude: 69.2797) : ym.Point(latitude: p.latitude, longitude: p.longitude),
      zoom: p == null ? 12 : 16.5,
      azimuth: 0,
      tilt: 0,
    ));
  }

  void _buildRadars() {
    final col = _radarCol;
    if (col == null) return;
    col.clear();
    for (final RadarPoint r in widget.monitor.radars) {
      col.addPlacemark()
        ..geometry = ym.Point(latitude: r.lat, longitude: r.lon)
        ..setIcon(r.isRadar ? _radarIcon : _cameraIcon)
        ..setIconStyle(const ym.IconStyle(scale: 0.55, zIndex: 10));
    }
  }

  void _syncHazards() {
    final col = _hazardCol;
    if (col == null) return;
    final hz = widget.monitor.hazards;
    final hash = Object.hashAll(hz.map((h) => '${h.lat},${h.lon},${h.type}'));
    if (hash == _hazardHash) return;
    _hazardHash = hash;
    col.clear();
    for (final h in hz) {
      final pm = col.addPlacemark()
        ..geometry = ym.Point(latitude: h.lat, longitude: h.lon)
        ..setIcon(_hazardIcon)
        ..setIconStyle(const ym.IconStyle(scale: 0.6, zIndex: 20));
      final l = _TapListener(() => widget.onHazardTap?.call(h));
      _tapListeners.add(l);
      pm.addTapListener(l);
    }
  }

  void _onMonitor() {
    final w = _w;
    final me = _me;
    final m = widget.monitor;
    if (w == null || me == null) return;
    _syncHazards();
    final p = m.position;
    if (p == null) return;
    final asset = m.avatar.asset;
    if (asset != _meAsset) {
      _meAsset = asset;
      me.setIcon(ymi.ImageProvider.fromImageProvider(AssetImage(asset)));
      me.setIconStyle(const ym.IconStyle(
        anchor: math.Point(0.5, 0.5),
        rotationType: ym.RotationType.Rotate,
        flat: true,
        scale: 0.42,
        zIndex: 1000,
      ));
    }
    me.geometry = ym.Point(latitude: p.latitude, longitude: p.longitude);
    final h = m.heading;
    if (h != null) me.direction = h;
    if (!_centeredOnce) {
      _centeredOnce = true;
      _recenter(force: true);
      return;
    }
    _recenter();
  }

  /// Kamera: haydash paytida Yandex Navigator kabi — qiya, harakat yo'nalishida, mashina pastda.
  void _recenter({bool force = false}) {
    final w = _w;
    final p = widget.monitor.position;
    if (w == null || p == null) return;
    if (!widget.follow && !force) return;
    final target = ym.Point(latitude: p.latitude, longitude: p.longitude);
    final cur = w.map.cameraPosition;
    if (widget.navigating || widget.monitor.running) {
      final v = widget.monitor.speedKmh;
      final zoom = v > 90 ? 15.5 : (v > 60 ? 16.2 : 17.0);
      w.focusPoint = ym.ScreenPoint(x: w.width() / 2, y: w.height() * 0.74);
      w.map.move(
        ym.CameraPosition(target, zoom: zoom, azimuth: widget.monitor.heading ?? cur.azimuth, tilt: 58),
        animation: const ym.Animation(type: ym.AnimationType.Linear, duration: 0.9),
      );
    } else {
      w.focusPoint = null;
      w.map.move(
        ym.CameraPosition(target, zoom: force ? math.max(cur.zoom, 15.5) : cur.zoom, azimuth: 0, tilt: 0),
        animation: const ym.Animation(type: ym.AnimationType.Smooth, duration: 0.6),
      );
    }
  }

  void _showRoutes(List<RouteOption> routes, int selected) {
    final col = _routeCol;
    if (col == null) return;
    col.clear();
    _routeLines = [];
    _selectedRoute = selected;
    final ymRoutes = YandexApi.instance.lastRoutes;
    // Avval muqobillar (pastda), keyin tanlangani (ustida).
    final order = [for (var i = 0; i < routes.length; i++) if (i != selected) i, if (routes.isNotEmpty) selected];
    final lines = List<ym.PolylineMapObject?>.filled(routes.length, null);
    for (final i in order) {
      final r = routes[i];
      final line = col.addPolylineWithGeometry(ym.Polyline(r.points.map(YandexApi.point).toList()));
      final isSel = i == selected;
      line
        ..strokeWidth = isSel ? 7 : 5
        ..outlineColor = isSel ? const Color(0xFF0B3D91) : const Color(0x99000000)
        ..outlineWidth = isSel ? 2 : 1
        ..zIndex = isSel ? 50 : 40;
      if (isSel && i < ymRoutes.length && ymRoutes[i].jamSegments.length == r.points.length - 1) {
        // Probka ranglari: yashil — bo'sh, sariq — sekin, qizil — tirbandlik.
        const palette = [
          Color(0xFF3B82F6), // noma'lum
          Color(0xFF22A447), // bo'sh
          Color(0xFFF2B01E), // sekin
          Color(0xFFE5322B), // tirband
          Color(0xFF9B1C1C), // juda tirband
          Color(0xFF333333), // yopiq
        ];
        for (var k = 0; k < palette.length; k++) {
          line.setPaletteColor(palette[k], colorIndex: k);
        }
        line.setStrokeColors(ymRoutes[i].jamSegments.map((j) => switch (j.jamType) {
              ym.JamType.Free => 1,
              ym.JamType.Light => 2,
              ym.JamType.Hard => 3,
              ym.JamType.VeryHard => 4,
              ym.JamType.Blocked => 5,
              _ => 0,
            }).toList());
      } else {
        line.setStrokeColor(isSel ? const Color(0xFF1A73E8) : const Color(0xFF9DB7DD));
      }
      final l = _TapListener(() => widget.onRouteTap?.call(i));
      _tapListeners.add(l);
      line.addTapListener(l);
      lines[i] = line;
    }
    _routeLines = lines.whereType<ym.PolylineMapObject>().toList();
  }

  void _hidePassed(int segmentIndex) {
    final col = _routeCol;
    if (col == null || _routeLines.isEmpty || segmentIndex <= 0) return;
    // Tanlangan marshrut oxirgi qo'shilgan: bosib o'tilgan qismi yashiriladi.
    _routeLines.last.hide(ym.Subpolyline(
      const ym.PolylinePosition(segmentIndex: 0, segmentPosition: 0),
      ym.PolylinePosition(segmentIndex: segmentIndex, segmentPosition: 0),
    ));
  }

  void _showPlaces(List<Place> places) {
    final col = _placeCol;
    if (col == null) return;
    col.clear();
    _places = places;
    for (final pl in places) {
      final c = '${pl.category ?? ''} ${pl.name}'.toLowerCase();
      final isFuel = c.contains('азс') || c.contains('заправ') || c.contains('газ') || c.contains('пропан') ||
          c.contains('метан') || c.contains('zapravka') || c.contains('benzin') || c.contains('fuel');
      final pm = col.addPlacemark()
        ..geometry = YandexApi.point(pl.point)
        ..setIcon(isFuel ? _fuelIcon : _placeIcon)
        ..setIconStyle(const ym.IconStyle(anchor: math.Point(0.5, 1.0), scale: 0.55, zIndex: 60))
        ..setText(pl.name);
      final l = _TapListener(() => widget.onPlaceTap?.call(pl));
      _tapListeners.add(l);
      pm.addTapListener(l);
    }
    if (places.isNotEmpty) _fit(places.map((p) => p.point).toList());
  }

  void _setDestination(GeoPoint? p) {
    final col = _destCol;
    if (col == null) return;
    col.clear();
    if (p == null) return;
    col.addPlacemark()
      ..geometry = YandexApi.point(p)
      ..setIcon(_destIcon)
      ..setIconStyle(const ym.IconStyle(anchor: math.Point(0.5, 1.0), scale: 0.6, zIndex: 70));
  }

  void _fit(List<GeoPoint> pts) {
    final w = _w;
    if (w == null || pts.isEmpty) return;
    var minLa = pts.first.lat, maxLa = minLa, minLo = pts.first.lon, maxLo = minLo;
    for (final p in pts) {
      minLa = math.min(minLa, p.lat);
      maxLa = math.max(maxLa, p.lat);
      minLo = math.min(minLo, p.lon);
      maxLo = math.max(maxLo, p.lon);
    }
    final me = widget.monitor.position;
    if (me != null) {
      minLa = math.min(minLa, me.latitude);
      maxLa = math.max(maxLa, me.latitude);
      minLo = math.min(minLo, me.longitude);
      maxLo = math.max(maxLo, me.longitude);
    }
    const pad = 0.004;
    final box = ym.BoundingBox(
      ym.Point(latitude: minLa - pad, longitude: minLo - pad),
      ym.Point(latitude: maxLa + pad, longitude: maxLo + pad),
    );
    widget.onFollowChanged(false);
    w.focusPoint = null;
    final cp = w.map.cameraPositionForGeometry(ym.Geometry.fromBoundingBox(box), azimuth: 0, tilt: 0);
    w.map.move(cp, animation: const ym.Animation(type: ym.AnimationType.Smooth, duration: 0.7));
  }

  // ---- MapKit tinglovchilari ----
  @override
  void onCameraPositionChanged(
      ym.Map map, ym.CameraPosition cameraPosition, ym.CameraUpdateReason reason, bool finished) {
    _radarCol?.visible = cameraPosition.zoom >= 11;
    if (reason == ym.CameraUpdateReason.Gestures && widget.follow) widget.onFollowChanged(false);
  }

  @override
  void onMapTap(ym.Map map, ym.Point point) {}

  @override
  void onMapLongTap(ym.Map map, ym.Point point) => widget.onLongTap(GeoPoint(point.latitude, point.longitude));

  @override
  void onTrafficChanged(ym.TrafficLevel? trafficLevel) => widget.onTrafficLevel(trafficLevel?.level);

  @override
  void onTrafficLoading() {}

  @override
  void onTrafficExpired() => widget.onTrafficLevel(null);

  @override
  Widget build(BuildContext context) {
    return ymw.YandexMap(onMapCreated: _onMapCreated, platformViewType: ymw.PlatformViewType.Hybrid);
  }

  // Ishlatilmayotgan maydonlar haqida ogohlantirish bo'lmasin.
  int get selectedRoute => _selectedRoute;
  List<Place> get places => _places;
}

class _TapListener implements ym.MapObjectTapListener {
  _TapListener(this.onTap);
  final VoidCallback onTap;

  @override
  bool onMapObjectTap(ym.MapObject mapObject, ym.Point point) {
    onTap();
    return true;
  }
}
