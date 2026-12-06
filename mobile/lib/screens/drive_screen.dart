import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/physics.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import '../services/app_scope.dart';
import '../services/drive_monitor.dart';
import '../widgets/common.dart';
import 'account_sheet.dart';

class DriveScreen extends StatefulWidget {
  const DriveScreen({super.key});

  @override
  State<DriveScreen> createState() => _DriveScreenState();
}

class _DriveScreenState extends State<DriveScreen> {
  Timer? _clock;

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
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
      String note;
      if (!s.store.isLoggedIn) {
        note = "Safar faqat telefonda ko'rsatildi. Tarixda saqlash uchun hisobga kiring.";
      } else {
        try {
          await s.api.sendTrip(summary);
          note = 'Safar serverga saqlandi.';
        } on ApiException catch (e) {
          note = 'Serverga yuborilmadi: ${e.message}';
        }
      }
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (_) => _TripSummaryDialog(summary: summary, note: note));
    } else {
      final ok = await m.start();
      if (!mounted) return;
      if (!ok) {
        showMessage(context, m.error ?? "Boshlab bo'lmadi", error: true);
        return;
      }
      s.crash.start();
      await WakelockPlus.enable();
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final m = s.monitor;
    return AnimatedBuilder(
      animation: m,
      builder: (context, _) {
        final advised = m.advisedKmh;
        final hot = advised != null && m.speedKmh > advised + 3;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _AlertCard(level: m.level, title: m.title, subtitle: m.subtitle),
            if (m.radarKind != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: m.radarIsRadar ? AppColors.red : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.videocam, color: m.radarIsRadar ? Colors.white : Colors.black),
                    const SizedBox(width: 10),
                    Text(
                      '${m.radarKind} ${m.radarDistance!.round()} m',
                      style: TextStyle(
                        color: m.radarIsRadar ? Colors.white : Colors.black,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            SectionCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              m.speedKmh.round().toString(),
                              style: const TextStyle(fontSize: 72, fontWeight: FontWeight.w800, height: 1),
                            ),
                            const SizedBox(width: 6),
                            const Text('km/soat', style: TextStyle(color: AppColors.muted)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          m.curveRadius != null ? 'Burilish R≈${m.curveRadius!.round()} m' : 'Joriy tezlik',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    children: [
                      SpeedSign(value: advised, size: 104, pulse: hot),
                      const SizedBox(height: 6),
                      const Text('Tavsiya', style: TextStyle(color: AppColors.muted, fontSize: 13)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
                backgroundColor: m.running ? AppColors.red : AppColors.amber,
                foregroundColor: m.running ? Colors.white : Colors.black,
              ),
              onPressed: _toggle,
              icon: Icon(m.running ? Icons.stop : Icons.play_arrow),
              label: Text(
                m.running ? 'Safarni tugatish' : 'Haydashni boshlash',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            if (m.error != null && !m.running) ...[
              const SizedBox(height: 8),
              Text(m.error!, style: const TextStyle(color: AppColors.red)),
            ],
            if (m.running) ...[
              const SizedBox(height: 8),
              _GpsStatusLine(monitor: m),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: s.store.vehicleId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Transport'),
                    items: [
                      for (final v in vehicles)
                        DropdownMenuItem(value: v.id, child: Text(v.name, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) async {
                      if (v == null) return;
                      await s.store.setVehicle(v);
                      if (mounted) setState(() {});
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: s.store.surfaceId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: "Yo'l holati"),
                    items: [
                      for (final x in surfaces)
                        DropdownMenuItem(value: x.id, child: Text(x.name, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) async {
                      if (v == null) return;
                      await s.store.setSurface(v);
                      if (mounted) setState(() {});
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: s.store.radarMode,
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
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => s.alerts.voice('radar100', fallbackText: 'Yuz metrdan keyin radar'),
              icon: const Icon(Icons.volume_up),
              label: const Text('Ovozni sinash: «Yuz metrdan keyin radar»'),
            ),
            const Text(
              "Eshitilmasa, telefonning media ovozini (musiqa ovozini) baland qiling.",
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: StatTile(label: 'Haydash bahosi', value: '${m.score}')),
                const SizedBox(width: 8),
                Expanded(child: StatTile(label: 'Masofa', value: '${(m.distanceM / 1000).toStringAsFixed(2)} km')),
                const SizedBox(width: 8),
                Expanded(child: StatTile(label: 'Vaqt', value: formatDuration(m.elapsed))),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: StatTile(label: 'Ogohlantirish', value: '${m.warnings}')),
                const SizedBox(width: 8),
                Expanded(child: StatTile(label: 'Xavfli holat', value: '${m.dangerous}')),
                const SizedBox(width: 8),
                Expanded(child: StatTile(label: 'Yaqin zonalar', value: '${m.zones.length}')),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => const ReportSheet(),
              ),
              icon: const Icon(Icons.report_problem_outlined),
              label: const Text('Xavf haqida xabar berish'),
            ),
            if (m.events.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('Safar jurnali', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              for (final e in m.events.reversed.take(6))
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
              "Telefonni ushlagichga mahkamlang. Ilova ovoz va tebranish bilan ogohlantiradi, "
              "yo'lda ekranga qaramang. Burilish radiusi GPS izi bo'yicha taxminiy aniqlanadi.",
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
          ],
        );
      },
    );
  }

  static Color _eventColor(String kind) {
    if (kind == 'skid_risk' || kind == 'rollover_risk' || kind == 'crash_detected') return AppColors.red;
    if (kind == 'warning' || kind == 'zone_speeding') return AppColors.amber;
    return AppColors.blue;
  }
}

/// GPS holati: aniqlik, yo'nalish va eng yaqin radar — radar nima uchun aytilmayotganini tushunish uchun.
class _GpsStatusLine extends StatelessWidget {
  const _GpsStatusLine({required this.monitor});
  final DriveMonitor monitor;

  @override
  Widget build(BuildContext context) {
    final m = monitor;
    final acc = m.gpsAccuracy;
    final near = m.nearestRadarM;
    final parts = <String>[
      acc == null ? 'GPS kutilmoqda' : 'GPS ±${acc.round()} m',
      m.headingKnown ? "yo'nalish aniqlandi" : "yo'nalish: yuring",
      if (near != null)
        'eng yaqin radar/kamera ${near < 1000 ? '${near.round()} m' : '${(near / 1000).toStringAsFixed(1)} km'}',
    ];
    final bad = acc != null && acc > 30;
    return Text(
      parts.join(' · '),
      style: TextStyle(color: bad ? AppColors.amber : AppColors.muted, fontSize: 13),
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
      AlertLevel.info => AppColors.infoBg,
    };
    final fg = level == AlertLevel.warn ? Colors.black : Colors.white;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      constraints: const BoxConstraints(minHeight: 96),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: fg, fontSize: 21, fontWeight: FontWeight.w800, height: 1.15)),
          const SizedBox(height: 6),
          Text(subtitle, style: TextStyle(color: fg, fontSize: 15)),
        ],
      ),
    );
  }
}

