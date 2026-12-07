import 'package:flutter_test/flutter_test.dart';
import 'package:safe_road/core/speed_filter.dart';

const lat0 = 41.3111, lon0 = 69.2797;
final t0 = DateTime(2026, 12, 7, 21, 0);

void main() {
  test("joyida turibdi, telefon 1,4 m/s (5 km/soat) shovqin beradi: 0 ko'rsatiladi", () {
    final f = SpeedFilter();
    for (var i = 0; i < 20; i++) {
      final v = f.update(
        lat: lat0 + (i.isEven ? 0.00003 : -0.00003),
        lon: lon0,
        time: t0.add(Duration(seconds: i)),
        speed: i.isEven ? 1.4 : 0.6,
        speedAccuracy: i % 3 == 0 ? 1.5 : 0,
        accuracy: 12,
      );
      expect(v, 0, reason: 'qadam $i');
    }
  });

  test("telefon 0 beradi, nuqtalar 4 m sakraydi: 0", () {
    final f = SpeedFilter();
    f.update(lat: lat0, lon: lon0, time: t0, speed: 12); // avval haydagan
    var last = 1.0;
    for (var i = 1; i < 10; i++) {
      last = f.update(lat: lat0 + (i.isEven ? 0.00004 : 0), lon: lon0, time: t0.add(Duration(seconds: i)), speed: 0, accuracy: 8);
    }
    expect(last, 0);
  });

  test('haydayapti: telefon tezligi o\'zgarmay beriladi', () {
    final f = SpeedFilter();
    expect(f.update(lat: lat0, lon: lon0, time: t0, speed: 15, speedAccuracy: 0.8, accuracy: 5), 15);
  });

  test("tezlik bermaydigan qurilma (emulyator): masofa va vaqtdan, shovqin esa 0", () {
    final f = SpeedFilter();
    // 4 m atrofida sakrash, aniqlik 8 m: harakat yo'q
    for (var i = 0; i < 8; i++) {
      expect(f.update(lat: lat0 + (i.isEven ? 0.000036 : 0), lon: lon0, time: t0.add(Duration(seconds: i)), speed: 0, accuracy: 8), 0);
    }
    // 50 km/soat (13,9 m/s) shimolga
    final f2 = SpeedFilter();
    double v = 0;
    for (var i = 0; i < 6; i++) {
      v = f2.update(lat: lat0 + i * 13.9 / 111195, lon: lon0, time: t0.add(Duration(seconds: i)), speed: 0, accuracy: 3);
    }
    expect(v, closeTo(13.9, 0.3));
  });
}
