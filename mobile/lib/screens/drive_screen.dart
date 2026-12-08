import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../data/models.dart';
import '../data/radar_db.dart';
import '../services/app_scope.dart';
import '../services/drive_monitor.dart';
import '../services/nav_state.dart';
import '../data/avatars.dart';
import '../map/yandex_api.dart';
import '../map/yandex_drive_map.dart';
import '../nav/models.dart';
import 'assistant_sheet.dart';
import 'nav_widgets.dart';
import '../widgets/common.dart';

/// Toshkent markazi: joylashuv hali aniqlanmaganda xarita shu yerdan ochiladi.
const _defaultCenter = LatLng(41.3111, 69.2797);

/// Haydash ekrani: Google Maps'dagidek to'liq xarita, turgan joy (ko'k nuqta va yo'nalish strelkasi),
/// radar/kamera va xavfli joy belgilari, safar izi; ustida tezlik va ogohlantirishlar.
class DriveScreen extends StatefulWidget {
  const DriveScreen({super.key});

  @override
  State<DriveScreen> createState() => _DriveScreenState();
}

class _DriveScreenState extends State<DriveScreen> {
  final MapController _map = MapController();
  bool _mapReady = false;
  bool _follow = true;
  bool _centeredOnce = false;
  Timer? _clock;
  DriveMonitor? _monitor;
  NavState? _nav;
  List<Marker>? _radarMarkers;

