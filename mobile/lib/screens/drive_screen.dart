import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/curve_announcer.dart';
import '../core/curve_detector.dart';
import '../core/road_weather.dart';
import '../core/road_info.dart';
import '../data/avatars.dart';
import '../data/models.dart';
import '../services/app_scope.dart';
import '../services/drive_monitor.dart';
import '../services/road_service.dart';
import '../widgets/common.dart';
import '../widgets/road_widgets.dart';

/// Toshkent markazi: joylashuv hali aniqlanmaganda xarita shu yerdan ochiladi.
const _defaultCenter = LatLng(41.3111, 69.2797);

/// Haydash ekrani: tepada — keyingi burilish (shakli, masofasi, tavsiya tezlik) va oldingi 1,5 km
/// lentasi, o'rtada — qorong'i xarita va oldindagi yo'l chizig'i, pastda — tezlik va yo'l ma'lumoti.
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_monitor != null) return;
    final m = AppScope.of(context).monitor;
    _monitor = m;
    m.addListener(_onMonitor);
    WidgetsBinding.instance.addPostFrameCallback((_) => m.showLocation());
  }

  @override
  void dispose() {
    _monitor?.removeListener(_onMonitor);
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
      _map.move(here, 16);
      return;
    }
    if (!_follow) return;
    final h = m.heading;
    if (h != null && (m.running || m.speedKmh > 5)) {
      // Navigatsiya ko'rinishi: xarita harakat yo'nalishiga buriladi, mashina ekranning pastrog'ida.
      final zoom = _map.camera.zoom;
      final mpp = 156543.03392 * math.cos(p.latitude * math.pi / 180) / math.pow(2, zoom);
      final aheadM = _map.camera.nonRotatedSize.height * 0.18 * mpp;
      final c = const Distance().offset(here, aheadM, h);
      _map.moveAndRotate(c, zoom, -h);
    } else {
      _map.moveAndRotate(here, _map.camera.zoom, 0);
    }
  }

  void _recenter() {
    setState(() => _follow = true);
    final p = _monitor?.position;
    if (p != null && _mapReady) {
      _map.move(LatLng(p.latitude, p.longitude), math.max(_map.camera.zoom, 15.5));
      _onMonitor();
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
      await showDialog<void>(context: context, builder: (_) => _TripSummaryDialog(summary: summary, curves: m.curvesPassed));
    } else {
      final ok = await m.start();
      if (!mounted) return;
      if (!ok) {
        showMessage(context, m.error ?? "Boshlab bo'lmadi", error: true);
        return;
      }
      s.crash.start();
      await WakelockPlus.enable();
      _recenter();
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.panel,
      builder: (_) => const _SettingsSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final m = s.monitor;
    return AnimatedBuilder(
      animation: Listenable.merge([m, s.road, s.weather]),
      builder: (context, _) {
        final p = m.position;
        final here = p == null ? null : LatLng(p.latitude, p.longitude);
        final a = m.ahead;
        final danger = m.level == AlertLevel.danger;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Stack(
            children: [
              FlutterMap(
                mapController: _map,
                options: MapOptions(
                  initialCenter: here ?? _defaultCenter,
                  initialZoom: here == null ? 12 : 16,
                  minZoom: 4,
                  maxZoom: 19,
                  backgroundColor: AppColors.background,
                  interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                  onMapReady: () {
                    _mapReady = true;
                    _onMonitor();
                  },
                  onPositionChanged: (camera, hasGesture) {
                    if (hasGesture && _follow) setState(() => _follow = false);
                  },
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'uz.saferoad.safe_road',
                    maxNativeZoom: 19,
                    maxZoom: 20,
                    tileBuilder: darkModeTileBuilder,
                  ),
                  if (a != null && a.path.length > 1)
                    PolylineLayer(
                      polylines: [
                        Polyline(
                          points: a.path,
                          strokeWidth: 16,
                          color: AppColors.cyan.withValues(alpha: 0.18),
                          strokeCap: StrokeCap.round,
                          strokeJoin: StrokeJoin.round,
                        ),
                        Polyline(
                          points: a.path,
                          strokeWidth: 5,
                          color: AppColors.cyan,
                          strokeCap: StrokeCap.round,
                          strokeJoin: StrokeJoin.round,
                        ),
                        for (final c in a.curves)
                          if (c.curve.severity >= 1)
                            Polyline(
                              points: a.slice(c.startM, c.endM),
                              strokeWidth: 9,
                              color: AppColors.severity(c.curve.severity),
                              borderStrokeWidth: 2,
                              borderColor: Colors.black,
                              strokeCap: StrokeCap.round,
                              strokeJoin: StrokeJoin.round,
                            ),
                      ],
                    ),
                  if (a != null)
                    MarkerLayer(
                      markers: [
                        for (final c in a.curves)
                          if (c.curve.severity >= 1 && c.advised != null)
                            Marker(
                              point: LatLng(c.apexLat, c.apexLon),
                              width: 44,
                              height: 30,
                              rotate: true,
                              child: _CurveBadge(value: c.advised!, color: AppColors.severity(c.curve.severity)),
                            ),
                      ],
                    ),
                  if (here != null && p != null)
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: here,
                          width: 60,
                          height: 60,
                          child: Transform.rotate(
                            angle: (m.heading ?? 0) * math.pi / 180,
                            child: Image.asset(m.avatar.asset, width: 60, height: 60, filterQuality: FilterQuality.medium),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              // Xavf: butun ekran chetida qizil hoshiya.
              if (danger)
                IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(border: Border.all(color: AppColors.red, width: 8)),
                  ),
                ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _TopCard(monitor: m, road: s.road),
                      const SizedBox(height: 8),
                      _StatusRow(monitor: m, road: s.road),
                      const Spacer(),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _MapButton(icon: Icons.tune, tooltip: 'Sozlamalar', onTap: _openSettings),
                          const SizedBox(width: 8),
                          _MapButton(
                            icon: _follow ? Icons.navigation : Icons.my_location,
                            tooltip: 'Turgan joyim',
                            onTap: _recenter,
                            active: !_follow,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _BottomPanel(monitor: m, onToggle: _toggle),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CurveBadge extends StatelessWidget {
  const _CurveBadge({required this.value, required this.color});
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0xFF060A10),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: color, width: 2.5),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
          ),
          child: Text('$value', style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 14)),
        ),
      );
}

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.tooltip, required this.onTap, this.active = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: AppColors.glass,
          shape: const CircleBorder(side: BorderSide(color: AppColors.line)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 50,
              height: 50,
              child: Icon(icon, color: active ? AppColors.cyan : Colors.white, size: 24),
            ),
          ),
        ),
      );
}

