"""Deletes up to 40 characters at the end of the focused field, then types. adb cannot type accents or other
non-ASCII text: they are stripped, and the script says so.
Usage: ANDROID_SERIAL=<serial> python3 -s scripts/type.py "text" """
import re, shutil, subprocess, sys, unicodedata
from pathlib import Path

ADB = shutil.which("adb") or str(Path.home() / "Android/Sdk/platform-tools/adb")
t = unicodedata.normalize("NFKD", sys.argv[1]).encode("ascii", "ignore").decode()
subprocess.run([ADB, "shell", "input", "keyevent", "KEYCODE_MOVE_END"])
subprocess.run([ADB, "shell", "input", "keyevent", *(["67"] * 40)])  # 40 backspaces
e = re.sub(r"([\\'\"`$&|;<>()*~#])", r"\\\1", t).replace(" ", "%s")
subprocess.run([ADB, "shell", "input", "text", e])
if t != sys.argv[1]:
    print(f"typed {t!r} instead of {sys.argv[1]!r}: adb cannot type non-ASCII text (a tool limit, not an app bug)")
print("typed: check it on the next screenshot")
