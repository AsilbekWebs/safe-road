import 'package:flutter_test/flutter_test.dart';
import 'package:safe_road/core/road_weather.dart';

void main() {
  test('quruq va iliq', () {
    expect(RoadWeather.evaluate(temperature: 18, code: 0).surfaceId, 'dry');
  });
  test("yomg'ir — ho'l", () {
    expect(RoadWeather.evaluate(temperature: 8, code: 61, precipitation: 1.2).surfaceId, 'wet');
  });
  test("0°C atrofida yog'in — muz xavfi va ogohlantirish", () {
    final r = RoadWeather.evaluate(temperature: -1, code: 3, precipLast3h: 0.8);
    expect(r.surfaceId, 'ice');
    expect(r.warning, isNotNull);
  });
  test('muzlovchi yomg\'ir kodi — muz', () {
    expect(RoadWeather.evaluate(temperature: 1, code: 66).surfaceId, 'ice');
  });
  test('qor', () {
    expect(RoadWeather.evaluate(temperature: 3, code: 73, snowfall: 0.4).surfaceId, 'snow');
  });
  test("quruq, lekin sovuq — ehtiyot uchun ho'l deb olinadi", () {
    expect(RoadWeather.evaluate(temperature: 1, code: 1).surfaceId, 'wet');
  });
}
