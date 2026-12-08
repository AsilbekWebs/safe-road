// Burilishda xavfsiz tezlik hisob-kitobi.
// Backenddagi core/physics.py bilan bir xil formulalar:
//   v = √( g·R·(k + tgβ) / (1 − k·tgβ) ),  k = μ (sirpanish) yoki B/2h (ag'darilish).
import 'dart:math' as math;

const double gravity = 9.81;

class Vehicle {
  const Vehicle(this.id, this.name, this.trackWidth, this.cgHeight);
  final String id;
  final String name;

  /// G'ildirak izi B, m.
  final double trackWidth;

  /// Og'irlik markazi balandligi h, m.
  final double cgHeight;

  /// Statik turg'unlik koeffitsienti B/2h.
  double get stabilityFactor => trackWidth / (2 * cgHeight);
}

class Surface {
  const Surface(this.id, this.name, this.mu);
  final String id;
  final String name;
  final double mu;
}

const List<Vehicle> vehicles = [
  Vehicle('car', 'Yengil (Nexia, Cobalt)', 1.40, 0.55),
  Vehicle('suv', 'Krossover (Tracker, Captiva)', 1.55, 0.68),
  Vehicle('mini', 'Mikroavtobus (Damas)', 1.26, 0.78),
  Vehicle('truck', 'Yuk (Isuzu NPR, yuklangan)', 1.66, 1.25),
  Vehicle('bus', 'Shahar avtobusi', 2.02, 1.15),
];

const List<Surface> surfaces = [
  Surface('dry', 'Quruq asfalt', 0.70),
  Surface('wet', "Ho'l asfalt", 0.45),
  Surface('snow', 'Qor bosgan', 0.25),
  Surface('ice', 'Muz', 0.10),
];

Vehicle vehicleById(String id) =>
    vehicles.firstWhere((v) => v.id == id, orElse: () => vehicles.first);

Surface surfaceById(String id) =>
    surfaces.firstWhere((s) => s.id == id, orElse: () => surfaces.first);

double msToKmh(double v) => v * 3.6;
double kmhToMs(double v) => v / 3.6;

/// Chegaraviy tezlik, m/s. Maxraj ≤ 0 bo'lsa chegara yo'q: double.infinity.
double limitSpeedMs(double radius, double k, [double bankRad = 0]) {
  final t = math.tan(bankRad);
  final den = 1 - k * t;
  if (den <= 0) return double.infinity;
  final v2 = gravity * radius * (k + t) / den;
  return v2 > 0 ? math.sqrt(v2) : 0;
}

/// Zaxira bilan tavsiya etilgan tezlik: 5 ga pastga yaxlitlangan, kamida 5 km/soat.
int? advisedKmh(double limitKmh, {double reserve = 0.2, int step = 5}) {
  if (limitKmh.isInfinite) return null;
  final value = (limitKmh * (1 - reserve) / step).floor() * step;
  return math.max(step, value);
}

/// To'xtash yo'li: S = v·t + v²/(2μg).
double stoppingDistanceM(double speedKmh, double mu, {double reactionS = 1.0}) {
  final v = kmhToMs(speedKmh);
  return v * reactionS + v * v / (2 * mu * gravity);
}

/// v tezlikdan target tezlikkacha sekinlash uchun kerakli masofa (reaksiya 1 s, a = 3 m/s²).
double brakingNeedM(double speedKmh, double targetKmh, {double decel = 3.0}) {
  final v = kmhToMs(speedKmh);
  final t = kmhToMs(targetKmh);
  return v * 1.0 + math.max(0, v * v - t * t) / (2 * decel);
}

class CurveLimits {
  const CurveLimits(this.skidKmh, this.rollKmh, this.bankRad);
  final double skidKmh;
  final double rollKmh;
  final double bankRad;

  double get limitKmh => math.min(skidKmh, rollKmh);
  bool get rollsFirst => rollKmh < skidKmh;
  int? advised({double reserve = 0.2}) => advisedKmh(limitKmh, reserve: reserve);
}

CurveLimits curveLimits({
  required double radius,
  required double mu,
  required double trackWidth,
  required double cgHeight,
  double bankPercent = 0,
}) {
  final b = math.atan(bankPercent / 100);
  final k = trackWidth / (2 * cgHeight);
  return CurveLimits(
    msToKmh(limitSpeedMs(radius, mu, b)),
    msToKmh(limitSpeedMs(radius, k, b)),
    b,
  );
}

CurveLimits curveLimitsFor(double radius, Vehicle vehicle, Surface surface) => curveLimits(
      radius: radius,
      mu: surface.mu,
      trackWidth: vehicle.trackWidth,
      cgHeight: vehicle.cgHeight,
    );

/// Yonlama/normal yuklama nisbati (burilishda): > μ bo'lsa sirpanadi, > B/2h bo'lsa ag'dariladi.
double lateralRatio(double speedKmh, double radius, double bankRad) {
  final v = kmhToMs(speedKmh);
  final ac = v * v / radius;
  final along = ac * math.cos(bankRad) - gravity * math.sin(bankRad);
  final normal = gravity * math.cos(bankRad) + ac * math.sin(bankRad);
  return along / normal;
}