BoxDecoration _glass({Color border = AppColors.line, double width = 1}) => BoxDecoration(
      color: AppColors.glass,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: border, width: width),
      boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(0, 6))],
    );

/// Tepadagi karta: keyingi burilish yoki holat.
class _TopCard extends StatelessWidget {
  const _TopCard({required this.monitor, required this.road});
  final DriveMonitor monitor;
  final RoadService road;

  @override
  Widget build(BuildContext context) {
    final m = monitor;
    final a = m.ahead;
    final lvl = m.level;
    final border = lvl == AlertLevel.danger
        ? AppColors.red
        : lvl == AlertLevel.warn
            ? AppColors.orange
            : AppColors.line;
    Widget body;
    if (m.error != null) {
      body = _message(Icons.gps_off, AppColors.red, 'GPS ishlamayapti', m.error!);
    } else if (m.position == null) {
      body = _message(Icons.satellite, AppColors.cyan, 'GPS signali kutilmoqda', 'Ochiq joyda bir necha soniya kuting.',
          spinner: true);
    } else if (a == null) {
      if (road.status == RoadDataStatus.loading || road.status == RoadDataStatus.idle) {
        body = _message(Icons.map_outlined, AppColors.cyan, "Yo'l xaritasi yuklanmoqda…",
            "Oldingi 2,5 km dagi yo'llar internetdan olinmoqda.", spinner: true);
      } else if (road.status == RoadDataStatus.offline) {
        body = _message(Icons.wifi_off, AppColors.orange, "Internet yo'q",
            "${road.message ?? ''}\nHozircha burilish GPS izidan kuzatiladi.");
      } else {
        body = _message(Icons.alt_route, AppColors.muted, "Yo'l aniqlanmadi",
            "Yo'lga chiqing va harakatlaning — yo'l avtomatik aniqlanadi.");
      }
    } else {
      body = _CurveBody(monitor: m);
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: _glass(border: border, width: lvl == AlertLevel.info ? 1 : 2.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (lvl != AlertLevel.info && m.title.isNotEmpty) ...[
            _AlertBar(level: lvl, title: m.title, subtitle: m.subtitle),
            const SizedBox(height: 8),
          ],
          body,
        ],
      ),
    );
  }

  static Widget _message(IconData icon, Color color, String title, String text, {bool spinner = false}) {
    return Row(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(16)),
          child: spinner
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: CircularProgressIndicator(strokeWidth: 3, color: color),
                )
              : Icon(icon, color: color, size: 30),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(text.trim(), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
            ],
          ),
        ),
      ],
    );
  }
}

