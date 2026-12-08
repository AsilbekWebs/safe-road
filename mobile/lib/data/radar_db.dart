import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// Statsionar radar yoki kamera (IIV ro'yxati, assets/radars.json).
class RadarPoint {
  const RadarPoint(this.id, this.lat, this.lon, this.isRadar, {this.speedLimitKmh});
  final int id;
  final double lat;
  final double lon;
  final bool isRadar;

  /// Tezlik cheklovi (Yandex marshrutidagi kameralar uchun ma'lum), bo'lmasa null.
  final int? speedLimitKmh;
}

/// Radarlar ilova ichida saqlanadi: internet bo'lmasa ham ishlaydi.
class RadarDb {
  static Future<List<RadarPoint>> load() async {
    try {
      final raw = await rootBundle.loadString('assets/radars.json');
      final points = (jsonDecode(raw) as Map<String, dynamic>)['points'] as String;
      final out = <RadarPoint>[];
      for (final item in points.split(';')) {
        final p = item.split(',');
        if (p.length != 3) continue;
        final lat = double.tryParse(p[0]), lon = double.tryParse(p[1]);
        if (lat == null || lon == null) continue;
        out.add(RadarPoint(out.length, lat, lon, p[2] == '1'));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }
}
