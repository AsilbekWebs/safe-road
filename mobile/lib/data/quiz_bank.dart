// Internetsiz ishlashi uchun kazuslar to'plami (backenddagi seed_demo bilan bir xil).
import 'package:flutter/material.dart';

class QuizQuestion {
  const QuizQuestion({
    required this.text,
    required this.options,
    required this.correct,
    required this.explanation,
    required this.icon,
  });

  final String text;
  final List<String> options;
  final int correct;
  final String explanation;
  final IconData icon;
}

const List<QuizQuestion> quizBank = [
  QuizQuestion(
    icon: Icons.add_road,
    text: "Svetofor va belgilar yo'q, yo'llar teng ahamiyatli. Siz A avtomobilidasiz va to'g'riga ketyapsiz, "
        "B o'ng tomondan chorrahaga yaqinlashmoqda. Kim birinchi o'tadi?",
    options: ["A, ya'ni men", 'B', 'Chorrahaga kim birinchi yetib kelsa'],
    correct: 1,
    explanation: "Teng ahamiyatli yo'llar chorrahasida o'ng tomondan yaqinlashayotgan transportga yo'l beriladi. "
        "B siz uchun o'ng tomonda, shuning uchun B birinchi o'tadi.",
  ),
  QuizQuestion(
    icon: Icons.turn_left,
    text: "Ikkala yo'nalishga ham yashil chiroq yonib turibdi. Siz (A) chapga burilmoqchisiz, B qarshidan "
        "to'g'riga ketmoqda. Kim birinchi o'tadi?",
    options: ['A, chapga burilayotgan', "B, to'g'riga ketayotgan", 'Ikkalasi bir vaqtda'],
    correct: 1,
    explanation: "Yashil chiroqda chapga burilayotgan yoki qayrilib olayotgan haydovchi qarama-qarshi yo'nalishdan "
        "to'g'riga va o'ngga ketayotgan transportga yo'l berishi shart.",
  ),
  QuizQuestion(
    icon: Icons.directions_walk,
    text: "Svetofor yo'q. Piyoda yo'lni o'tish joyidan kesib o'tmoqda. Nima qilasiz?",
    options: [
      "Tovush signali berib, o'tib ketaman",
      "Tezlikni pasaytirib, kerak bo'lsa to'xtab, piyodaga yo'l beraman",
      "Piyoda menga yo'l berishi kerak",
    ],
    correct: 1,
    explanation: "Tartibga solinmagan piyodalar o'tish joyida haydovchi yo'lni kesib o'tayotgan piyodaga yo'l berishi "
        "shart. Tezlikni oldindan pasaytiring: piyoda ko'pincha to'satdan chiqadi.",
  ),
  QuizQuestion(
    icon: Icons.traffic,
    text: 'Svetoforda sariq chiroq miltillab turibdi. Bu nimani bildiradi?',
    options: [
      "Harakat taqiqlanadi, to'xtash shart",
      'Chorraha tartibga solinmagan: ustuvorlik belgilari va qoidalariga amal qilinadi',
      'Bu signal faqat piyodalar uchun',
    ],
    correct: 1,
    explanation: "Miltillovchi sariq signal harakatga ruxsat beradi va xavf haqida ogohlantiradi. Chorraha tartibga "
        "solinmagan hisoblanadi: ustuvorlik belgilari, ular bo'lmasa o'ng tomondagi transportga yo'l berish qoidasi amal qiladi.",
  ),
  QuizQuestion(
    icon: Icons.back_hand,
    text: "Siz uchun yashil chiroq yonib turibdi, lekin tartibga soluvchi qo'lini yuqoriga ko'tardi. Nima qilasiz?",
    options: [
      'Yashil yonib turibdi, davom etaman',
      "Tartibga soluvchiga bo'ysunaman va to'xtayman",
      "Tezlikni oshirib, tezroq o'tib olaman",
    ],
    correct: 1,
    explanation: "Tartibga soluvchining ishoralari svetofor va yo'l belgilaridan ustun turadi. Qo'lning yuqoriga "
        "ko'tarilishi barcha uchun harakat taqiqlanganini bildiradi; faqat xavfsiz to'xtashga ulgurmaganlar harakatni davom ettiradi.",
  ),
  QuizQuestion(
    icon: Icons.local_hospital,
    text: "Orqangizdan ko'k chiroqlari miltillagan, maxsus tovush signali yoqilgan tez yordam mashinasi kelmoqda. "
        'Nima qilasiz?',
    options: [
      'Tezlikni oshirib, oldinda ketaveraman',
      "Xavfsiz tarzda o'ng bo'lakka o'tib, yo'l beraman",
      'Joyimda keskin to\'xtayman',
    ],
    correct: 1,
    explanation: "Ko'k miltillovchi chiroq va maxsus tovush signali yoqilgan transportga yo'l berish shart. Yo'lni "
        "xavfsiz bo'shating: burilish chirog'ini yoqib, o'ng bo'lakka o'ting, keskin tormoz bermang.",
  ),
  QuizQuestion(
    icon: Icons.speed,
    text: "Tezlik 50 dan 100 km/soatga oshsa, tormoz yo'li necha marta uzayadi?",
    options: ['2 marta', '4 marta', "Deyarli o'zgarmaydi"],
    correct: 1,
    explanation: "Tormoz yo'li tezlik kvadratiga proporsional: S = v²/(2μg). Quruq asfaltda (μ ≈ 0,7) 50 km/soatda "
        "≈ 14 m, 100 km/soatda ≈ 56 m. Bunga reaksiya vaqtidagi (≈ 1 s) yo'l ham qo'shiladi: yana 14 va 28 m.",
  ),
  QuizQuestion(
    icon: Icons.water_drop,
    text: "Yomg'ir yog'yapti. Siz radiusi 100 m bo'lgan burilishga 90 km/soat tezlikda yaqinlashyapsiz. Nima bo'ladi?",
    options: ["Xavfsiz o'tadi", 'Tashqariga sirpanib chiqib ketish xavfi bor', 'Faqat yuk mashinasi uchun xavfli'],
    correct: 1,
    explanation: "Ho'l asfaltda μ ≈ 0,45. Sirpanish chegarasi v = √(μ·g·R) = √(0,45·9,81·100) ≈ 21 m/s ≈ 76 km/soat. "
        "90 km/soat bu chegaradan yuqori. «Burilish» bo'limida o'zingiz hisoblab ko'ring.",
  ),
  QuizQuestion(
    icon: Icons.airport_shuttle,
    text: 'Baland va tor mikroavtobus hamda past va keng yengil avtomobil bir xil burilishga kirmoqda. '
        "Qaysi biri kichikroq tezlikda ag'dariladi?",
    options: ['Baland va tor mikroavtobus', 'Past va keng yengil avtomobil', "Farqi yo'q"],
    correct: 0,
    explanation: "Ag'darilishga turg'unlik B/2h nisbatiga bog'liq: B — g'ildiraklar izi, h — og'irlik markazi "
        "balandligi. Baland va tor transportda bu nisbat kichik, shuning uchun u kichikroq tezlikda ag'dariladi.",
  ),
  QuizQuestion(
    icon: Icons.phone_disabled,
    text: 'Harakat vaqtida telefonda gaplashish mumkinmi?',
    options: ["Qisqa qo'ng'iroq bo'lsa mumkin", "Faqat qo'lsiz (hands-free) qurilma orqali", 'Tezlik past bo\'lsa mumkin'],
    correct: 1,
    explanation: "Harakat vaqtida qo'lsiz gaplashish qurilmasi bilan jihozlanmagan telefondan foydalanish taqiqlanadi. "
        "Ekranga 2 soniya qarash 60 km/soatda ≈ 33 m yo'lni ko'rmasdan bosib o'tish demakdir.",
  ),
];
