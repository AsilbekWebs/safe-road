// Charchoq xulosasi: reaksiya median (ms) va Karolinska uyquchanlik shkalasi (1–9).
import 'dart:math' as math;

enum FatigueLevel { unknown, ok, warn, bad }

const List<String> kssLabels = [
  'Juda ham hushyor',
  'Juda hushyor',
  'Hushyor',
  'Ancha hushyor',
  'Na hushyor, na uyquchan',
  'Uyquchanlikning ayrim belgilari bor',
  'Uyquchan, lekin hushyor turish uchun kuch sarflamayapman',
  'Uyquchan, hushyor turish uchun kuch sarflayapman',
  'Juda uyquchan, uyqu bilan kurashyapman',
];

int medianOf(List<int> values) {
  final s = [...values]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : ((s[m - 1] + s[m]) / 2).round();
}

FatigueLevel fatigueLevel({int? medianMs, int? kss}) {
  var level = -1;
  if (medianMs != null) {
    level = math.max(level, medianMs <= 350 ? 0 : (medianMs <= 500 ? 1 : 2));
  }
  if (kss != null) {
    level = math.max(level, kss <= 5 ? 0 : (kss <= 7 ? 1 : 2));
  }
  switch (level) {
    case 0:
      return FatigueLevel.ok;
    case 1:
      return FatigueLevel.warn;
    case 2:
      return FatigueLevel.bad;
    default:
      return FatigueLevel.unknown;
  }
}

String fatigueTitle(FatigueLevel level) {
  switch (level) {
    case FatigueLevel.ok:
      return 'Haydashga tayyorsiz';
    case FatigueLevel.warn:
      return "Ehtiyot bo'ling";
    case FatigueLevel.bad:
      return "Rulga o'tirmang";
    case FatigueLevel.unknown:
      return "Testdan o'ting";
  }
}

String fatigueAdvice(FatigueLevel level) {
  switch (level) {
    case FatigueLevel.ok:
      return 'Har 2 soatda 15 daqiqa dam olishni unutmang.';
    case FatigueLevel.warn:
      return "15–20 daqiqa dam oling, keyin testni qayta o'ting.";
    case FatigueLevel.bad:
      return 'Uxlab oling yoki boshqa haydovchi bilan almashing.';
    case FatigueLevel.unknown:
      return "Reaksiya testi va o'z holatingizga bergan baho asosida xulosa chiqariladi.";
  }
}
