# Safe Road

Yo'l harakati qoidalari va avariyalarning oldini olish ilovasi prototipi.

**Ochish:** https://asilbekwebs.github.io/safe-road/

**Android ilovasi (APK):** https://github.com/AsilbekWebs/safe-road/releases/latest/download/safe-road.apk

## Android ilovasi

Flutter loyihasi `mobile/` papkasida. Har bir o'zgarishdan keyin GitHub Actions (`.github/workflows/android.yml`):
1. testlarni ishga tushiradi (`mobile/test/`, shu jumladan radar mantig'i);
2. APK yig'adi va **Releases** bo'limiga joylaydi;
3. Android emulyatorda soxta GPS bilan Toshkentdagi radar yonidan 50 km/soat tezlikda o'tadi va
   "Oldinda radar" hamda "Yuz metrdan keyin radar" ovozlari chalinganini tekshiradi
   (ilova fonda va ekran o'chiq holatda ham).

O'rnatish: APK ni telefonda oching, "Noma'lum manbalardan o'rnatish"ga ruxsat bering.
Ilova hisob (login) va serversiz ishlaydi: sozlamalar, kontaktlar va belgilangan xavfli joylar telefonda saqlanadi.
Haydash ekrani — OpenStreetMap xaritasi: turgan joy (ko'k nuqta, harakatda yo'nalish strelkasi), radar va kameralar,
belgilangan xavfli joylar (xaritada uzoq bosib qo'shiladi), safar izi. Xarita uchun internet kerak,
ogohlantirishlar internetsiz ishlaydi. Joyida turganda GPS shovqini tezlik sifatida ko'rsatilmaydi (`SpeedFilter`).
Haydash rejimida kuzatuv foreground service sifatida ishlaydi (bildirishnomada "Safe Road ishlayapti"):
ekran o'chsa yoki navigator ochilsa ham radar aytiladi. Ovoz telefonning media ovozi balandligida chalinadi.

APK sinov kaliti (`mobile/ci/debug.keystore`) bilan imzolangan, shuning uchun yangi versiya eskisi ustidan o'rnatiladi.
Google Play uchun alohida maxfiy kalit kerak bo'ladi.

## Imkoniyatlar

- **Haydash.** Demo marshrut yoki **haqiqiy GPS**: tezlik, OpenStreetMap xaritasi, GPS izidan burilish radiusi,
  transport turi va yo'l holatiga qarab sirpanish yoki ag'darilish xavfi haqida ogohlantirish, safar bahosi va jurnali.
- **Burilish.** Xavfsiz tezlik kalkulyatori (sirpanish va ag'darilish chegaralari, viraj, to'xtash yo'li).
- **Charchoq.** Reaksiya testi va Karolinska uyquchanlik shkalasi.
- **O'rganish.** 10 ta vaziyatli kazus.
- **SOS.** Zarba sezilsa, 20 soniya ortga sanash va joylashuv bilan favqulodda xabar.
- **Radar va kameralar.** Harakat yo'nalishida oldinda turgan statsionar radar (500 m dan) va kamera (300 m dan) haqida ogohlantirish, xaritada belgilar.
  Harakat chizig'idan yon tomonga 60 m gacha siljigan radar ham aytiladi (ro'yxatdagi koordinatalar aniq emas), yon ko'chalardagisi aytilmaydi.
  Ovozli ogohlantirish (o'zbekcha): avval "Oldinda radar" / "Oldinda kamera", 100 m qolganda "Yuz metrdan keyin radar" / "Yuz metrdan keyin kamera"
  (`voice/` papkasidagi yozuvlar; ovoz ishlamasa signal chalinadi).

## Telefonda haqiqiy GPS

1. Telefonda yuqoridagi manzilni Chrome yoki Safari'da oching.
2. «Haydash» → **Haqiqiy GPS** tugmasini bosing va joylashuvga ruxsat bering
   (iPhone'da harakat sensoriga ham ruxsat so'raladi).
3. Telefonni ushlagichga mahkamlang. Ekran o'chmaydi, ogohlantirishlar ovoz va tebranish bilan beriladi.
4. Safarni tugatish uchun «Demo marshrut»ga qayting: natija jurnalga yoziladi.

Burilish radiusi GPS izidan aniqlanadi, ya'ni ilova burilishga kirgandan keyin ogohlantiradi.
Oldindan ogohlantirish uchun xarita ma'lumotlari keyingi bosqichda qo'shiladi.

## Radar va kameralar ma'lumoti

`radars.json` — O'zbekiston Respublikasi IIV e'lon qilgan "2025-yil yanvarigacha ishga tushirilgan onlayn rejimdagi
statsionar radar va kameralar" ro'yxati (gov.uz/oz/iiv/news/view/34435): 1751 ta yozuv, bir joydagilar birlashtirilgach
1376 ta nuqta, shundan 231 tasi radar. Ro'yxatdagi ayrim koordinatalarda xato bo'lishi mumkin; yangi o'rnatilgan
qurilmalar unda yo'q. Mobil radarlar ilovaga kiritilmaydi.

Xarita: © OpenStreetMap ishtirokchilari.
