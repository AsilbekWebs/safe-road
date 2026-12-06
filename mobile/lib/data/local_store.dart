import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Telefonda saqlanadigan sozlamalar: tokenlar, transport, kontaktlar, charchoq tarixi.
class LocalStore {
  LocalStore._(this._p);

  final SharedPreferences _p;

  static Future<LocalStore> open() async => LocalStore._(await SharedPreferences.getInstance());

  // ---- Avtorizatsiya ----
  String? get accessToken => _p.getString('access');
  String? get refreshToken => _p.getString('refresh');
  String? get username => _p.getString('username');
  bool get isLoggedIn => accessToken != null;

  Future<void> saveTokens({required String access, String? refresh, String? username}) async {
    await _p.setString('access', access);
    if (refresh != null) await _p.setString('refresh', refresh);
    if (username != null) await _p.setString('username', username);
  }

  Future<void> clearTokens() async {
    await _p.remove('access');
    await _p.remove('refresh');
    await _p.remove('username');
  }

  // ---- Haydash sozlamalari ----
  String get vehicleId => _p.getString('vehicle') ?? 'car';
  String get surfaceId => _p.getString('surface') ?? 'dry';
  Future<void> setVehicle(String id) => _p.setString('vehicle', id);
  Future<void> setSurface(String id) => _p.setString('surface', id);

  /// Radar ogohlantirishi: 'all' (radar va kameralar), 'radar' (faqat radarlar) yoki 'off'.
  String get radarMode => _p.getString('radar_mode') ?? 'all';
  Future<void> setRadarMode(String mode) => _p.setString('radar_mode', mode);

  double get crashThresholdG => _p.getDouble('crash_g') ?? 4.0;
  Future<void> setCrashThresholdG(double g) => _p.setDouble('crash_g', g);

  // ---- Favqulodda kontaktlar ----
  List<EmergencyContact> get contacts {
    final raw = _p.getString('contacts');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => EmergencyContact.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveContacts(List<EmergencyContact> list) =>
      _p.setString('contacts', jsonEncode(list.map((c) => c.toJson()).toList()));

  // ---- Charchoq tarixi ----
  List<FatigueRecord> get fatigueHistory {
    final raw = _p.getString('fatigue');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => FatigueRecord.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> addFatigue(FatigueRecord r) {
    final list = [r, ...fatigueHistory].take(10).toList();
    return _p.setString('fatigue', jsonEncode(list.map((e) => e.toJson()).toList()));
  }
}
