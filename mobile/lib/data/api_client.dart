import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import 'local_store.dart';
import 'models.dart';

class ApiException implements Exception {
  ApiException(this.message, [this.status]);
  final String message;
  final int? status;

  @override
  String toString() => message;
}

/// Django REST backend bilan ishlash. JWT token muddati tugasa, refresh orqali yangilanadi.
class ApiClient {
  ApiClient(this.store);

  final LocalStore store;
  final http.Client _http = http.Client();

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$apiBaseUrl$path').replace(queryParameters: query);

  Map<String, String> _headers({bool json = true, bool auth = true}) {
    final h = <String, String>{'Accept': 'application/json'};
    if (json) h['Content-Type'] = 'application/json';
    final token = store.accessToken;
    if (auth && token != null) h['Authorization'] = 'Bearer $token';
    return h;
  }

  Future<dynamic> _send(Future<http.Response> Function() call, {bool retried = false}) async {
    final http.Response r;
    try {
      r = await call().timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw ApiException('Server javob bermadi. Internetni tekshiring.');
    } catch (e) {
      throw ApiException("Serverga ulanib bo'lmadi: $e");
    }
    if (r.statusCode == 401 && !retried && store.refreshToken != null && await _refresh()) {
      return _send(call, retried: true);
    }
    dynamic body;
    if (r.bodyBytes.isNotEmpty) {
      try {
        body = jsonDecode(utf8.decode(r.bodyBytes));
      } catch (_) {
        body = null;
      }
    }
    if (r.statusCode >= 200 && r.statusCode < 300) return body;
    throw ApiException(_errorText(body) ?? 'Server xatosi (${r.statusCode})', r.statusCode);
  }

  String? _errorText(dynamic body) {
    if (body is Map) {
      if (body['detail'] != null) return body['detail'].toString();
      final parts = <String>[];
      body.forEach((key, value) {
        final text = value is List ? value.join(' ') : value.toString();
        parts.add(key == 'non_field_errors' ? text : '$key: $text');
      });
      if (parts.isNotEmpty) return parts.join('\n');
    }
    if (body is List && body.isNotEmpty) return body.join('\n');
    return null;
  }

  Future<bool> _refresh() async {
    try {
      final r = await _http
          .post(_uri('/auth/token/refresh/'),
              headers: _headers(auth: false), body: jsonEncode({'refresh': store.refreshToken}))
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) {
        await store.clearTokens();
        return false;
      }
      final data = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      await store.saveTokens(access: data['access'] as String, refresh: data['refresh'] as String?);
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---------------- Avtorizatsiya ----------------
  Future<void> login(String username, String password) async {
    final data = await _send(() => _http.post(_uri('/auth/token/'),
        headers: _headers(auth: false),
        body: jsonEncode({'username': username, 'password': password}))) as Map<String, dynamic>;
    await store.saveTokens(
      access: data['access'] as String,
      refresh: data['refresh'] as String?,
      username: username,
    );
  }

  Future<void> register({
    required String username,
    required String password,
    String phone = '',
    String vehicleType = 'car',
  }) async {
    await _send(() => _http.post(_uri('/auth/register/'),
        headers: _headers(auth: false),
        body: jsonEncode({
          'username': username,
          'password': password,
          'phone': phone,
          'vehicle_type': vehicleType,
        })));
    await login(username, password);
  }

  Future<void> logout() => store.clearTokens();

  // ---------------- Xavfli zonalar ----------------
  Future<List<DangerZone>> nearbyZones(double lat, double lon, {double radiusM = zoneFetchRadiusM}) async {
    final data = await _send(() => _http.get(
        _uri('/zones/', {
          'lat': lat.toStringAsFixed(6),
          'lon': lon.toStringAsFixed(6),
          'radius': radiusM.toStringAsFixed(0),
        }),
        headers: _headers(auth: false)));
    final results = (data is Map ? data['results'] : data) as List;
    return results.map((e) => DangerZone.fromJson(e as Map<String, dynamic>)).toList();
  }

  // ---------------- Xavf haqida xabar ----------------
  Future<void> sendHazard({
    required String type,
    required String description,
    required double lat,
    required double lon,
    String? photoPath,
  }) async {
    if (!store.isLoggedIn) throw ApiException('Xabar yuborish uchun hisobingizga kiring.', 401);
    await _send(() async {
      final req = http.MultipartRequest('POST', _uri('/hazards/'))
        ..headers.addAll(_headers(json: false))
        ..fields['type'] = type
        ..fields['description'] = description
        ..fields['latitude'] = lat.toStringAsFixed(6)
        ..fields['longitude'] = lon.toStringAsFixed(6);
      if (photoPath != null) req.files.add(await http.MultipartFile.fromPath('photo', photoPath));
      return http.Response.fromStream(await _http.send(req));
    });
  }

  // ---------------- Safar va charchoq ----------------
  Future<void> sendTrip(TripSummary trip) async {
    if (!store.isLoggedIn) return;
    await _send(() => _http.post(_uri('/trips/'), headers: _headers(), body: jsonEncode(trip.toJson())));
  }

  Future<void> sendFatigue({List<int> attempts = const [], int? kss}) async {
    if (!store.isLoggedIn) return;
    await _send(() => _http.post(_uri('/fatigue/'),
        headers: _headers(), body: jsonEncode({'attempts': attempts, if (kss != null) 'kss': kss})));
  }
}
