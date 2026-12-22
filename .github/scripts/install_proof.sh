#!/usr/bin/env bash
# The install proof, as one script: the emulator runner runs each line of an
# inline block in its own shell, so a variable set on one line is gone by the
# next and the loop never runs. Everything here is one process.
set -uo pipefail
PKG="${PKG:-com.aladdinadv.farmworld}"
TAP="${TAP:-800,618}"
adb install -r old.apk 2>&1 | tee install-old.log || true
adb shell pm list packages 2>/dev/null | grep -F "$PKG" | tee installed.txt || true
adb logcat -c || true
adb shell am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p "$PKG" 2>&1 | tee launch.log || true
sleep 40
adb exec-out screencap -p > step-00-menu.png || true
adb shell input tap "$TAP" || true
: > focus.txt
i=1
while [ "$i" -le 8 ]; do
    sleep 15
    adb exec-out screencap -p > "step-$i.png" || true
    adb shell dumpsys window 2>/dev/null | grep -E "mCurrentFocus" >> focus.txt || true
    i=$((i + 1))
done
adb logcat -d 2>/dev/null | grep -i "install:" > app-install.log || true
if grep -qi "packageinstaller" focus.txt; then
    echo "RESULT: PASS android's installer took the foreground"
else
    echo "RESULT: FAIL the installer never took the foreground"
fi
tail -5 focus.txt || true
