import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Oldindagi yo'l nishabligi (qiyalik/pastlik), Open-Meteo balandlik ma'lumoti bo'yicha (bepul, kalitsiz).
class GradeInfo {
  const GradeInfo({required this.nowGrade, required this.steepestDown, required this.steepestDownAtM});

  /// Oldingi ~300 m o'rtacha nishabligi (0,05 = 5% qiyalik, −0,05 = 5% pastlik).
  final double nowGrade;

  /// 800 m ichidagi eng tik pastlik (400 m oynada) va u boshlanadigan masofa.
  final double steepestDown;
  final double steepestDownAtM;

  /// [elev] — har [spacing] metrda balandliklar (yo'l bo'ylab).
  static GradeInfo? fromProfile(List<double> raw, double spacing) {
    if (raw.length < 4) return null;
    // Relyef modeli 90 m aniqlikda: qo'shni nuqtalar bo'yicha tekislanadi.
    final elev = [
      for (var i = 0; i < raw.length; i++)
        (raw[i] + raw[math.max(0, i - 1)] + raw[math.min(raw.length - 1, i + 1)]) / 3,
    ];
    final k = math.min(6, elev.length - 1);
    final now = (elev[k] - elev[0]) / (k * spacing);
    final w = math.min(8, elev.length - 1);
    var down = 0.0, at = 0.0;
    for (var s = 0; s + w < elev.length; s++) {
      final g = (elev[s + w] - elev[s]) / (w * spacing);
      if (g < down) {
        down = g;
        at = s * spacing;
      }
    }
    return GradeInfo(nowGrade: now, steepestDown: down, steepestDownAtM: at);
  }

  String get label {
    final p = (nowGrade * 100).round();
    if (p >= 4) return 'Qiyalik $p%';
    if (p <= -4) return 'Pastlik ${-p}%';
    return 'Tekis yo\'l';
  }
}

class ElevationService {
  Future<List<double>?> fetch(List<double> lats, List<double> lons) async {
    try {
      final uri = Uri.https('api.open-meteo.com', '/v1/elevation', {
        'latitude': lats.map((v) => v.toStringAsFixed(5)).join(','),
        'longitude': lons.map((v) => v.toStringAsFixed(5)).join(','),
      });
      final res = await http.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final e = j['elevation'] as List?;
      if (e == null || e.length != lats.length) return null;
      return e.map((v) => (v as num).toDouble()).toList();
    } catch (e) {
      debugPrint('SR elevation error: $e');
      return null;
    }
  }
}
