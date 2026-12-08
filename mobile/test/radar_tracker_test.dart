import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:safe_road/core/radar_tracker.dart';
import 'package:safe_road/data/radar_db.dart';

/// Toshkentdagi haqiqiy radar (IIV ro'yxatidan).
const radarLat = 41.33969, radarLon = 69.25226;

/// Shimolga [speed] m/s tezlikda, radardan [startM] m janubdan boshlab, [eastM] m sharqroqdagi yo'ldan
/// soniyasiga bir nuqta. Har qadamda (masofa, ogohlantirish) qaytariladi.
List<(double, RadarAlert?)> driveNorth(RadarTracker t,
    {double startM = 900, double endM = 300, double speed = 15, double eastM = 0, double? heading = 0}) {
  final out = <(double, RadarAlert?)>[];
  final lon = radarLon + eastM / (111320 * math.cos(radarLat * math.pi / 180));
  for (var y = -startM; y <= endM; y += speed) {
    final lat = radarLat + y / 110540;
    final a = t.update(lat, lon, heading, speed);
    out.add((RadarTracker.distanceM(lat, lon, radarLat, radarLon), a));
  }
  return out;
}

void main() {
  final pts = [const RadarPoint(0, radarLat, radarLon, true)];

  test("radar: 500 m da 'Oldinda radar', 100 m da 'Yuz metrdan keyin radar', o'tgach jim", () {
    final t = RadarTracker(pts);
    final steps = driveNorth(t);
    final news = steps.where((s) => s.$2?.isNewStage == true).toList();
    expect(news.length, 2);
    expect(news[0].$2!.stage, 1);
    expect(news[0].$1, inInclusiveRange(485, 500));
    expect(news[1].$2!.stage, 2);
    expect(news[1].$1, inInclusiveRange(100, 118));
    // Radar yonidan o'tilgandan keyin (radardan shimolda 40 m dan ko'p) ogohlantirish yo'q.
    final after = steps.where((s) => s.$1 > 40 && s.$2 == null).length;
    expect(after, greaterThan(0));
    final lastAlert = steps.lastIndexWhere((s) => s.$2 != null);
    expect(steps[lastAlert].$1, lessThan(60));
  });

  test("koordinata yo'ldan 50 m chetda bo'lsa ham ikkala xabar aytiladi", () {
    final t = RadarTracker(pts);
    final news = driveNorth(t, eastM: 50).where((s) => s.$2?.isNewStage == true).toList();
    expect(news.map((s) => s.$2!.stage), [1, 2]);
  });

  test("yo'nalish hali noma'lum bo'lsa, yaqinlashilgan radar baribir aytiladi", () {
    final t = RadarTracker(pts);
    final news = driveNorth(t, heading: null).where((s) => s.$2?.isNewStage == true).toList();
    // Yo'nalishsiz faqat 30 m ichida (yoki oldin aytilgan bo'lsa) ogohlantiriladi.
    expect(news, isNotEmpty);
  });

  test('radardan uzoqlashayotganda ogohlantirish yo\'q', () {
    final t = RadarTracker(pts);
    // Radardan 100 m shimolda boshlab janubga emas, shimolga ketamiz (radar orqada).
    final steps = driveNorth(t, startM: -100, endM: 900);
    expect(steps.where((s) => s.$2 != null), isEmpty);
  });

  test("joyida turganda yangi ogohlantirish boshlanmaydi", () {
    final t = RadarTracker(pts);
    final a = t.update(radarLat - 300 / 110540, radarLon, 0, 0);
    expect(a, isNull);
    expect(t.nearestM, closeTo(300, 5));
  });

  test("burilishdan keyingi radar ham aytiladi", () {
    // Sharqqa ketyapmiz, 400 m dan keyin yo'l shimolga buriladi, radar burilishdan 300 m shimolda.
    final t = RadarTracker(pts);
    final cornerLat = radarLat - 300 / 110540;
    final mPerLon = 111320 * math.cos(radarLat * math.pi / 180);
    final news = <RadarAlert>[];
    for (var x = -700.0; x <= 0; x += 15) {
      final a = t.update(cornerLat, radarLon + x / mPerLon, 90, 15);
      if (a != null && a.isNewStage) news.add(a);
    }
    for (var y = 15.0; y <= 450; y += 15) {
      final a = t.update(cornerLat + y / 110540, radarLon, 0, 15);
      if (a != null && a.isNewStage) news.add(a);
    }
    expect(news.map((a) => a.stage), [1, 2]);
  });

  test("'faqat radarlar' rejimida kamera aytilmaydi, 'o'chiq' rejimida hech narsa", () {
    final cam = [const RadarPoint(0, radarLat, radarLon, false)];
    final t = RadarTracker(cam)..mode = 'radar';
    expect(driveNorth(t).where((s) => s.$2 != null), isEmpty);
    final t2 = RadarTracker(pts)..mode = 'off';
    expect(driveNorth(t2).where((s) => s.$2 != null), isEmpty);
  });

  test("radar yonidan o'tilganda bir marta 'Radardan chiqdingiz' hodisasi", () {
    final t = RadarTracker(pts);
    final lon = radarLon;
    var passedCount = 0;
    for (var y = -900.0; y <= 300; y += 15) {
      t.update(radarLat + y / 110540, lon, 0, 15);
      if (t.justPassed != null) passedCount++;
    }
    expect(passedCount, 1);
  });
}
