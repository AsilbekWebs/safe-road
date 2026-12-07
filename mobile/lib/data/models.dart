// Ilova va API o'rtasidagi ma'lumot turlari.

int? _toIntOrNull(dynamic v) => v == null ? null : (v as num).toInt();

/// Safar davomidagi hodisa (backend: TripEvent).
class TripEventData {
  TripEventData({
    required this.kind,
    required this.message,
    required this.happenedAt,
    this.speedKmh,
    this.limitKmh,
    this.latitude,
    this.longitude,
  });

  final String kind; // warning, skid_risk, rollover_risk, zone_speeding, crash_detected, sos
  final String message;
  final DateTime happenedAt;
  final double? speedKmh;
  final double? limitKmh;
  final double? latitude;
  final double? longitude;

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'message': message.length > 250 ? message.substring(0, 250) : message,
        'speed_kmh': speedKmh == null ? null : double.parse(speedKmh!.toStringAsFixed(1)),
        'limit_kmh': limitKmh == null ? null : double.parse(limitKmh!.toStringAsFixed(1)),
        'latitude': latitude,
        'longitude': longitude,
        'happened_at': happenedAt.toUtc().toIso8601String(),
      };
}

/// Safar hisoboti (backend: Trip).
class TripSummary {
  TripSummary({
    required this.vehicleType,
    required this.roadCondition,
    required this.startedAt,
    required this.endedAt,
    required this.distanceM,
    required this.maxSpeedKmh,
    required this.score,
    required this.warnings,
    required this.dangerousEvents,
    required this.events,
  });

  final String vehicleType;
  final String roadCondition;
  final DateTime startedAt;
  final DateTime endedAt;
  final double distanceM;
  final double maxSpeedKmh;
  final int score;
  final int warnings;
  final int dangerousEvents;
  final List<TripEventData> events;

  int get durationS => endedAt.difference(startedAt).inSeconds;
  double get avgSpeedKmh => durationS > 0 ? distanceM / durationS * 3.6 : 0;

  Map<String, dynamic> toJson() => {
        'vehicle_type': vehicleType,
        'road_condition': roadCondition,
        'started_at': startedAt.toUtc().toIso8601String(),
        'ended_at': endedAt.toUtc().toIso8601String(),
        'distance_m': double.parse(distanceM.toStringAsFixed(1)),
        'duration_s': durationS,
        'avg_speed_kmh': double.parse(avgSpeedKmh.toStringAsFixed(1)),
        'max_speed_kmh': double.parse(maxSpeedKmh.toStringAsFixed(1)),
        'score': score,
        'warnings': warnings,
        'dangerous_events': dangerousEvents,
        'events': events.take(500).map((e) => e.toJson()).toList(),
      };
}

/// Favqulodda kontakt (faqat telefonda saqlanadi).
class EmergencyContact {
  EmergencyContact(this.name, this.phone);

  factory EmergencyContact.fromJson(Map<String, dynamic> j) =>
      EmergencyContact(j['name'] as String, j['phone'] as String);

  final String name;
  final String phone;

  Map<String, dynamic> toJson() => {'name': name, 'phone': phone};
}

/// Charchoq testi natijasi (telefonda tarix uchun).
class FatigueRecord {
  FatigueRecord({required this.at, this.medianMs, this.kss});

  factory FatigueRecord.fromJson(Map<String, dynamic> j) => FatigueRecord(
        at: DateTime.parse(j['at'] as String),
        medianMs: _toIntOrNull(j['median_ms']),
        kss: _toIntOrNull(j['kss']),
      );

  final DateTime at;
  final int? medianMs;
  final int? kss;

  Map<String, dynamic> toJson() => {'at': at.toIso8601String(), 'median_ms': medianMs, 'kss': kss};
}

/// Xavfli joy turlari.
const Map<String, String> hazardTypes = {
  'pothole': 'Chuqur',
  'traffic_light': 'Svetofor ishlamayapti',
  'sign': "Belgi yo'q yoki shikastlangan",
  'lighting': 'Yoritilmagan joy',
  'other': 'Boshqa',
};

/// Haydovchi xaritada belgilagan xavfli joy (telefonda saqlanadi).
class HazardMark {
  HazardMark({required this.lat, required this.lon, required this.type, this.note = '', required this.at});

  factory HazardMark.fromJson(Map<String, dynamic> j) => HazardMark(
        lat: (j['lat'] as num).toDouble(),
        lon: (j['lon'] as num).toDouble(),
        type: j['type'] as String? ?? 'other',
        note: j['note'] as String? ?? '',
        at: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
      );

  final double lat;
  final double lon;
  final String type;
  final String note;
  final DateTime at;

  String get title => hazardTypes[type] ?? 'Xavfli joy';

  Map<String, dynamic> toJson() => {'lat': lat, 'lon': lon, 'type': type, 'note': note, 'at': at.toIso8601String()};
}
