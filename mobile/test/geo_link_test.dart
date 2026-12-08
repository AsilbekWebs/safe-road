import 'package:flutter_test/flutter_test.dart';
import 'package:safe_road/core/geo_link.dart';

void main() {
  test('geo:lat,lon', () {
    final g = parseGeoLink('geo:41.311081,69.240562')!;
    expect(g.lat, closeTo(41.311081, 1e-6));
    expect(g.lon, closeTo(69.240562, 1e-6));
  });
  test('Telegram: geo:0,0?q=lat,lon(Nom)', () {
    final g = parseGeoLink('geo:0,0?q=41.3111,69.2406(Chorsu bozori)')!;
    expect(g.lat, closeTo(41.3111, 1e-6));
    expect(g.label, 'Chorsu bozori');
  });
  test('geo:lat,lon?q=lat,lon', () {
    final g = parseGeoLink('geo:41.3,69.2?q=41.3,69.2')!;
    expect(g.hasPoint, isTrue);
  });
  test('geo: manzil matni', () {
    final g = parseGeoLink('geo:0,0?q=Toshkent+Amir+Temur+ko%27chasi')!;
    expect(g.hasPoint, isFalse);
    expect(g.query, contains('Amir Temur'));
  });
  test('google.navigation', () {
    expect(parseGeoLink('google.navigation:q=41.2995,69.2401&mode=d')!.lon, closeTo(69.2401, 1e-6));
  });
  test('Google Maps havolalari', () {
    expect(parseGeoLink('https://maps.google.com/?q=41.2995,69.2401')!.lat, closeTo(41.2995, 1e-6));
    expect(parseGeoLink('https://www.google.com/maps/place/Chorsu/@41.3268,69.2366,17z')!.lon, closeTo(69.2366, 1e-6));
  });
  test("Yandex: avval uzunlik, keyin kenglik", () {
    final g = parseGeoLink('https://yandex.uz/maps/10335/tashkent/?ll=69.279737%2C41.311151&z=12')!;
    expect(g.lat, closeTo(41.311151, 1e-6));
    expect(g.lon, closeTo(69.279737, 1e-6));
  });
  test("noto'g'ri havola", () {
    expect(parseGeoLink('https://example.com/abc'), isNull);
    expect(parseGeoLink('geo:0,0'), isNull);
  });
}
