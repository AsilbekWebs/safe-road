// Oldindagi burilishlarni qachon va qanday so'z bilan aytish.
//
// Ovozli xabar oldindan yozilgan qisqa bo'laklardan yig'iladi (assets/voice/<id>.mp3), masalan:
// "Uch yuz metrdan keyin" + "o'ngga keskin burilish" + "Tavsiya etilgan tezlik" + "qirq".
import 'dart:math' as math;

import 'curve_detector.dart';
import 'physics.dart';
import 'road_graph.dart';

class Phrase {
  const Phrase(this.clips, this.text, {this.critical = false});

  /// assets/voice/<id>.mp3 bo'laklari ketma-ketligi.
  final List<String> clips;

  /// To'liq matn: ekranda va qurilmada o'zbek TTS bo'lsa o'qish uchun.
  final String text;
  final bool critical;

  @override
  String toString() => '${clips.join('+')} «$text»';
}

/// Ovoz bo'laklari matni (NeuronAI orqali yoziladi).
final Map<String, String> voiceClipTexts = {
  'd500': 'Besh yuz metrdan keyin',
  'd300': 'Uch yuz metrdan keyin',
  'd200': 'Ikki yuz metrdan keyin',
  'd100': 'Yuz metrdan keyin',
  'ahead': 'Oldinda',
  'turn_l1': 'chapga burilish',
  'turn_r1': "o'ngga burilish",
  'turn_l2': 'chapga keskin burilish',
  'turn_r2': "o'ngga keskin burilish",
  'turn_l3': 'chapga juda keskin burilish',
  'turn_r3': "o'ngga juda keskin burilish",
  'series': 'ketma-ket burilishlar',
  'roundabout': 'aylanma harakat',
  'speed': 'Tavsiya etilgan tezlik',
  'descent': 'Oldinda tik pastlik',
  'gravel': "Oldinda shag'al yo'l",
  'dirt': "Oldinda tuproq yo'l",
  'slippery': "Yo'l sirpanchiq, ehtiyot bo'ling",
  'slowdown': 'Tezlikni pasaytiring',
  for (var n = 10; n <= 100; n += 5) 'n$n': numberWords(n),
};

