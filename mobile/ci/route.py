"""Emulyator uchun GPS marshruti: Toshkentdagi radar (IIV ro'yxati, 41.33969, 69.25226) tomon
janubdan shimolga 50 km/soat tezlikda, radar yonidan o'tib, 300 m nariga. Har qatorda: i lon lat."""
import math
import signal
import sys

signal.signal(signal.SIGPIPE, signal.SIG_DFL)

RLAT, RLON = 41.33969, 69.25226
v = 50 / 3.6
k = 111320 * math.cos(math.radians(RLAT))
xoff = float(sys.argv[1]) if len(sys.argv) > 1 else 0.0  # yo'l radardan shuncha m sharqroqdan o'tadi
i = 0
y = -900.0
while y <= 300:
    print(i, f"{RLON + xoff / k:.6f}", f"{RLAT + y / 110540:.6f}")
    y += v
    i += 1