class _TripSummaryDialog extends StatelessWidget {
  const _TripSummaryDialog({required this.summary, required this.note});

  final TripSummary summary;
  final String note;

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
          const SizedBox(height: 10),
          Text(note, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
        ],
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Yopish'))],
    );
  }
}

/// Yo'ldagi muammo haqida xabar: turi, izoh, rasm va joylashuv.
class ReportSheet extends StatefulWidget {
  const ReportSheet({super.key});

  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  String _type = hazardTypes.keys.first;
  final _text = TextEditingController();
  XFile? _photo;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1600, imageQuality: 80);
      if (x != null && mounted) setState(() => _photo = x);
    } catch (e) {
      if (mounted) setState(() => _error = "Kamerani ochib bo'lmadi: $e");
    }
  }

  Future<Position?> _location() async {
    final known = AppScope.of(context).monitor.position;
    if (known != null) return known;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) return null;
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    ).timeout(const Duration(seconds: 20));
  }

  Future<void> _send() async {
    final s = AppScope.of(context);
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final pos = await _location();
      if (pos == null) throw ApiException("Joylashuv aniqlanmadi: GPS ruxsatini bering.");
      await s.api.sendHazard(
        type: _type,
        description: _text.text.trim(),
        lat: pos.latitude,
        lon: pos.longitude,
        photoPath: _photo?.path,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(const SnackBar(content: Text("Rahmat! Xabar yuborildi, u ko'rib chiqiladi.")));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on TimeoutException {
      if (mounted) setState(() => _error = 'Joylashuv aniqlanmadi: ochiq joyda qayta urinib ko\'ring.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = AppScope.of(context).store.isLoggedIn;
    return Padding(
      padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Xavf haqida xabar', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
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
              maxLength: 300,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Izoh', hintText: "Masalan: o'ng bo'lakda katta chuqur"),
            ),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _pickPhoto,
                  icon: const Icon(Icons.photo_camera),
                  label: Text(_photo == null ? 'Rasm olish' : 'Rasmni almashtirish'),
                ),
                const SizedBox(width: 12),
                if (_photo != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(File(_photo!.path), width: 56, height: 56, fit: BoxFit.cover),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: AppColors.red)),
            ],
            const SizedBox(height: 12),
            if (!loggedIn)
              OutlinedButton(
                onPressed: () async {
                  await showAccountSheet(context);
                  if (mounted) setState(() {});
                },
                child: const Text('Xabar yuborish uchun hisobga kiring'),
              )
            else
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: _sending ? null : _send,
                child: Text(_sending ? 'Yuborilmoqda…' : 'Yuborish'),
              ),
          ],
        ),
      ),
    );
  }
}
