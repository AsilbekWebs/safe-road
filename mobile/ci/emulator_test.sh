#!/usr/bin/env bash
# Android emulyatorda: APK o'rnatiladi va soxta GPS bilan Qamchiq dovonidagi (A373) burilishli yo'ldan
# 50 km/soat tezlikda o'tiladi. Ilova yo'l ma'lumotini internetdan (OpenStreetMap) oladi.
# Natija: logcat (SR ... qatorlari), ekran rasmlari.
set -x
APK="$1"; OUT="$2"; mkdir -p "$OUT"
PKG=uz.saferoad.safe_road
CI="$(dirname "$0")"
python3 "$CI/route_curvy.py" > "$OUT/route.txt" 2> "$OUT/route_info.txt" || true
wc -l "$OUT/route.txt"
if [ ! -s "$OUT/route.txt" ]; then echo "marshrut yo'q"; exit 0; fi
adb shell settings put secure location_mode 3 || true
adb shell cmd location set-location-enabled true || true
adb install -r -g "$APK" > "$OUT/install.txt" 2>&1
adb shell pm grant $PKG android.permission.ACCESS_FINE_LOCATION || true
adb shell pm grant $PKG android.permission.ACCESS_COARSE_LOCATION || true
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS || true
adb shell media volume --stream 3 --set 10 || true
read -r _ LON LAT < "$OUT/route.txt"
read -r _ LON2 LAT2 < <(sed -n 3p "$OUT/route.txt")
adb emu geo fix "$LON" "$LAT"
adb logcat -c
adb logcat -v time > "$OUT/logcat.txt" 2>&1 &
LOGPID=$!
adb shell am start -n $PKG/.MainActivity
sleep 12
# Yo'nalish aniqlanishi uchun ikki nuqta, keyin yo'l xaritasi yuklanishini kutamiz.
adb emu geo fix "$LON" "$LAT"; sleep 2; adb emu geo fix "$LON2" "$LAT2"; sleep 25
adb exec-out screencap -p > "$OUT/01_ochildi.png"
python3 "$CI/tap.py" "Safarni boshlash" || cp ui_dump_fail.xml "$OUT/" 2>/dev/null
sleep 3
adb exec-out screencap -p > "$OUT/02_boshlandi.png"
# Marshrut 3-deskriptordan o'qiladi: tsikl ichidagi "adb shell" stdin'ni yutib yubormasligi uchun.
while read -r I LON LAT <&3; do
  adb emu geo fix "$LON" "$LAT" < /dev/null
  sleep 1
  case "$I" in
    15|40|70|100|130|160|200|240|280) adb exec-out screencap -p > "$OUT/03_yolda_$I.png" ;;
    180) adb shell input keyevent KEYCODE_HOME < /dev/null
         echo "HOME at $(date +%T)" >> "$OUT/events.txt" ;;
    190) adb shell dumpsys notification --noredact < /dev/null | grep -A3 -i "saferoad" > "$OUT/notification.txt" || true
         adb shell input keyevent KEYCODE_SLEEP < /dev/null
         echo "SLEEP at $(date +%T)" >> "$OUT/events.txt" ;;
    225) adb shell input keyevent KEYCODE_WAKEUP < /dev/null
         adb shell am start -n $PKG/.MainActivity < /dev/null
         echo "WAKE at $(date +%T)" >> "$OUT/events.txt" ;;
  esac
done 3< "$OUT/route.txt"
sleep 3
adb exec-out screencap -p > "$OUT/04_oxiri.png"
kill $LOGPID || true
grep -E " SR |flutter|AndroidRuntime|FATAL|audioplayers|Geolocator" "$OUT/logcat.txt" > "$OUT/sr.txt" || true
adb shell dumpsys activity services $PKG > "$OUT/services.txt" 2>&1 || true
grep -c "SR pos" "$OUT/sr.txt" || true
grep "SR say\|SR road\|SR voice" "$OUT/sr.txt" | head -60 || true
exit 0
