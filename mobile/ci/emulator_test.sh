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
    33) adb exec-out screencap -p > "$OUT/03_oldinda_radar.png" ;;
    38) # Ilova fonga o'tadi (boshqa ilova ochilgandek), keyin ekran o'chadi:
        # 100 m ogohlantirishi shu holatda ham aytilishi kerak (foreground service).
        adb shell input keyevent KEYCODE_HOME
        echo "HOME at $(date +%T)" >> "$OUT/events.txt" ;;
    44) adb shell dumpsys notification --noredact | grep -A3 -i "saferoad" > "$OUT/notification.txt" || true
        adb exec-out screencap -p > "$OUT/04_fonda.png"
        adb shell input keyevent KEYCODE_SLEEP
        echo "SLEEP at $(date +%T)" >> "$OUT/events.txt" ;;
    75) adb shell input keyevent KEYCODE_WAKEUP
        adb shell am start -n $PKG/.MainActivity
        echo "WAKE at $(date +%T)" >> "$OUT/events.txt" ;;
    80) adb exec-out screencap -p > "$OUT/05_otib_ketdi.png" ;;
  esac
done
sleep 3
kill $LOGPID || true
grep -E " SR |flutter|AndroidRuntime|FATAL|audioplayers|Geolocator" "$OUT/logcat.txt" > "$OUT/sr.txt" || true
adb shell dumpsys activity services $PKG > "$OUT/services.txt" 2>&1 || true
grep -c "SR pos" "$OUT/sr.txt" || true
grep "SR radar\|SR voice" "$OUT/sr.txt" || true
exit 0
