#!/usr/bin/env bash
# Android emulyatorda: APK o'rnatiladi, haydash rejimi yoqiladi va soxta GPS bilan radar yonidan o'tiladi.
# Natija: logcat (SR ... qatorlari), ekran rasmlari.
set -x
APK="$1"; OUT="$2"; mkdir -p "$OUT"
PKG=uz.saferoad.safe_road
CI="$(dirname "$0")"
adb shell settings put secure location_mode 3 || true
adb shell cmd location set-location-enabled true || true
adb install -r -g "$APK" > "$OUT/install.txt" 2>&1
adb shell pm grant $PKG android.permission.ACCESS_FINE_LOCATION || true
adb shell pm grant $PKG android.permission.ACCESS_COARSE_LOCATION || true
adb shell media volume --stream 3 --set 10 || true
read -r _ LON LAT < <(python3 "$CI/route.py" | head -1)
adb emu geo fix "$LON" "$LAT"
adb logcat -c
adb logcat -v time > "$OUT/logcat.txt" 2>&1 &
LOGPID=$!
adb shell am start -n $PKG/.MainActivity
sleep 15
adb emu geo fix "$LON" "$LAT"
adb exec-out screencap -p > "$OUT/01_ochildi.png"
python3 "$CI/tap.py" "Haydashni boshlash" || cp ui_dump_fail.xml "$OUT/" 2>/dev/null
sleep 5
adb exec-out screencap -p > "$OUT/02_boshlandi.png"
python3 "$CI/route.py" | while read -r I LON LAT; do
  adb emu geo fix "$LON" "$LAT"
  sleep 1
  case "$I" in
    30) adb exec-out screencap -p > "$OUT/03_oldinda_radar.png" ;;
    59) adb exec-out screencap -p > "$OUT/04_yuz_metr.png" ;;
    80) adb exec-out screencap -p > "$OUT/05_otib_ketdi.png" ;;
  esac
done
sleep 3
kill $LOGPID || true
grep -E " SR |flutter|AndroidRuntime|FATAL|audioplayers|Geolocator" "$OUT/logcat.txt" > "$OUT/sr.txt" || true
grep -c "SR pos" "$OUT/sr.txt" || true
grep "SR radar\|SR voice" "$OUT/sr.txt" || true
exit 0
