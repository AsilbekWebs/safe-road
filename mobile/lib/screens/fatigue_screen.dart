import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/fatigue.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import '../services/app_scope.dart';
import '../widgets/common.dart';

enum _RtState { idle, wait, go, early, done }

/// Reaksiya testi + Karolinska uyquchanlik shkalasi.
/// Kamera orqali ko'z yumilishini kuzatish keyingi bosqichda qo'shiladi.
class FatigueScreen extends StatefulWidget {
  const FatigueScreen({super.key});

  @override
  State<FatigueScreen> createState() => _FatigueScreenState();
}

class _FatigueScreenState extends State<FatigueScreen> {
  static const _rounds = 5;
  final _random = math.Random();
  final _stopwatch = Stopwatch();
  final List<int> _times = [];
  _RtState _state = _RtState.idle;
  Timer? _timer;
  int? _kss;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  int? get _median => _times.length >= _rounds ? medianOf(_times) : null;

  void _arm() {
    _timer?.cancel();
    setState(() => _state = _RtState.wait);
    _timer = Timer(Duration(milliseconds: 1500 + _random.nextInt(2500)), () {
      if (!mounted) return;
      _stopwatch
        ..reset()
        ..start();
      setState(() => _state = _RtState.go);
    });
  }

  void _tap() {
    switch (_state) {
      case _RtState.idle:
      case _RtState.done:
        _times.clear();
        _arm();
      case _RtState.wait:
        _timer?.cancel();
        setState(() => _state = _RtState.early);
      case _RtState.early:
        _arm();
      case _RtState.go:
        _stopwatch.stop();
        _times.add(_stopwatch.elapsedMilliseconds);
        if (_times.length >= _rounds) {
          setState(() => _state = _RtState.done);
          _save();
        } else {
          _arm();
        }
    }
  }

  Future<void> _save() async {
    final s = AppScope.of(context);
    await s.store.addFatigue(FatigueRecord(at: DateTime.now(), medianMs: _median, kss: _kss));
    if (mounted) setState(() {});
    if (!s.store.isLoggedIn) return;
    try {
      await s.api.sendFatigue(attempts: List.of(_times), kss: _kss);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, 'Natija serverga yuborilmadi: ${e.message}', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    final level = fatigueLevel(medianMs: _median, kss: _kss);
    final (padColor, padText, textColor) = switch (_state) {
      _RtState.idle => (AppColors.panel2, 'Boshlash uchun bosing', Colors.white),
      _RtState.wait => (AppColors.panel2, "Kuting… sariq bo'lganda bosing", Colors.white),
      _RtState.go => (AppColors.amber, 'BOSING!', Colors.black),
      _RtState.early => (AppColors.red, 'Erta bosdingiz. Qayta urinish uchun bosing', Colors.white),
      _RtState.done => (AppColors.panel2, 'Median: ${_median ?? '—'} ms. Qayta boshlash uchun bosing', Colors.white),
    };

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _VerdictBox(level: level, medianMs: _median, kss: _kss),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Reaksiya testi',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Maydon sariq bo\'lishi bilan imkon qadar tez bosing. 5 ta urinish.'),
              const SizedBox(height: 10),
              GestureDetector(
                onTapDown: (_) => _tap(),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 80),
                  height: 220,
                  width: double.infinity,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: padColor, borderRadius: BorderRadius.circular(16)),
                  child: Text(
                    padText,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: textColor, fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              if (_times.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < _times.length; i++) Chip(label: Text('${i + 1}: ${_times[i]} ms')),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: "Hozir o'zingizni qanday his qilyapsiz?",
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var k = 1; k <= 9; k++)
                    ChoiceChip(
                      label: Text('$k'),
                      selected: _kss == k,
                      onSelected: (_) => setState(() => _kss = k),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _kss == null
                    ? '1 — juda hushyor, 9 — juda uyquchan (Karolinska uyquchanlik shkalasi)'
                    : '$_kss — ${kssLabels[_kss! - 1]}',
                style: const TextStyle(color: AppColors.muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Oldingi natijalar',
          child: Builder(builder: (context) {
            final history = store.fatigueHistory;
            if (history.isEmpty) {
              return const Text("Hali natija yo'q.", style: TextStyle(color: AppColors.muted));
            }
            return Column(
              children: [
                for (final r in history)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.circle, size: 12, color: _levelColor(fatigueLevel(medianMs: r.medianMs, kss: r.kss))),
                    title: Text(
                      '${r.at.day.toString().padLeft(2, '0')}.${r.at.month.toString().padLeft(2, '0')} '
                      '${TimeOfDay.fromDateTime(r.at).format(context)}',
                    ),
                    trailing: Text(
                      [if (r.medianMs != null) '${r.medianMs} ms', if (r.kss != null) 'holat ${r.kss}/9'].join(', '),
                    ),
                  ),
              ],
            );
          }),
        ),
        const SizedBox(height: 8),
        const Text(
          'Chegaralar taxminiy: sensorli ekranda hushyor odamning oddiy reaksiyasi odatda 250–350 ms.',
          style: TextStyle(color: AppColors.muted, fontSize: 13),
        ),
      ],
    );
  }

  static Color _levelColor(FatigueLevel l) => switch (l) {
        FatigueLevel.ok => const Color(0xFF8DB4FF),
        FatigueLevel.warn => AppColors.amber,
        FatigueLevel.bad => AppColors.red,
        FatigueLevel.unknown => AppColors.muted,
      };
}

class _VerdictBox extends StatelessWidget {
  const _VerdictBox({required this.level, this.medianMs, this.kss});

  final FatigueLevel level;
  final int? medianMs;
  final int? kss;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (level) {
      FatigueLevel.ok => (AppColors.infoBg, Colors.white),
      FatigueLevel.warn => (AppColors.amber, Colors.black),
      FatigueLevel.bad => (AppColors.red, Colors.white),
      FatigueLevel.unknown => (AppColors.panel2, Colors.white),
    };
    final details = [
      if (medianMs != null) 'Reaksiya: $medianMs ms.',
      if (kss != null) 'Holat: $kss/9.',
    ].join(' ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(fatigueTitle(level), style: TextStyle(color: fg, fontSize: 21, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('${fatigueAdvice(level)} $details'.trim(), style: TextStyle(color: fg)),
        ],
      ),
    );
  }
}
