import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Telefonda saqlanadigan ma'lumotlar: sozlamalar, kontaktlar, charchoq tarixi, xavfli joylar.
/// Ilova hisob (login) va serversiz ishlaydi.
class LocalStore {
  LocalStore._(this._p);

  final SharedPreferences _p;

  static Future<LocalStore> open() async => LocalStore._(await SharedPreferences.getInstance());

  // ---- Haydash sozlamalari ----
  String get vehicleId => _p.getString('vehicle') ?? 'car';

  /// Xaritadagi mashina rasmi (assets/avatars), fizika uchun transport turi ham shundan olinadi.
  String get avatarId => _p.getString('avatar') ?? 'sedan_oq';
  Future<void> setAvatar(String id) => _p.setString('avatar', id);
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

  // ---- Xavfli joylar (haydovchi belgilagan) ----
  List<HazardMark> get hazards {
    final raw = _p.getString('hazards');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).map((e) => HazardMark.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveHazards(List<HazardMark> list) =>
      _p.setString('hazards', jsonEncode(list.map((e) => e.toJson()).toList()));
}