class _AlertBar extends StatelessWidget {
  const _AlertBar({required this.level, required this.title, required this.subtitle});
  final AlertLevel level;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final danger = level == AlertLevel.danger;
    final c = danger ? AppColors.red : AppColors.orange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(danger ? Icons.warning_rounded : Icons.speed, color: Colors.black, size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 2,
                    style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 15, height: 1.15)),
                if (subtitle.isNotEmpty)
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.black87, fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Keyingi burilish: shakli, masofasi, nomi, tavsiya tezlik; ostida 1,5 km lenta va keyingilari.
class _CurveBody extends StatelessWidget {
  const _CurveBody({required this.monitor});
  final DriveMonitor monitor;

  @override
  Widget build(BuildContext context) {
    final m = monitor;
    final a = m.ahead!;
    final compact = MediaQuery.sizeOf(context).width < 380;
    final cur = m.currentCurve;
    final next = m.nextCurve;
    // Burilishning ichida bo'lsak va keyingisi uzoq bo'lsa — joriy burilish ko'rsatiladi.
    final inCurve = cur != null && cur.curve.severity >= 1 && (next == null || next.startM > 150);
    final show = inCurve ? cur : next;
    final glyph = compact ? 74.0 : 88.0;
    Widget hero;
    if (show == null) {
      hero = Row(
        children: [
          CurveGlyph(points: const [], color: AppColors.green, size: glyph),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text("To'g'ri yo'l",
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: AppColors.green)),
                ),
                Text(
                  "Oldingi ${formatDistance(a.length)} da keskin burilish yo'q",
                  style: const TextStyle(color: AppColors.muted, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      );
    } else {
      final c = show.curve;
      final col = AppColors.severity(c.severity);
      hero = Row(
        children: [
          CurveGlyph(points: CurveGlyph.sliceFor(a.pts, c), color: col, size: glyph),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    inCurve ? 'Burilishdasiz' : formatDistance(show.startM),
                    style: TextStyle(
                      fontSize: inCurve ? 26 : 36,
                      fontWeight: FontWeight.w900,
                      height: 1.05,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Text(
                  curveTitle(c),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: compact ? 15 : 17, fontWeight: FontWeight.w800, color: col, height: 1.1),
                ),
                const SizedBox(height: 2),
                Text(
                  'R ${c.radius.round()} m · ${c.turnDeg.round()}°${c.seriesNext ? ' · ketma-ket' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Column(
            children: [
              SpeedSign(value: show.advised, size: compact ? 58 : 70, pulse: true),
              const SizedBox(height: 3),
              const Text('tavsiya', style: TextStyle(fontSize: 11, color: AppColors.muted)),
            ],
          ),
        ],
      );
    }
    final later = <CurveView>[
      for (final c in a.curves)
        if (!identical(c, show) && c.startM > (show?.startM ?? 0) && c.curve.severity >= 1) c,
    ].take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        hero,
        const SizedBox(height: 10),
        RoadStrip(curves: a.curves, length: a.length),
        if (later.isNotEmpty && m.level == AlertLevel.info) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              const Text('Keyin:', style: TextStyle(color: AppColors.muted, fontSize: 12)),
              const SizedBox(width: 6),
              for (final c in later) ...[
                _NextChip(view: c),
                const SizedBox(width: 5),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _NextChip extends StatelessWidget {
  const _NextChip({required this.view});
  final CurveView view;

  @override
  Widget build(BuildContext context) {
    final col = AppColors.severity(view.curve.severity);
    return Flexible(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: col.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: col.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(view.curve.left ? Icons.turn_left : Icons.turn_right, size: 16, color: col),
            const SizedBox(width: 3),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${formatDistance(view.startM)}${view.advised == null ? '' : ' · ${view.advised}'}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.monitor, required this.road});
  final DriveMonitor monitor;
  final RoadService road;

  @override
  Widget build(BuildContext context) {
    final m = monitor;
    final acc = m.gpsAccuracy;
    final gpsOk = acc != null && acc <= 20;
    final online = road.status == RoadDataStatus.ready;
    return Row(
      children: [
        _Pill(
          icon: gpsOk ? Icons.gps_fixed : Icons.gps_not_fixed,
          text: acc == null ? 'GPS' : 'GPS ±${acc.round()} m',
          color: gpsOk ? AppColors.green : AppColors.orange,
        ),
        const SizedBox(width: 6),
        _Pill(
          icon: online ? Icons.cloud_done : (road.loading ? Icons.cloud_download : Icons.cloud_off),
          text: online ? 'Yo\'l xaritasi' : (road.loading ? 'Yuklanmoqda' : 'Internet yo\'q'),
          color: online ? AppColors.cyan : (road.loading ? AppColors.muted : AppColors.orange),
        ),
        const Spacer(),
        const Text('© OpenStreetMap', style: TextStyle(fontSize: 10, color: Colors.white70)),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.text, required this.color});
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.glass,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      );
}

/// Ob-havo qisqa: "Sovuq −8°C".
String _weatherShort(RoadWeather w) {
  final t = '${w.temperature.round()}°C';
  switch (w.surfaceId) {
    case 'ice':
      return 'Muz xavfi $t';
    case 'snow':
      return 'Qor $t';
    case 'wet':
      return w.label.startsWith('Sovuq') ? 'Sovuq $t' : "Ho'l yo'l $t";
    default:
      return w.label.startsWith('Tuman') ? 'Tuman $t' : 'Quruq $t';
  }
}

class _BottomPanel extends StatelessWidget {
  const _BottomPanel({required this.monitor, required this.onToggle});
  final DriveMonitor monitor;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final m = monitor;
    final a = m.ahead;
    final speed = m.speedKmh.round();
    final target = m.currentCurve?.advised ?? m.nextCurve?.advised;
    final speedColor = m.level == AlertLevel.danger
        ? AppColors.red
        : (target != null && speed > target + 5)
            ? AppColors.orange
            : AppColors.green;
    final w = AppScope.of(context).weather.current;
    final g = m.grade;
    final chips = <Widget>[
      if (a != null) ...[
        InfoChip(
          icon: Icons.texture,
          text: a.surfaceLabel,
          color: a.surfaceKind == SurfaceKind.gravel || a.surfaceKind == SurfaceKind.dirt ? AppColors.orange : null,
        ),
        if (a.maxSpeed != null) InfoChip(icon: Icons.speed, text: 'Cheklov ${a.maxSpeed}'),
      ],
      if (w != null)
        InfoChip(
          icon: w.dangerous ? Icons.ac_unit : (w.surfaceId == 'wet' ? Icons.water_drop : Icons.wb_sunny_outlined),
          text: _weatherShort(w),
          color: w.dangerous ? AppColors.red : (w.surfaceId == 'wet' ? AppColors.yellow : null),
        ),
      if (g != null && a != null && (g.nowGrade * 100).round().abs() >= 4)
        InfoChip(
          icon: g.nowGrade < 0 ? Icons.trending_down : Icons.trending_up,
          text: g.label,
          color: g.nowGrade <= -0.06 ? AppColors.orange : null,
        ),
      if (a != null && a.roundaboutAtM != null && a.roundaboutAtM! < 1000)
        InfoChip(icon: Icons.loop, text: 'Halqa ${formatDistance(a.roundaboutAtM!)}', color: AppColors.yellow),
      if (a != null && a.unpavedAtM != null)
        InfoChip(
          icon: Icons.warning_amber_rounded,
          text: '${a.unpavedKind == SurfaceKind.dirt ? 'Tuproq' : "Shag'al"} ${formatDistance(a.unpavedAtM!)}',
          color: AppColors.orange,
        ),
      if (a != null && a.bridgeAtM != null) InfoChip(icon: Icons.water, text: "Ko'prik ${formatDistance(a.bridgeAtM!)}"),
      if (a != null && a.lanes != null) InfoChip(icon: Icons.view_week_outlined, text: '${a.lanes} qator'),
    ];
    final sub = m.running
        ? '${formatDuration(m.elapsed)} · ${(m.distanceM / 1000).toStringAsFixed(1)} km · ${m.curvesPassed} burilish'
        : (a?.roadType ?? 'Oldindagi burilishlarni oldindan aytadi');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _glass(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SpeedDial(speed: speed, color: speedColor, size: 80),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a?.roadTitle ?? (m.running ? "Yo'l aniqlanmoqda" : 'Safe Road'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                    Text(sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                    const SizedBox(height: 7),
                    SizedBox(
                      height: 28,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: chips.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 6),
                        itemBuilder: (_, i) => chips[i],
                      ),
                    ),
                  ],
                ),
              ),
              if (m.running) ...[
                const SizedBox(width: 8),
                Material(
                  color: AppColors.red.withValues(alpha: 0.15),
                  shape: const CircleBorder(side: BorderSide(color: AppColors.red, width: 2)),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onToggle,
                    child: const SizedBox(
                      width: 56,
                      height: 56,
                      child: Icon(Icons.stop_rounded, color: AppColors.red, size: 32, semanticLabel: "To'xtatish"),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (!m.running) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 54,
              child: FilledButton.icon(
                onPressed: onToggle,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.cyan,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 30),
                label: const Text('Safarni boshlash', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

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
    final voiceReady = s.alerts.hasClips(const ['d300', 'turn_r2', 'speed', 'n40']);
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
          Text(
            '${m.avatar.title}${m.avatar.models.isEmpty ? '' : ' (${m.avatar.models})'} — '
            'xavfsiz tezlik shu transport turi uchun hisoblanadi',
            style: const TextStyle(color: AppColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 88,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final av in carAvatars)
                  GestureDetector(
                    onTap: () async {
                      await s.store.setAvatar(av.id);
                      m.refresh();
                      if (mounted) setState(() {});
                    },
                    child: Container(
                      width: 72,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        color: AppColors.panel2,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: av.id == s.store.avatarId ? AppColors.cyan : AppColors.line, width: 2.5),
                      ),
                      child: Image.asset(av.asset, fit: BoxFit.contain),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: s.alerts.enabled,
            title: const Text('Ovozli xabarlar'),
            subtitle: Text(
              voiceReady
                  ? "Burilish, masofa va tavsiya tezlik o'zbekcha aytiladi."
                  : "Hozircha signal va «Tezlikni pasaytiring» ovozi; to'liq iboralar keyingi versiyada.",
              style: const TextStyle(fontSize: 12),
            ),
            onChanged: (v) async {
              s.alerts.enabled = v;
              await s.store.setVoiceEnabled(v);
              if (mounted) setState(() {});
            },
          ),
          OutlinedButton.icon(
            onPressed: () => s.alerts.say(CurveAnnouncer.introPhrase([
              CurveView(
                curve: _demoCurve,
                apexLat: 0,
                apexLon: 0,
                advised: 40,
                limitKmh: 55,
                rollsFirst: false,
                surfaceName: '',
              ),
            ], 60)),
            icon: const Icon(Icons.volume_up),
            label: const Text('Ovozni sinash'),
          ),
          const Text(
            'Eshitilmasa, telefonning media (musiqa) ovozini baland qiling.',
            style: TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              s.weather.current?.dangerous == true ? Icons.ac_unit : Icons.wb_sunny_outlined,
              color: s.weather.current?.dangerous == true ? AppColors.amber : AppColors.muted,
            ),
            title: Text("Yo'l holati: ${s.weather.current?.label ?? 'aniqlanmoqda'}"),
            subtitle: const Text(
              "Ob-havodan avtomatik: muz, qor yoki yomg'ir bo'lsa tavsiya tezlik kamayadi.",
              style: TextStyle(fontSize: 12),
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.map_outlined, color: AppColors.muted),
            title: Text("Yo'l xaritasi: ${s.road.wayCount} ta yo'l telefonda"),
            subtitle: const Text(
              "OpenStreetMap'dan internet orqali olinadi va saqlanadi: shu yo'ldan qayta yurganda internetsiz ham ishlaydi.",
              style: TextStyle(fontSize: 12),
            ),
          ),
          const SizedBox(height: 12),
          Text(m.running ? 'Joriy safar' : 'Oxirgi safar', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: StatTile(label: 'Haydash bahosi', value: '${m.score}')),
              const SizedBox(width: 8),
              Expanded(child: StatTile(label: 'Masofa', value: '${(m.distanceM / 1000).toStringAsFixed(1)} km')),
              const SizedBox(width: 8),
              Expanded(child: StatTile(label: 'Burilishlar', value: '${m.curvesPassed}')),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: StatTile(label: 'Eng yuqori', value: '${m.maxSpeedKmh.round()} km/soat')),
              const SizedBox(width: 8),
              Expanded(child: StatTile(label: 'Ogohlantirish', value: '${m.warnings}')),
              const SizedBox(width: 8),
              Expanded(child: StatTile(label: 'Xavfli holat', value: '${m.dangerous}')),
            ],
          ),
          if (m.events.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('Safar jurnali', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            for (final e in m.events.reversed.take(12))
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
            "Telefonni ushlagichga mahkamlang va safarni boshlang. Ilova oldindagi burilishni, uning keskinligini "
            "va qaysi tezlikda o'tish kerakligini oldindan aytadi. Yo'l xaritasi uchun internet kerak.",
            style: TextStyle(color: AppColors.muted, fontSize: 13),
          ),
        ],
      ),
    );
  }

  static Color _eventColor(String kind) {
    if (kind == 'skid_risk' || kind == 'rollover_risk' || kind == 'crash_detected') return AppColors.red;
    if (kind == 'warning') return AppColors.amber;
    return AppColors.blue;
  }
}

/// Ovozni sinash uchun namunaviy burilish: 300 m dan keyin o'ngga keskin.
final _demoCurve = RoadCurve(startM: 300, endM: 360, apexM: 330, radius: 60, turnDeg: 80, left: false, severity: 2);

class _TripSummaryDialog extends StatelessWidget {
  const _TripSummaryDialog({required this.summary, required this.curves});

  final TripSummary summary;
  final int curves;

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
          row("O'tilgan burilishlar", '$curves'),
          row('Ogohlantirishlar', '${summary.warnings}'),
          row('Xavfli holatlar', '${summary.dangerousEvents}'),
        ],
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Yopish'))],
    );
  }
}
