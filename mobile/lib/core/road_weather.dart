/// Ob-havodan yo'l holatini aniqlash (Open-Meteo ma'lumotlari, WMO ob-havo kodlari).
///
/// Haydovchi yo'l holatini qo'lda tanlamaydi: ilova harorat, yog'ingarchilik va qor
/// ma'lumotiga qarab yo'l quruq, ho'l, qorli yoki muzlagan bo'lishi mumkinligini o'zi aniqlaydi
/// va burilishdagi xavfsiz tezlikni shunga qarab hisoblaydi.
class RoadWeather {
  const RoadWeather({
    required this.surfaceId,
    required this.label,
    required this.temperature,
    required this.code,
    this.warning,
  });

  /// physics.dart dagi Surface.id: dry, wet, snow, ice.
  final String surfaceId;
  final String label;
  final double temperature;
  final int code;

  /// Haydovchiga aytiladigan ogohlantirish (muz, qor, kuchli yomg'ir), bo'lmasa null.
  final String? warning;

  bool get dangerous => surfaceId == 'ice' || surfaceId == 'snow';

  static const _snowCodes = {71, 73, 75, 77, 85, 86};
  static const _freezingCodes = {56, 57, 66, 67};
  static const _rainCodes = {51, 53, 55, 61, 63, 65, 80, 81, 82, 95, 96, 99};
  static const _fogCodes = {45, 48};

  /// [precipLast3h] — oxirgi 3 soatdagi yog'in (mm), [snowfall] — hozirgi qor (sm).
  static RoadWeather evaluate({
    required double temperature,
    required int code,
    double precipitation = 0,
    double precipLast3h = 0,
    double snowfall = 0,
  }) {
    final t = temperature.round();
    if (_freezingCodes.contains(code) || (temperature <= 0.5 && (precipitation > 0 || precipLast3h > 0.2))) {
      return RoadWeather(
        surfaceId: 'ice',
        label: "Muz xavfi ($t°C)",
        temperature: temperature,
        code: code,
        warning: "Diqqat: yo'l muzlagan bo'lishi mumkin. Sekin yuring, keskin tormoz bermang.",
      );
    }
    if (_snowCodes.contains(code) || snowfall > 0) {
      return RoadWeather(
        surfaceId: 'snow',
        label: "Qor ($t°C)",
        temperature: temperature,
        code: code,
        warning: "Qor yog'moqda: yo'l sirpanchiq, masofani oshiring.",
      );
    }
    if (_rainCodes.contains(code) || precipitation > 0 || precipLast3h > 0.5) {
      return RoadWeather(
        surfaceId: 'wet',
        label: "Ho'l yo'l ($t°C)",
        temperature: temperature,
        code: code,
        warning: code >= 63 && code != 80 ? "Kuchli yomg'ir: tezlikni pasaytiring, masofani oshiring." : null,
      );
    }
    if (temperature <= 2) {
      // Quruq, lekin sovuq: ko'priklar va soya joylarda muz bo'lishi mumkin.
      return RoadWeather(
        surfaceId: 'wet',
        label: "Sovuq ($t°C), ko'priklarda muz bo'lishi mumkin",
        temperature: temperature,
        code: code,
      );
    }
    return RoadWeather(
      surfaceId: 'dry',
      label: _fogCodes.contains(code) ? "Tuman ($t°C)" : "Quruq yo'l ($t°C)",
      temperature: temperature,
      code: code,
      warning: _fogCodes.contains(code) ? "Tuman: ko'rinish yomon, chiroqlarni yoqing." : null,
    );
  }
}
