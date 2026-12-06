"""Ekranda matni (yoki content-desc) berilgan matnni o'z ichiga olgan elementni topib bosadi."""
import re
import subprocess
import sys
import time

want = sys.argv[1]
for attempt in range(10):
    subprocess.run(["adb", "shell", "uiautomator", "dump", "/sdcard/ui.xml"], capture_output=True)
    xml = subprocess.run(["adb", "shell", "cat", "/sdcard/ui.xml"], capture_output=True, text=True).stdout
    for node in re.finditer(r"<node [^>]*>", xml):
        n = node.group(0)
        text = " ".join(re.findall(r'(?:text|content-desc)="([^"]*)"', n))
        if want in text:
            b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
            if b:
                x1, y1, x2, y2 = map(int, b.groups())
                x, y = (x1 + x2) // 2, (y1 + y2) // 2
                print(f"tap '{want}' at {x},{y}")
                subprocess.run(["adb", "shell", "input", "tap", str(x), str(y)])
                sys.exit(0)
    time.sleep(3)
print(f"'{want}' topilmadi")
open("ui_dump_fail.xml", "w").write(xml)
sys.exit(1)