  // Yandex xaritasi
  final YandexMapController _ymap = YandexMapController();
  bool _traffic = true;
  int? _trafficLevel;
  Object? _shownRoutes;
  int _shownSelected = -1;
  Object? _shownPlaces;
  Object? _shownDest;
  int _hiddenSeg = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_monitor != null) return;
    final m = AppScope.of(context).monitor;
    _monitor = m;
    m.addListener(_onMonitor);
    final nav = AppScope.of(context).nav;
    _nav = nav;
    nav.addListener(_onNav);
    final ai = AppScope.of(context).assistant;
    ai.onStartNavigation = _go;
    ai.onStopNavigation = _stopNav;
    // Ilova ochilishi bilan joylashuvga ruxsat so'raladi va xaritada turgan joy ko'rsatiladi.
    WidgetsBinding.instance.addPostFrameCallback((_) => m.showLocation());
  }

  @override
  void dispose() {
    _monitor?.removeListener(_onMonitor);
    _nav?.removeListener(_onNav);
    _clock?.cancel();
    super.dispose();
  }

  void _onMonitor() {
    final m = _monitor;
    final p = m?.position;
    if (m == null || p == null || !_mapReady) return;
    final here = LatLng(p.latitude, p.longitude);
    if (!_centeredOnce) {
      _centeredOnce = true;
      _map.move(here, 17);
      return;
    }
    if (!_follow) return;
    final h = m.heading;
    if (m.running && h != null) {
      // Navigatsiya ko'rinishi: xarita harakat yo'nalishiga buriladi, mashina ekranning pastki qismida.
      final zoom = _map.camera.zoom;
      final mpp = 156543.03392 * math.cos(p.latitude * math.pi / 180) / math.pow(2, zoom);
      final aheadM = _map.camera.nonRotatedSize.height * 0.22 * mpp;
      final c = const Distance().offset(here, aheadM, h);
      _map.moveAndRotate(c, zoom, -h);
    } else {
      _map.moveAndRotate(here, _map.camera.zoom, 0);
    }
  }

  /// Marshrut, qidiruv natijalari va manzilni Yandex xaritasiga uzatish.
  void _onNav() {
    final nav = _nav;
    if (nav == null || !yandexEnabled) return;
    if (!identical(_shownRoutes, nav.routes) || _shownSelected != nav.selected) {
      _shownRoutes = nav.routes;
      _shownSelected = nav.selected;
      _hiddenSeg = -1;
      _ymap.showRoutes(nav.routes, nav.selected);
      if (nav.routes.isNotEmpty && !nav.navigating) _ymap.fitPoints(nav.routes[nav.selected].points);
    }
    if (!identical(_shownPlaces, nav.places)) {
      _shownPlaces = nav.places;
      _ymap.showPlaces(nav.places);
    }
    final d = nav.destination;
    if (!identical(_shownDest, d)) {
      _shownDest = d;
      _ymap.setDestination(d == null ? null : GeoPoint(d.lat!, d.lon!));
    }
    final seg = nav.guide?.segmentIndex ?? -1;
    if (nav.navigating && seg > _hiddenSeg) {
      _hiddenSeg = seg;
      _ymap.hidePassed(seg);
    }
  }

  void _openSearch([String? query]) {
    final nav = AppScope.of(context).nav;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SearchSheet(nav: nav, initialQuery: query),
    );
  }

  Future<void> _go() async {
    final s = AppScope.of(context);
    s.nav.clearPlaces();
    s.nav.startNavigation();
    if (!s.monitor.running) await _toggle();
    if (mounted) setState(() => _follow = true);
    _ymap.recenter();
  }

  Future<void> _stopNav() async {
    final s = AppScope.of(context);
    s.nav.clear();
    if (s.monitor.running) await _toggle();
  }

  /// Xaritada uzoq bosilganda: shu joyga borish yoki xavfli joy deb belgilash.
  Future<void> _longTap(GeoPoint p) async {
    final s = AppScope.of(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.navigation),
              title: const Text("Bu yerga yo'l"),
              onTap: () => Navigator.pop(ctx, 'go'),
            ),
            ListTile(
              leading: const Icon(Icons.warning_amber_rounded, color: AppColors.amber),
              title: const Text('Xavfli joy deb belgilash'),
              onTap: () => Navigator.pop(ctx, 'hazard'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'go') {
      s.nav.choosePlace(Place(name: 'Tanlangan joy', point: p));
    } else if (choice == 'hazard') {
      await _markHazard(LatLng(p.lat, p.lon));
    }
  }

  void _recenter() {
    setState(() => _follow = true);
    if (yandexEnabled) {
      _ymap.recenter();
      return;
    }
    final p = _monitor?.position;
    if (p != null && _mapReady) {
      _map.move(LatLng(p.latitude, p.longitude), math.max(_map.camera.zoom, 16));
    } else {
      _monitor?.showLocation();
    }
  }

  Future<void> _toggle() async {
    final s = AppScope.of(context);
    final m = s.monitor;
    if (m.running) {
      _clock?.cancel();
      final summary = await m.stop();
      s.crash.stop();
      await WakelockPlus.disable();
      if (summary == null || !mounted) return;
      await showDialog<void>(context: context, builder: (_) => _TripSummaryDialog(summary: summary));
    } else {
      final ok = await m.start();
      if (!mounted) return;
      if (!ok) {
        showMessage(context, m.error ?? "Boshlab bo'lmadi", error: true);
        return;
      }
      s.crash.start();
      await WakelockPlus.enable();
      setState(() => _follow = true);
      _recenter();
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  Future<void> _markHazard([LatLng? at]) async {
    final m = AppScope.of(context).monitor;
    final p = m.position;
    final point = at ?? (p == null ? null : LatLng(p.latitude, p.longitude));
    if (point == null) {
      showMessage(context, 'Joylashuv hali aniqlanmadi. Xaritada joyni uzoq bosib belgilashingiz mumkin.', error: true);
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => HazardSheet(point: point),
    );
  }

  Future<void> _hazardTapped(HazardMark h) async {
    final m = AppScope.of(context).monitor;
    final remove = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(h.title),
        content: Text(
          '${h.note.isEmpty ? '' : '${h.note}\n'}'
          'Belgilangan: ${h.at.day.toString().padLeft(2, '0')}.${h.at.month.toString().padLeft(2, '0')}.${h.at.year}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text("O'chirish")),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Yopish')),
        ],
      ),
    );
    if (remove == true) await m.removeHazard(h);
  }

  List<Marker> _buildRadarMarkers(List<RadarPoint> radars) => [
        for (final r in radars)
          Marker(
            point: LatLng(r.lat, r.lon),
            width: 26,
            height: 26,
            child: Container(
              decoration: BoxDecoration(
                color: r.isRadar ? AppColors.red : Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: r.isRadar ? Colors.white : AppColors.red, width: 2),
                boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 3)],
              ),
              child: Icon(Icons.videocam, size: 14, color: r.isRadar ? Colors.white : AppColors.red),
            ),
          ),
      ];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final m = s.monitor;
    _radarMarkers ??= _buildRadarMarkers(m.radars);
    return AnimatedBuilder(
      animation: Listenable.merge([m, s.nav, s.weather]),
      builder: (context, _) {
        final p = m.position;
        final here = p == null ? null : LatLng(p.latitude, p.longitude);
        final dest = s.nav.destination;
        // Xarita och rangda: holat qatoridagi belgilar qora bo'lsin.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark,
          child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  if (yandexEnabled)
                    YandexDriveMap(
                      monitor: m,
                      controller: _ymap,
                      follow: _follow,
                      navigating: s.nav.navigating,
                      showTraffic: _traffic,
                      onFollowChanged: (v) {
                        if (_follow != v && mounted) setState(() => _follow = v);
                      },
                      onLongTap: _longTap,
                      onTrafficLevel: (lv) {
                        if (_trafficLevel != lv && mounted) setState(() => _trafficLevel = lv);
                      },
                      onRouteTap: s.nav.selectRoute,
                      onPlaceTap: (pl) => s.nav.choosePlace(pl),
                      onHazardTap: _hazardTapped,
                    )
                  else
                  FlutterMap(
                    mapController: _map,
                    options: MapOptions(
                      initialCenter: here ?? _defaultCenter,
                      initialZoom: here == null ? 12 : 17,
                      minZoom: 4,
                      maxZoom: 19,
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                      onMapReady: () {
                        _mapReady = true;
                        _onMonitor();
                      },
                      onPositionChanged: (camera, hasGesture) {
                        if (hasGesture && _follow) setState(() => _follow = false);
                      },
                      onLongPress: (_, point) => _markHazard(point),
                    ),
                    children: [
                      // OpenStreetMap xaritasi (kalitsiz). Ko'rilgan joylar telefonda keshlanadi.
                      TileLayer(
                        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'uz.saferoad.safe_road',
                        maxNativeZoom: 19,
                        maxZoom: 20,
                      ),
                      if (m.trail.length > 1)
                        PolylineLayer(
                          polylines: [
                            Polyline(points: List.of(m.trail), strokeWidth: 6, color: const Color(0xCC1A73E8)),
                          ],
                        ),
                      _ZoomGated(minZoom: 11, child: MarkerLayer(markers: _radarMarkers!)),
                      MarkerLayer(
                        markers: [
                          for (final h in m.hazards)
                            Marker(
                              point: LatLng(h.lat, h.lon),
                              width: 34,
                              height: 34,
                              child: GestureDetector(
                                onTap: () => _hazardTapped(h),
                                child: const Icon(Icons.warning_rounded, color: AppColors.amber, size: 34,
                                    shadows: [Shadow(color: Colors.black54, blurRadius: 4)]),
                              ),
                            ),
                        ],
                      ),
                      if (dest != null)
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: LatLng(dest.lat!, dest.lon!),
                              width: 44,
                              height: 44,
                              alignment: Alignment.topCenter,
                              child: const Icon(Icons.location_on, color: AppColors.red, size: 44,
                                  shadows: [Shadow(color: Colors.black54, blurRadius: 4)]),
                            ),
                          ],
                        ),
                      if (here != null && p != null) ...[
                        CircleLayer(
                          circles: [
                            CircleMarker(
                              point: here,
                              radius: p.accuracy.clamp(3, 150).toDouble(),
                              useRadiusInMeter: true,
                              color: const Color(0x221A73E8),
                              borderColor: const Color(0x551A73E8),
                              borderStrokeWidth: 1,
                            ),
                          ],
                        ),
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: here,
                              width: 56,
                              height: 56,
                              child: _CarMarker(asset: m.avatar.asset, heading: m.heading),
                            ),
                          ],
                        ),
                      ],
                      const SimpleAttributionWidget(
                        source: Text('© OpenStreetMap', style: TextStyle(fontSize: 11, color: Colors.black87)),
                        backgroundColor: Color(0xB3FFFFFF),
                      ),
                    ],
                  ),
                  // Yuqorida: ogohlantirish, radar, GPS holati
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (s.nav.navigating && s.nav.guide != null) ...[
                            ManeuverBanner(state: s.nav.guide!),
                            const SizedBox(height: 6),
                            if (s.nav.hazardAhead != null) ...[
                              _Chip(text: s.nav.hazardAhead!, color: const Color(0xFFB45309)),
                              const SizedBox(height: 6),
                            ],
                          ] else if (yandexEnabled && !s.nav.navigating && s.nav.routes.isEmpty && !s.nav.loadingRoute) ...[
                            SearchBarPanel(onOpen: _openSearch),
                            const SizedBox(height: 6),
                          ],
                          if (!yandexEnabled || m.level != AlertLevel.info)
                            _AlertCard(level: m.level, title: m.title, subtitle: m.subtitle),
                          if (m.radarKind != null) ...[
                            const SizedBox(height: 6),
                            _RadarBadge(kind: m.radarKind!, distance: m.radarDistance!, isRadar: m.radarIsRadar),
                          ],
                          if (m.error != null) ...[
                            const SizedBox(height: 6),
                            _Chip(text: m.error!, color: AppColors.red),
                          ] else if (m.running) ...[
                            const SizedBox(height: 6),
                            Align(alignment: Alignment.centerLeft, child: _GpsStatusChip(monitor: m)),
                          ],
                        ],
                      ),
                    ),
                  ),
                  // O'ngda: tugmalar
                  Positioned(
                    right: 10,
                    bottom: 30,
                    child: Column(
                      children: [
                        _MapButton(
                          icon: Icons.auto_awesome,
                          tooltip: 'AI yordamchi',
                          onTap: () => showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            useSafeArea: true,
                            builder: (_) => const AssistantSheet(),
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (yandexEnabled) ...[
                          TrafficButton(
                            on: _traffic,
                            level: _trafficLevel,
                            onTap: () => setState(() => _traffic = !_traffic),
                          ),
                          const SizedBox(height: 10),
                        ],
                        _MapButton(
                          icon: Icons.add_location_alt_outlined,
                          tooltip: 'Xavfli joyni belgilash',
                          onTap: _markHazard,
                        ),
                        const SizedBox(height: 10),
                        _MapButton(
                          icon: _follow ? Icons.my_location : Icons.location_searching,
                          tooltip: 'Turgan joyim',
                          active: _follow,
                          onTap: _recenter,
                        ),
                      ],
                    ),
                  ),
                  // Chapda pastda: tezlik va tavsiya
                  Positioned(
                    left: 10,
                    bottom: 22,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _SpeedBox(
                          speedKmh: m.speedKmh,
                          hot: (m.advisedKmh != null && m.speedKmh > m.advisedKmh! + 3) ||
                              (m.routeSpeedLimitKmh != null && m.speedKmh > m.routeSpeedLimitKmh! + 10),
                        ),
                        if (s.nav.navigating && m.routeSpeedLimitKmh != null) ...[
                          const SizedBox(width: 8),
                          SpeedSign(value: m.routeSpeedLimitKmh!.round(), size: 56),
                        ],
                        if (m.advisedKmh != null) ...[
                          const SizedBox(width: 8),
                          SpeedSign(value: m.advisedKmh, size: 64, pulse: m.speedKmh > m.advisedKmh! + 3),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (s.nav.navigating)
              NavBottomBar(state: s.nav.guide, onStop: _stopNav, onSearch: () => _openSearch('АЗС'))
            else if (yandexEnabled && (s.nav.routes.isNotEmpty || s.nav.loadingRoute || s.nav.routeError != null))
              RoutePanel(nav: s.nav, onGo: _go)
            else if (dest != null || s.nav.pendingQuery != null)
              _DestinationCard(nav: s.nav, here: here),
            if (!s.nav.navigating && !(yandexEnabled && (s.nav.routes.isNotEmpty || s.nav.loadingRoute)))
              _BottomPanel(monitor: m, onToggle: _toggle, onSettings: () => _openSettings(context)),
          ],
          ),
        );
      },
    );
  }

  void _openSettings(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _SettingsSheet(),
    );
  }
}

