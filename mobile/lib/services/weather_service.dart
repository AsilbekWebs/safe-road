import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/road_weather.dart';

/// Joriy joydagi ob-havoni Open-Meteo'dan oladi (bepul, kalitsiz) va yo'l holatini aniqlaydi.
/// Har 20 daqiqada yoki 15 km dan ko'p yurilganda yangilanadi.
class WeatherService extends ChangeNotifier {
  RoadWeather? current;
  DateTime? _at;
  double? _lat, _lon;
  bool _loading = false;

  Future<void> update(double lat, double lon) async {
    final at = _at;
    final movedFar = _lat == null || ((_lat! - lat).abs() + (_lon! - lon).abs()) > 0.15;
    if (_loading || (at != null && DateTime.now().difference(at).inMinutes < 20 && !movedFar)) return;
    _loading = true;
    try {
      final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': lat.toStringAsFixed(3),
        'longitude': lon.toStringAsFixed(3),
        'current': 'temperature_2m,precipitation,snowfall,weather_code',
        'hourly': 'precipitation',
        'past_hours': '3',
        'forecast_hours': '1',
        'timezone': 'auto',
      });
      final res = await http.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return;
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final c = j['current'] as Map<String, dynamic>;
      final hourly = (j['hourly']?['precipitation'] as List?)?.whereType<num>().toList() ?? const [];
      final last3 = hourly.isEmpty ? 0.0 : hourly.take(3).fold<double>(0, (a, b) => a + b.toDouble());
      current = RoadWeather.evaluate(
        temperature: (c['temperature_2m'] as num).toDouble(),
        code: (c['weather_code'] as num).toInt(),
        precipitation: (c['precipitation'] as num?)?.toDouble() ?? 0,
        snowfall: (c['snowfall'] as num?)?.toDouble() ?? 0,
        precipLast3h: last3,
      );
      _at = DateTime.now();
      _lat = lat;
      _lon = lon;
      debugPrint('SR weather ${current!.label}');
      notifyListeners();
    } catch (e) {
      debugPrint('SR weather error: $e');
    } finally {
      _loading = false;
    }
  }
}
