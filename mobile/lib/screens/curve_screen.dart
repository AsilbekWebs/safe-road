import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/physics.dart';
import '../widgets/common.dart';

/// Burilishda xavfsiz tezlik kalkulyatori (prototipdagi «Burilish» bo'limi).
class CurveScreen extends StatefulWidget {
  const CurveScreen({super.key});

  @override
  State<CurveScreen> createState() => _CurveScreenState();
}

class _CurveScreenState extends State<CurveScreen> {
  String _vehicleId = 'car';
  String _surfaceId = 'wet';
  double _b = 1.40, _h = 0.55, _mu = 0.45;
  double _r = 100, _bank = 0, _speed = 80;
  double _reserve = 0.2;

  String _f(double v, [int d = 1]) => v.toStringAsFixed(d).replaceAll('.', ',');

  @override
  Widget build(BuildContext context) {
    final lim = curveLimits(radius: _r, mu: _mu, trackWidth: _b, cgHeight: _h, bankPercent: _bank);
    final rec = lim.advised(reserve: _reserve);
    final limit = lim.limitKmh;
    final k = _b / (2 * _h);
    final ratio = lateralRatio(_speed, _r, lim.bankRad);

    late final String verdict;
    late final Color color;
    if (_speed > limit) {
      verdict = lim.rollsFirst ? "${_speed.round()} km/soatda ag'dariladi" : '${_speed.round()} km/soatda sirpanib ketadi';
      color = const Color(0xFFFF6B62);
    } else if (rec != null && _speed > rec) {
      verdict = '${_speed.round()} km/soat: chegaraga yaqin';
      color = AppColors.amber;
    } else {
      verdict = '${_speed.round()} km/soat: xavfsiz';
      color = const Color(0xFF8DB4FF);
    }
    final first = lim.rollsFirst
        ? "Avval ag'dariladi: B/2h = ${_f(k, 2)} < μ = ${_f(_mu, 2)}."
        : 'Avval sirpanadi: μ = ${_f(_mu, 2)} < B/2h = ${_f(k, 2)}.';

    final finite = [lim.skidKmh, lim.rollKmh].where((x) => x.isFinite).map((x) => math.min(x, 250.0));
    final scale = [160.0, _speed * 1.15, ...finite.map((x) => x * 1.08)].reduce(math.max);
    final stop = stoppingDistanceM(_speed, _mu);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          child: Row(
            children: [
              SpeedSign(value: rec, size: 92),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(verdict, style: TextStyle(color: color, fontSize: 21, fontWeight: FontWeight.w800, height: 1.15)),
                    const SizedBox(height: 6),
                    Text('$first Tavsiya chegaradan ${(_reserve * 100).round()}% past.', style: const TextStyle(fontSize: 14)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SectionCard(
          child: Column(
            children: [
              _Bar(label: 'Sirpanish chegarasi', value: lim.skidKmh, scale: scale, marker: _speed, color: const Color(0xFF8DB4FF)),
              _Bar(label: "Ag'darilish chegarasi", value: lim.rollKmh, scale: scale, marker: _speed, color: AppColors.red),
              _Bar(label: 'Tavsiya etilgan', value: rec?.toDouble() ?? double.infinity, scale: scale, marker: _speed, color: AppColors.amber),
              const SizedBox(height: 4),
              Text(
                "Oq chiziq: sizning tezligingiz. To'xtash yo'li ${_speed.round()} km/soatda ≈ ${stop.round()} m. "
                'Yonlama yuklama nisbati ${_f(ratio.abs(), 2)}.',
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Transport va yo\'l',
          child: Column(
            children: [
              DropdownButtonFormField<String>(
                value: _vehicleId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Transport turi'),
                items: [for (final v in vehicles) DropdownMenuItem(value: v.id, child: Text(v.name))],
                onChanged: (id) => setState(() {
                  final v = vehicleById(id ?? 'car');
                  _vehicleId = v.id;
                  _b = v.trackWidth;
                  _h = v.cgHeight;
                }),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _surfaceId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: "Yo'l qoplamasi"),
                items: [for (final x in surfaces) DropdownMenuItem(value: x.id, child: Text(x.name))],
                onChanged: (id) => setState(() {
                  final x = surfaceById(id ?? 'dry');
                  _surfaceId = x.id;
                  _mu = x.mu;
                }),
              ),
              _slider("G'ildirak izi B", '${_f(_b, 2)} m', _b, 0.9, 2.6, (v) => _b = v),
              _slider("Og'irlik markazi h", '${_f(_h, 2)} m', _h, 0.3, 2.0, (v) => _h = v),
              _slider('Ilashish μ', _f(_mu, 2), _mu, 0.05, 1.0, (v) => _mu = v),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Burilish',
          child: Column(
            children: [
              _slider('Radius R', '${_r.round()} m', _r, 10, 500, (v) => _r = v.roundToDouble()),
              _slider("Ko'ndalang qiyalik (viraj)", '${_f(_bank)} %', _bank, 0, 12, (v) => _bank = (v * 2).round() / 2),
              _slider('Sizning tezligingiz', '${_speed.round()} km/soat', _speed, 0, 160, (v) => _speed = v.roundToDouble()),
              const SizedBox(height: 6),
              SegmentedButton<double>(
                segments: const [
                  ButtonSegment(value: 0.1, label: Text('10%')),
                  ButtonSegment(value: 0.2, label: Text('20%')),
                  ButtonSegment(value: 0.3, label: Text('30%')),
                ],
                selected: {_reserve},
                onSelectionChanged: (v) => setState(() => _reserve = v.first),
              ),
              const SizedBox(height: 4),
              const Text('Xavfsizlik zaxirasi', style: TextStyle(color: AppColors.muted, fontSize: 13)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Hisob-kitob',
          child: Text(
            'Sirpanish: v = √(g·R·(μ + tgβ)/(1 − μ·tgβ)) = ${lim.skidKmh.isFinite ? '${_f(lim.skidKmh)} km/soat' : 'cheklanmagan'}\n'
            "Ag'darilish: v = √(g·R·(B/2h + tgβ)/(1 − B/2h·tgβ)), B/2h = ${_f(k, 2)} → "
            '${lim.rollKmh.isFinite ? '${_f(lim.rollKmh)} km/soat' : 'cheklanmagan'}\n'
            "To'xtash yo'li: S = v·t + v²/(2μg) = ${_f(stop)} m (t = 1 s)\n\n"
            "Model qattiq jism uchun: shina va osma deformatsiyasi hisobga olinmagan, shuning uchun zaxira qo'shiladi.",
            style: const TextStyle(fontSize: 14, height: 1.45),
          ),
        ),
      ],
    );
  }

  Widget _slider(String label, String value, double current, double min, double max, void Function(double) apply) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: const TextStyle(color: AppColors.muted))),
              Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
          Slider(
            value: current.clamp(min, max).toDouble(),
            min: min,
            max: max,
            onChanged: (v) => setState(() => apply(v)),
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.label, required this.value, required this.scale, required this.marker, required this.color});

  final String label;
  final double value;
  final double scale;
  final double marker;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final finite = value.isFinite;
    final double w = finite ? (value / scale).clamp(0.0, 1.0).toDouble() : 1.0;
    final double m = (marker / scale).clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              Text(
                finite ? '${value.round()} km/soat' : 'cheklanmagan',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, c) => SizedBox(
              height: 18,
              child: Stack(
                children: [
                  Positioned.fill(
                    top: 3,
                    bottom: 3,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: AppColors.panel2, borderRadius: BorderRadius.circular(6)),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 3,
                    bottom: 3,
                    width: c.maxWidth * w,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: finite ? color : color.withAlpha(90),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                  Positioned(
                    left: (c.maxWidth * m - 1.5).clamp(0.0, math.max(0.0, c.maxWidth - 3)).toDouble(),
                    top: 0,
                    bottom: 0,
                    width: 3,
                    child: const DecoratedBox(decoration: BoxDecoration(color: Colors.white)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