/// Faqat yetarlicha yaqinlashtirilganda ko'rsatiladi (butun mamlakat ko'rinishida belgilar to'planib qolmasin).
class _ZoomGated extends StatelessWidget {
  const _ZoomGated({required this.minZoom, required this.child});
  final double minZoom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return camera.zoom < minZoom ? const SizedBox.shrink() : child;
  }
}

/// Google Maps'dagi kabi ko'k nuqta; harakatlanayotganda yo'nalish strelkasi.
/// "Men" belgisi: tanlangan mashina rasmi, harakat yo'nalishiga burilgan.
class _CarMarker extends StatelessWidget {
  const _CarMarker({required this.asset, required this.heading});
  final String asset;
  final double? heading;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: (heading ?? 0) * math.pi / 180,
      child: Image.asset(asset, width: 60, height: 60, filterQuality: FilterQuality.medium),
    );
  }
}

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.tooltip, required this.onTap, this.active = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 4,
      child: IconButton(
        tooltip: tooltip,
        iconSize: 26,
        padding: const EdgeInsets.all(12),
        onPressed: onTap,
        icon: Icon(icon, color: active ? const Color(0xFF1A73E8) : Colors.black87),
      ),
    );
  }
}

class _SpeedBox extends StatelessWidget {
  const _SpeedBox({required this.speedKmh, required this.hot});
  final double speedKmh;
  final bool hot;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 84,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: hot ? AppColors.red : Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            speedKmh.round().toString(),
            style: TextStyle(
              fontSize: 34,
              height: 1,
              fontWeight: FontWeight.w900,
              color: hot ? Colors.white : Colors.black,
            ),
          ),
          Text('km/soat', style: TextStyle(fontSize: 12, color: hot ? Colors.white : Colors.black54)),
        ],
      ),
    );
  }
}

