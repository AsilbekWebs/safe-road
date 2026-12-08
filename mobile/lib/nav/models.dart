/// Qidiruv va marshrut uchun xarita xizmatidan (Yandex MapKit) mustaqil ma'lumot turlari.
class GeoPoint {
  const GeoPoint(this.lat, this.lon);
  final double lat;
  final double lon;

  @override
  String toString() => '${lat.toStringAsFixed(5)},${lon.toStringAsFixed(5)}';
}

/// Qidiruv natijasi: tashkilot (zapravka, kafe) yoki manzil.
class Place {
  const Place({required this.name, required this.point, this.address, this.category, this.distanceM, this.hours});
  final String name;
  final GeoPoint point;
  final String? address;
  final String? category;
  final double? distanceM;

  /// Ish vaqti (masalan, "24 soat").
  final String? hours;
}

/// Marshrutdagi burilish yoki boshqa manevr.
class Maneuver {
  const Maneuver({required this.pointIndex, required this.action, required this.text, this.street});

  /// Marshrut chizig'idagi nuqta raqami (manevr shu nuqtada).
  final int pointIndex;

  /// left, right, slight_left, slight_right, hard_left, hard_right, uturn, straight, roundabout, finish va h.k.
  final String action;
  final String text;
  final String? street;
}

/// Marshrutdagi kamera (Yandex ma'lumoti): tezlik cheklovi bilan.
class RouteCamera {
  const RouteCamera({required this.point, required this.pointIndex, this.speedLimitKmh});
  final GeoPoint point;
  final int pointIndex;
  final int? speedLimitKmh;
}

/// Marshrutdagi xavfli joy (Yandex ma'lumoti): asfaltsiz yoki yomon yo'l, sun'iy notekislik, temir yo'l kesishmasi.
class RouteHazard {
  const RouteHazard({required this.pointIndex, required this.kind, required this.text});
  final int pointIndex;
  final String kind;
  final String text;
}

class RouteOption {
  const RouteOption({
    required this.points,
    required this.distanceM,
    required this.timeS,
    this.timeWithTrafficS,
    this.maneuvers = const [],
    this.cameras = const [],
    this.speedLimits = const [],
    this.hazards = const [],
  });

  final List<GeoPoint> points;
  final double distanceM;
  final double timeS;
  final double? timeWithTrafficS;
  final List<Maneuver> maneuvers;
  final List<RouteCamera> cameras;

  /// Har bir chiziq bo'lagi uchun tezlik cheklovi (km/soat), noma'lum bo'lsa null.
  final List<double?> speedLimits;

  final List<RouteHazard> hazards;

  double get bestTimeS => timeWithTrafficS ?? timeS;
}