String numberWords(int n) {
  const tens = ['', "o'n", 'yigirma', "o'ttiz", 'qirq', 'ellik', 'oltmish', 'yetmish', 'sakson', "to'qson"];
  if (n >= 100) return 'yuz';
  final t = n ~/ 10, u = n % 10;
  final head = tens[t];
  if (u == 0) return head;
  const units = ['', 'bir', 'ikki', 'uch', "to'rt", 'besh', 'olti', 'yetti', 'sakkiz', "to'qqiz"];
  return head.isEmpty ? units[u] : '$head ${units[u]}';
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Burilish va unga tegishli hisob-kitob (transport turi, qoplama, ob-havo hisobga olingan).
class CurveView {
  const CurveView({
    required this.curve,
    required this.apexLat,
    required this.apexLon,
    required this.advised,
    required this.limitKmh,
    required this.rollsFirst,
    required this.surfaceName,
  });

  final RoadCurve curve;
  final double apexLat;
  final double apexLon;

  /// Tavsiya etilgan tezlik (chegaraning 80%, 5 ga pastga yaxlitlangan), km/soat.
  final int? advised;

  /// Sirpanish yoki ag'darilish chegarasi, km/soat.
  final double limitKmh;
  final bool rollsFirst;
  final String surfaceName;

  double get startM => curve.startM;
  double get endM => curve.endM;
}

/// Burilishning nomi: "O'ngga keskin burilish".
String curveTitle(RoadCurve c) {
  final dir = c.left ? 'Chapga' : "O'ngga";
  switch (c.severity) {
    case 3:
      return '$dir juda keskin burilish';
    case 2:
      return '$dir keskin burilish';
    case 1:
      return '$dir burilish';
    default:
      return '$dir yumshoq burilish';
  }
}

class _Said {
  _Said(this.lat, this.lon, this.at);
  final double lat;
  final double lon;
  final DateTime at;
  bool slow = false;
}

class CurveAnnouncer {
  final List<_Said> _said = [];

  void reset() => _said.clear();

  /// Tezlikka qarab oldindan aytish masofasi.
  static double announceDistance(double speedKmh) {
    if (speedKmh >= 70) return 500;
    if (speedKmh >= 45) return 300;
    if (speedKmh >= 25) return 200;
    return 100;
  }

  /// Aytilishi kerak bo'lgan burilish: keskinroq yoki tezlik tavsiyadan yuqori.
  static bool isSignificant(CurveView c, double speedKmh) =>
      c.curve.severity >= 1 || (c.advised != null && c.advised! < speedKmh + 5);

  _Said? _find(CurveView c) {
    for (final s in _said) {
      if (haversineM(s.lat, s.lon, c.apexLat, c.apexLon) < 30) return s;
    }
    return null;
  }

  /// [curves] — masofa bo'yicha tartiblangan. Hozir aytiladigan xabar (yoki bo'sh ro'yxat).
  List<Phrase> update({required double speedKmh, required List<CurveView> curves, DateTime? now}) {
    final t = now ?? DateTime.now();
    _said.removeWhere((s) => t.difference(s.at) > const Duration(minutes: 20));
    if (speedKmh < 8) return const [];
    final bucket = announceDistance(speedKmh);
    for (var i = 0; i < curves.length; i++) {
      final c = curves[i];
      if (c.endM <= 0) continue;
      if (c.startM > bucket + 20) break;
      if (!isSignificant(c, speedKmh)) continue;
      final said = _find(c);
      if (said == null) {
        final rec = _Said(c.apexLat, c.apexLon, t);
        _said.add(rec);
        if (c.startM < 15) continue; // burilishning o'zidamiz: oldindan aytishga kech
        final series = <CurveView>[c];
        var j = i;
        while (j + 1 < curves.length && curves[j].curve.seriesNext) {
          j++;
          series.add(curves[j]);
        }
        for (final s in series.skip(1)) {
          if (_find(s) == null) _said.add(_Said(s.apexLat, s.apexLon, t));
        }
        return [introPhrase(series, speedKmh)];
      }
      final adv = c.advised;
      if (!said.slow && adv != null && speedKmh > adv + 5) {
        final need = brakingNeedM(speedKmh, adv.toDouble());
        if (c.startM <= math.max(60, need + 40)) {
          said.slow = true;
          return const [Phrase(['slowdown'], 'Tezlikni pasaytiring', critical: true)];
        }
      }
    }
    return const [];
  }

  static String distanceClip(double d) {
    if (d >= 440) return 'd500';
    if (d >= 260) return 'd300';
    if (d >= 170) return 'd200';
    if (d >= 75) return 'd100';
    return 'ahead';
  }

  static Phrase introPhrase(List<CurveView> series, double speedKmh) {
    final c = series.first;
    final distClip = distanceClip(c.startM);
    final multi = series.length >= 2;
    final sev = series.map((s) => s.curve.severity).reduce(math.max);
    final turnClip = multi ? 'series' : 'turn_${c.curve.left ? 'l' : 'r'}${math.max(1, c.curve.severity)}';
    int? adv;
    for (final s in series) {
      final a = s.advised;
      if (a != null) adv = adv == null ? a : math.min(adv, a);
    }
    final clips = <String>[distClip, turnClip];
    var text = _cap('${voiceClipTexts[distClip]} ${voiceClipTexts[turnClip]}.');
    if (adv != null && adv <= 100 && (adv < speedKmh + 10 || sev >= 2)) {
      final n = math.max(10, (adv ~/ 5) * 5);
      clips
        ..add('speed')
        ..add('n$n');
      text += ' ${voiceClipTexts['speed']} ${numberWords(n)}.';
    }
    return Phrase(clips, text, critical: sev >= 3);
  }
}