class _RadarBadge extends StatelessWidget {
  const _RadarBadge({required this.kind, required this.distance, required this.isRadar});
  final String kind;
  final double distance;
  final bool isRadar;

  @override
  Widget build(BuildContext context) {
    final fg = isRadar ? Colors.white : Colors.black;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isRadar ? AppColors.red : Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)],
      ),
      child: Row(
        children: [
          Icon(Icons.videocam, color: fg),
          const SizedBox(width: 10),
          Text('$kind ${distance.round()} m', style: TextStyle(color: fg, fontSize: 20, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
      child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 13)),
    );
  }
}

/// GPS holati: aniqlik, yo'nalish va eng yaqin radar — radar nima uchun aytilmayotganini tushunish uchun.
class _GpsStatusChip extends StatelessWidget {
  const _GpsStatusChip({required this.monitor});
  final DriveMonitor monitor;

  @override
  Widget build(BuildContext context) {
    final m = monitor;
    final acc = m.gpsAccuracy;
    final near = m.nearestRadarM;
    final parts = <String>[
      acc == null ? 'GPS kutilmoqda' : 'GPS ±${acc.round()} m',
      if (!m.headingKnown) "yo'nalish: yuring",
      if (near != null)
        'eng yaqin radar/kamera ${near < 1000 ? '${near.round()} m' : '${(near / 1000).toStringAsFixed(1)} km'}',
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: const Color(0xCC111317), borderRadius: BorderRadius.circular(8)),
      child: Text(
        parts.join(' · '),
        style: TextStyle(color: acc != null && acc > 30 ? AppColors.amber : Colors.white, fontSize: 12),
      ),
    );
  }
}

