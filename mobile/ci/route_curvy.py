"""Emulyator uchun GPS marshruti: Qamchiq dovonidagi (A373) eng ko'p keskin burilishli 4 km,
50 km/soat tezlikda, har soniyada bitta nuqta. Har qatorda: i lon lat.
Marshrut OSRM'dan (OpenStreetMap yo'llari bo'yicha) olinadi."""
import json
import math
import signal
import sys
import urllib.request

signal.signal(signal.SIGPIPE, signal.SIG_DFL)
URL = ("https://router.project-osrm.org/route/v1/driving/70.1436,41.0162;71.1066,40.8747"
       "?overview=full&geometries=geojson")
req = urllib.request.Request(URL, headers={"User-Agent": "SafeRoad-CI/0.4"})
coords = json.load(urllib.request.urlopen(req, timeout=60))["routes"][0]["geometry"]["coordinates"]
lat0, lon0 = coords[0][1], coords[0][0]
kx, ky = 111320 * math.cos(math.radians(lat0)), 110540.0
pts = [((lon - lon0) * kx, (lat - lat0) * ky) for lon, lat in coords]

STEP = 5.0
def resample(p):
    out = [p[0]]; carry = 0.0
    for a, b in zip(p, p[1:]):
        L = math.dist(a, b)
        if L < 1e-9:
            continue
        pos = STEP - carry
        while pos <= L + 1e-9:
            t = pos / L
            out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
            pos += STEP
        carry = L - (pos - STEP)
    return out

q = resample(pts)
h = []
prev = 0
for i in range(len(q) - 1):
    a = math.atan2(q[i + 1][1] - q[i][1], q[i + 1][0] - q[i][0])
    if not h:
        h.append(a)
    else:
        d = a - prev
        while d > math.pi: d -= 2 * math.pi
        while d <= -math.pi: d += 2 * math.pi
        h.append(h[-1] + d)
    prev = a
# 40 m oynadagi egrilik > 1/100 bo'lgan joylar soni — "keskinlik" o'lchovi
sharp = [0] * len(h)
for i in range(len(h)):
    lo, hi = max(0, i - 4), min(len(h) - 1, i + 4)
    if hi > lo and abs(h[hi] - h[lo]) / ((hi - lo) * STEP) > 1 / 100:
        sharp[i] = 1
win = int(4000 / STEP)
best, best_i = -1, 0
acc = sum(sharp[:win])
for i in range(0, len(sharp) - win, 10):
    s = sum(sharp[i:i + win])
    if s > best:
        best, best_i = s, i
start = max(0, best_i - int(400 / STEP))
v = 50 / 3.6
n = 0
d = 0.0
idx = float(start)
end = min(len(q) - 1, best_i + win)
while idx <= end:
    x, y = q[int(idx)]
    print(n, f"{lon0 + x / kx:.6f}", f"{lat0 + y / ky:.6f}")
    n += 1
    idx += v / STEP
print(f"# start={start * STEP:.0f} m sharp={best}", file=sys.stderr)
