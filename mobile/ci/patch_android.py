"""`flutter create --platforms=android .` dan keyin Android loyihasini sozlaydi.

* ruxsatlar: internet, aniq joylashuv, joylashuv uchun foreground service, wake lock, tebranish;
* Android 11+ uchun <queries>: TTS dvigateli, telefon/SMS/brauzer (SOS va havolalar uchun);
* ilova nomi "Safe Road" va ikonka.
"""
import pathlib
import re
import shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent
android = ROOT / "android"
manifest = android / "app/src/main/AndroidManifest.xml"
s = manifest.read_text(encoding="utf-8")

perms = [
    "android.permission.INTERNET",
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_LOCATION",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.WAKE_LOCK",
    "android.permission.VIBRATE",
    "android.permission.RECORD_AUDIO",
]
block = "".join(f'    <uses-permission android:name="{p}"/>\n' for p in perms if p not in s)
s = s.replace("    <application", block + "    <application", 1)

s = re.sub(r'android:label="[^"]*"', 'android:label="Safe Road"', s, count=1)

queries = """        <intent>
            <action android:name="android.intent.action.TTS_SERVICE"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.DIAL"/>
            <data android:scheme="tel"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.SENDTO"/>
            <data android:scheme="smsto"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="sms"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="https"/>
        </intent>
        <intent>
            <action android:name="android.media.action.IMAGE_CAPTURE"/>
        </intent>
        <intent>
            <action android:name="android.speech.RecognitionService"/>
        </intent>
"""
if "<queries>" in s:
    s = s.replace("<queries>", "<queries>\n" + queries, 1)
else:
    s = s.replace("</manifest>", "    <queries>\n" + queries + "    </queries>\n</manifest>", 1)
manifest.write_text(s, encoding="utf-8")

# Telegram, WhatsApp va brauzerdan "xaritada ochish": geo:, google.navigation:, Google/Yandex xarita havolalari.
links = """            <meta-data android:name="flutter_deeplinking_enabled" android:value="false"/>
            <intent-filter>
                <action android:name="android.intent.action.VIEW"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <category android:name="android.intent.category.BROWSABLE"/>
                <data android:scheme="geo"/>
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.VIEW"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <data android:scheme="google.navigation"/>
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.VIEW"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <category android:name="android.intent.category.BROWSABLE"/>
                <data android:scheme="https"/>
                <data android:host="maps.google.com"/>
                <data android:host="yandex.uz"/>
                <data android:host="yandex.ru"/>
                <data android:host="yandex.com"/>
                <data android:pathPrefix="/maps"/>
            </intent-filter>
"""
s = s.replace("        </activity>", links + "        </activity>", 1)
manifest.write_text(s, encoding="utf-8")

# Yandex MapKit: minSdk 26 va Google joylashuv xizmati.
for name in ("build.gradle.kts", "build.gradle"):
    g = android / "app" / name
    if not g.exists():
        continue
    t = g.read_text(encoding="utf-8")
    t = re.sub(r"minSdk(Version)?\s*=?\s*flutter\.minSdkVersion", "minSdk = 26" if name.endswith("kts") else "minSdkVersion 26", t)
    dep = 'implementation("com.google.android.gms:play-services-location:21.3.0")' if name.endswith("kts") \
        else "implementation 'com.google.android.gms:play-services-location:21.3.0'"
    t += "\ndependencies {\n    " + dep + "\n}\n"
    g.write_text(t, encoding="utf-8")

for d in (ROOT / "ci/icons").iterdir():
    target = android / "app/src/main/res" / d.name
    target.mkdir(parents=True, exist_ok=True)
    shutil.copy(d / "ic_launcher.png", target / "ic_launcher.png")

print(s)