class _AlertCard extends StatelessWidget {
  const _AlertCard({required this.level, required this.title, required this.subtitle});

  final AlertLevel level;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final bg = switch (level) {
      AlertLevel.danger => AppColors.red,
      AlertLevel.warn => AppColors.amber,
      AlertLevel.info => const Color(0xF01D2D4A),
    };
    final fg = level == AlertLevel.warn ? Colors.black : Colors.white;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: TextStyle(color: fg, fontSize: 18, fontWeight: FontWeight.w800, height: 1.15)),
          const SizedBox(height: 3),
          Text(subtitle, style: TextStyle(color: fg, fontSize: 13)),
        ],
      ),
    );
  }
}

/// Tashqi ilovadan (Telegram va b.) kelgan yoki tanlangan manzil.
class _DestinationCard extends StatelessWidget {
  const _DestinationCard({required this.nav, required this.here});
  final NavState nav;
  final LatLng? here;

  @override
  Widget build(BuildContext context) {
    final d = nav.destination;
    String sub;
    if (d == null) {
      sub = "Manzil: ${nav.pendingQuery}";
    } else if (here == null) {
      sub = 'Joylashuvingiz aniqlanmoqda';
    } else {
      final km = const Distance().as(LengthUnit.Meter, here!, LatLng(d.lat!, d.lon!)) / 1000;
      sub = "To'g'ri chiziq bo'yicha ${km < 10 ? km.toStringAsFixed(1) : km.round()} km";
    }
    return Container(
      color: AppColors.panel,
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
      child: Row(
        children: [
          const Icon(Icons.location_on, color: AppColors.red, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d?.label ?? (d == null ? 'Manzil' : 'Yuborilgan lokatsiya'),
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                Text(sub, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
              ],
            ),
          ),
          IconButton(tooltip: 'Bekor qilish', onPressed: nav.clear, icon: const Icon(Icons.close)),
        ],
      ),
    );
  }
}

