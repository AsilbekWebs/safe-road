import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/physics.dart';
import '../data/models.dart';
import '../data/radar_db.dart';
import '../services/app_scope.dart';
import '../services/drive_monitor.dart';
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
  List<Marker>? _radarMarkers;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_monitor != null) return;
    final m = AppScope.of(context).monitor;
    _monitor = m;
    m.addListener(_onMonitor);
    // Ilova ochilishi bilan joylashuvga ruxsat so'raladi va xaritada turgan joy ko'rsatiladi.
    WidgetsBinding.instance.addPostFrameCallback((_) => m.showLocation());
  }

  @override
  void dispose() {
    _monitor?.removeListener(_onMonitor);
    _clock?.cancel();
    super.dispose();
  }

  void _onMonitor() {
    final p = _monitor?.position;
    if (p == null || !_mapReady) return;
    final here = LatLng(p.latitude, p.longitude);
    if (!_centeredOnce) {
      _centeredOnce = true;
      _map.move(here, 17);
    } else if (_follow) {
      _map.move(here, _map.camera.zoom);
    }
  }

  void _recenter() {
    setState(() => _follow = true);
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
      animation: m,
      builder: (context, _) {
        final p = m.position;
        final here = p == null ? null : LatLng(p.latitude, p.longitude);
        // Xarita och rangda: holat qatoridagi belgilar qora bo'lsin.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark,
          child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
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
                      TileLayer(
                        urlTemplate: 'https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}{r}.png',
                        subdomains: const ['a', 'b', 'c', 'd'],
                        retinaMode: RetinaMode.isHighDensity(context),
                        userAgentPackageName: 'uz.saferoad.safe_road',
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
                              child: _MyLocationDot(heading: m.heading, moving: m.speedKmh > 3),
                            ),
                          ],
                        ),
                      ],
                      RichAttributionWidget(
                        alignment: AttributionAlignment.bottomLeft,
                        attributions: const [
                          TextSourceAttribution('OpenStreetMap'),
                          TextSourceAttribution('CARTO'),
                        ],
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
                    bottom: 16,
                    child: Column(
                      children: [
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
                        _SpeedBox(speedKmh: m.speedKmh, hot: m.advisedKmh != null && m.speedKmh > m.advisedKmh! + 3),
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
class _MyLocationDot extends StatelessWidget {
  const _MyLocationDot({required this.heading, required this.moving});
  final double? heading;
  final bool moving;

  @override
  Widget build(BuildContext context) {
    const blue = Color(0xFF1A73E8);
    if (moving && heading != null) {
      return Transform.rotate(
        angle: heading! * math.pi / 180,
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: Colors.black38, blurRadius: 4)],
          ),
          margin: const EdgeInsets.all(8),
          child: const Icon(Icons.navigation, color: blue, size: 32),
        ),
      );
    }
    return Center(
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: blue,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4)],
        ),
      ),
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
          DropdownButtonFormField<String>(
            initialValue: s.store.vehicleId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Transport'),
            items: [
              for (final v in vehicles) DropdownMenuItem(value: v.id, child: Text(v.name, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) async {
              if (v == null) return;
              await s.store.setVehicle(v);
              if (mounted) setState(() {});
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: s.store.surfaceId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: "Yo'l holati"),
            items: [
              for (final x in surfaces) DropdownMenuItem(value: x.id, child: Text(x.name, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) async {
              if (v == null) return;
              await s.store.setSurface(v);
              if (mounted) setState(() {});
            },
          ),
          const SizedBox(height: 12),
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
