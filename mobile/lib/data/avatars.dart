// Avtomatik yaratilgan (ci/avatars): mashina avatarlari ro'yxati.

/// Xaritadagi "men" belgisi: ustidan ko'rinishdagi mashina rasmi (yuqoriga qaragan).
class CarAvatar {
  const CarAvatar(this.id, this.kind, this.title, this.models, this.color, this.vehicle);
  final String id;
  final String kind;
  final String title;
  final String models;
  final String color;

  /// Fizika uchun transport turi (physics.dart dagi Vehicle.id).
  final String vehicle;

  String get asset => 'assets/avatars/$id.png';
}

const List<CarAvatar> carAvatars = [
  CarAvatar('sedan_oq', 'sedan', "Sedan", 'Cobalt, Nexia, Gentra', "Oq", 'car'),
  CarAvatar('sedan_qora', 'sedan', "Sedan", 'Cobalt, Nexia, Gentra', "Qora", 'car'),
  CarAvatar('sedan_kumush', 'sedan', "Sedan", 'Cobalt, Nexia, Gentra', "Kumush", 'car'),
  CarAvatar('sedan_kok', 'sedan', "Sedan", 'Cobalt, Nexia, Gentra', "Ko'k", 'car'),
  CarAvatar('sedan_qizil', 'sedan', "Sedan", 'Cobalt, Nexia, Gentra', "Qizil", 'car'),
  CarAvatar('sedan_yashil', 'sedan', "Sedan", 'Cobalt, Nexia, Gentra', "Yashil", 'car'),
  CarAvatar('sedan_sariq', 'sedan', "Sedan", 'Cobalt, Nexia, Gentra', "Sariq", 'car'),
  CarAvatar('hatch_oq', 'hatch', "Xetchbek", 'Spark, Matiz', "Oq", 'car'),
  CarAvatar('hatch_qora', 'hatch', "Xetchbek", 'Spark, Matiz', "Qora", 'car'),
  CarAvatar('hatch_kumush', 'hatch', "Xetchbek", 'Spark, Matiz', "Kumush", 'car'),
  CarAvatar('hatch_kok', 'hatch', "Xetchbek", 'Spark, Matiz', "Ko'k", 'car'),
  CarAvatar('hatch_qizil', 'hatch', "Xetchbek", 'Spark, Matiz', "Qizil", 'car'),
  CarAvatar('hatch_yashil', 'hatch', "Xetchbek", 'Spark, Matiz', "Yashil", 'car'),
  CarAvatar('hatch_sariq', 'hatch', "Xetchbek", 'Spark, Matiz', "Sariq", 'car'),
  CarAvatar('suv_oq', 'suv', "Krossover", 'Tracker, Captiva', "Oq", 'suv'),
  CarAvatar('suv_qora', 'suv', "Krossover", 'Tracker, Captiva', "Qora", 'suv'),
  CarAvatar('suv_kumush', 'suv', "Krossover", 'Tracker, Captiva', "Kumush", 'suv'),
  CarAvatar('suv_kok', 'suv', "Krossover", 'Tracker, Captiva', "Ko'k", 'suv'),
  CarAvatar('suv_qizil', 'suv', "Krossover", 'Tracker, Captiva', "Qizil", 'suv'),
  CarAvatar('suv_yashil', 'suv', "Krossover", 'Tracker, Captiva', "Yashil", 'suv'),
  CarAvatar('suv_sariq', 'suv', "Krossover", 'Tracker, Captiva', "Sariq", 'suv'),
  CarAvatar('sport_oq', 'sport', "Sport", 'Malibu, sport kupe', "Oq", 'car'),
  CarAvatar('sport_qora', 'sport', "Sport", 'Malibu, sport kupe', "Qora", 'car'),
  CarAvatar('sport_kumush', 'sport', "Sport", 'Malibu, sport kupe', "Kumush", 'car'),
  CarAvatar('sport_kok', 'sport', "Sport", 'Malibu, sport kupe', "Ko'k", 'car'),
  CarAvatar('sport_qizil', 'sport', "Sport", 'Malibu, sport kupe', "Qizil", 'car'),
  CarAvatar('sport_yashil', 'sport', "Sport", 'Malibu, sport kupe', "Yashil", 'car'),
  CarAvatar('sport_sariq', 'sport', "Sport", 'Malibu, sport kupe', "Sariq", 'car'),
  CarAvatar('taxi_sariq', 'taxi', "Taksi", '', "Sariq", 'car'),
  CarAvatar('van_oq', 'van', "Miniven", 'Damas, Labo', "Oq", 'mini'),
  CarAvatar('van_qora', 'van', "Miniven", 'Damas, Labo', "Qora", 'mini'),
  CarAvatar('van_kumush', 'van', "Miniven", 'Damas, Labo', "Kumush", 'mini'),
  CarAvatar('van_kok', 'van', "Miniven", 'Damas, Labo', "Ko'k", 'mini'),
  CarAvatar('van_qizil', 'van', "Miniven", 'Damas, Labo', "Qizil", 'mini'),
  CarAvatar('van_yashil', 'van', "Miniven", 'Damas, Labo', "Yashil", 'mini'),
  CarAvatar('van_sariq', 'van', "Miniven", 'Damas, Labo', "Sariq", 'mini'),
  CarAvatar('truck_oq', 'truck', "Yuk mashinasi", 'Isuzu', "Oq", 'truck'),
  CarAvatar('truck_kok', 'truck', "Yuk mashinasi", 'Isuzu', "Ko'k", 'truck'),
  CarAvatar('truck_qizil', 'truck', "Yuk mashinasi", 'Isuzu', "Qizil", 'truck'),
  CarAvatar('truck_yashil', 'truck', "Yuk mashinasi", 'Isuzu', "Yashil", 'truck'),
  CarAvatar('bus_oq', 'bus', "Avtobus", '', "Oq", 'bus'),
  CarAvatar('bus_kok', 'bus', "Avtobus", '', "Ko'k", 'bus'),
  CarAvatar('bus_qizil', 'bus', "Avtobus", '', "Qizil", 'bus'),
  CarAvatar('bus_yashil', 'bus', "Avtobus", '', "Yashil", 'bus'),
  CarAvatar('rocket', 'rocket', "Raketa", '', "", 'car'),
];

CarAvatar avatarById(String id) => carAvatars.firstWhere((a) => a.id == id, orElse: () => carAvatars.first);