class _BottomPanel extends StatelessWidget {
  const _BottomPanel({required this.monitor, required this.onToggle, required this.onSettings});
  final DriveMonitor monitor;
  final VoidCallback onToggle;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final m = monitor;
    return Container(
      color: AppColors.background,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (m.running)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _mini('Masofa', '${(m.distanceM / 1000).toStringAsFixed(1)} km'),
                  _mini('Vaqt', formatDuration(m.elapsed)),
                  _mini('Baho', '${m.score}'),
                  _mini('Ogohlantirish', '${m.warnings + m.dangerous}'),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                    backgroundColor: m.running ? AppColors.red : AppColors.amber,
                    foregroundColor: m.running ? Colors.white : Colors.black,
                  ),
                  onPressed: onToggle,
                  icon: Icon(m.running ? Icons.stop : Icons.play_arrow),
                  label: Text(
                    m.running ? 'Safarni tugatish' : 'Haydashni boshlash',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filledTonal(
                tooltip: 'Sozlamalar va safar jurnali',
                iconSize: 28,
                padding: const EdgeInsets.all(13),
                onPressed: onSettings,
                icon: const Icon(Icons.tune),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mini(String label, String value) => Column(
        children: [
          Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          Text(label, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        ],
      );
}

/// Sozlamalar: transport, yo'l holati, radar rejimi, ovozni sinash, safar ko'rsatkichlari va jurnali.
class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet();

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final m = s.monitor;
    return AnimatedBuilder(
      animation: m,
      builder: (context, _) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          const Text('Sozlamalar', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          const Text('Mashinangiz', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('${m.avatar.title}${m.avatar.models.isEmpty ? '' : ' (${m.avatar.models})'}',
              style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          const SizedBox(height: 8),
          SizedBox(
            height: 92,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final a in carAvatars)
                  GestureDetector(
                    onTap: () async {
                      await s.store.setAvatar(a.id);
                      m.refresh();
                      if (mounted) setState(() {});
                    },
                    child: Container(
                      width: 76,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8E98A3),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: a.id == s.store.avatarId ? AppColors.amber : Colors.transparent,
                          width: 3,
                        ),
                      ),
                      child: Image.asset(a.asset, fit: BoxFit.contain),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              s.weather.current?.dangerous == true ? Icons.ac_unit : Icons.wb_sunny_outlined,
              color: s.weather.current?.dangerous == true ? AppColors.amber : AppColors.muted,
            ),
            title: Text("Yo'l holati: ${s.weather.current?.label ?? 'aniqlanmoqda'}"),
            subtitle: const Text(
              "Ob-havoga qarab avtomatik aniqlanadi: muz, qor yoki yomg'ir bo'lsa xavfsiz tezlik kamayadi.",
              style: TextStyle(fontSize: 12),
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: s.store.radarMode,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Radar va kamera ogohlantirishi',
              helperText: m.radars.isEmpty
                  ? 'Radarlar bazasi yuklanmadi'
                  : "Bazada ${m.radars.length} ta joy (IIV ro'yxati, 2025-yil yanvar)",
            ),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('Radar va kameralar')),
              DropdownMenuItem(value: 'radar', child: Text('Faqat radarlar')),
              DropdownMenuItem(value: 'off', child: Text("O'chiq")),
            ],
            onChanged: (v) async {
              if (v == null) return;
              await s.store.setRadarMode(v);
              if (mounted) setState(() {});
            },
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => s.alerts.voice('radar100', fallbackText: 'Yuz metrdan keyin radar'),
            icon: const Icon(Icons.volume_up),
            label: const Text('Ovozni sinash: «Yuz metrdan keyin radar»'),
          ),
          const Text(
            'Eshitilmasa, telefonning media ovozini (musiqa ovozini) baland qiling.',
            style: TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          if (!yandexEnabled)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(
                "Probka, qidiruv va marshrut Yandex xaritasi kaliti qo'shilgach ishlaydi.",
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ),
          const SizedBox(height: 18),
          Text(m.running ? 'Joriy safar' : 'Oxirgi safar', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: StatTile(label: 'Haydash bahosi', value: '${m.score}')),
              const SizedBox(width: 8),
              Expanded(child: StatTile(label: 'Masofa', value: '${(m.distanceM / 1000).toStringAsFixed(2)} km')),
              const SizedBox(width: 8),
              Expanded(child: StatTile(label: 'Eng yuqori', value: '${m.maxSpeedKmh.round()} km/soat')),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: StatTile(label: 'Ogohlantirish', value: '${m.warnings}')),
              const SizedBox(width: 8),
              Expanded(child: StatTile(label: 'Xavfli holat', value: '${m.dangerous}')),
              const SizedBox(width: 8),
              Expanded(child: StatTile(label: 'Xavfli joylar', value: '${m.hazards.length}')),
            ],
          ),
          if (m.events.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('Safar jurnali', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            for (final e in m.events.reversed.take(10))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.circle, size: 12, color: _eventColor(e.kind)),
                title: Text(e.message),
                subtitle: Text(
                  '${TimeOfDay.fromDateTime(e.happenedAt).format(context)}'
                  '${e.speedKmh != null ? ', ${e.speedKmh!.round()} km/soat' : ''}',
                ),
              ),
          ],
          const SizedBox(height: 12),
          const Text(
            "Telefonni ushlagichga mahkamlang. Ilova ovoz va tebranish bilan ogohlantiradi, yo'lda ekranga qaramang. "
            "Xavfli joyni belgilash uchun xaritada joyni uzoq bosing yoki o'ngdagi tugmani bosing. "
            "Xarita uchun internet kerak; radar, burilish va boshqa ogohlantirishlar internetsiz ishlaydi.",
            style: TextStyle(color: AppColors.muted, fontSize: 13),
          ),
        ],
      ),
    );
  }

  static Color _eventColor(String kind) {
    if (kind == 'skid_risk' || kind == 'rollover_risk' || kind == 'crash_detected') return AppColors.red;
    if (kind == 'warning' || kind == 'zone_speeding') return AppColors.amber;
    return AppColors.blue;
  }
}

class _TripSummaryDialog extends StatelessWidget {
  const _TripSummaryDialog({required this.summary});

  final TripSummary summary;

  @override
  Widget build(BuildContext context) {
    Widget row(String a, String b) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [Expanded(child: Text(a)), Text(b, style: const TextStyle(fontWeight: FontWeight.w700))]),
        );
    return AlertDialog(
      title: const Text('Safar yakuni'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row('Haydash bahosi', '${summary.score} / 100'),
          row('Masofa', '${(summary.distanceM / 1000).toStringAsFixed(2)} km'),
          row('Vaqt', formatDuration(Duration(seconds: summary.durationS))),
          row("O'rtacha tezlik", '${summary.avgSpeedKmh.round()} km/soat'),
          row('Eng yuqori tezlik', '${summary.maxSpeedKmh.round()} km/soat'),
          row('Ogohlantirishlar', '${summary.warnings}'),
          row('Xavfli holatlar', '${summary.dangerousEvents}'),
        ],
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Yopish'))],
    );
  }
}

/// Xavfli joyni belgilash: turi va izoh. Telefonda saqlanadi, xaritada ko'rinadi va
/// keyingi safar shu joyga yaqinlashganda ogohlantiriladi.
class HazardSheet extends StatefulWidget {
  const HazardSheet({super.key, required this.point});
  final LatLng point;

  @override
  State<HazardSheet> createState() => _HazardSheetState();
}

class _HazardSheetState extends State<HazardSheet> {
  String _type = hazardTypes.keys.first;
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final m = AppScope.of(context).monitor;
    await m.addHazard(HazardMark(
      lat: widget.point.latitude,
      lon: widget.point.longitude,
      type: _type,
      note: _text.text.trim(),
      at: DateTime.now(),
    ));
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(const SnackBar(content: Text('Xavfli joy xaritaga belgilandi.')));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Xavfli joyni belgilash', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text(
              "Joy telefonda saqlanadi. Keyingi safarlarda shu joyga yaqinlashganda ilova ogohlantiradi.",
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in hazardTypes.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _type == e.key,
                    onSelected: (_) => setState(() => _type = e.key),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              maxLength: 200,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Izoh (ixtiyoriy)', hintText: "Masalan: o'ng bo'lakda katta chuqur"),
            ),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: _save,
              child: const Text('Saqlash'),
            ),
          ],
        ),
      ),
    );
  }
}
