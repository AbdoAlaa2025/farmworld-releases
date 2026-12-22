#!/usr/bin/env bash
# The install proof, as one script: the emulator runner runs each line of an
# inline block in its own shell, so a variable set on one line is gone by the
# next and the loop never runs. Everything here is one process.
#
# Android's "Viewing full screen / Got it" card sits above the game and eats the
# taps: it held the focus for a whole run and made a working update button look
# dead. It is dismissed before anything else, and the run only reports PASS when
# the package installer itself is the focused window.
set -uo pipefail
PKG="${PKG:-com.aladdinadv.farmworld}"
TAP="${TAP:-800,618}"
GOT_IT="${GOT_IT:-1030,355}"

adb install -r old.apk 2>&1 | tee install-old.log || true
adb shell pm list packages 2>/dev/null | grep -F "$PKG" | tee installed.txt || true
adb shell settings put secure immersive_mode_confirmations confirmed || true
adb logcat -c || true
adb shell am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p "$PKG" 2>&1 | tee launch.log || true
sleep 40

focused() {
    adb shell dumpsys window 2>/dev/null | grep -E "mCurrentFocus" | head -1
}
if focused | grep -qi "ImmersiveModeConfirmation"; then
    echo "dismissing the full screen card"
    adb shell input tap "$GOT_IT" || true
    sleep 3
    focused | grep -qi "ImmersiveModeConfirmation" && adb shell input keyevent KEYCODE_BACK || true
    sleep 2
fi

adb exec-out screencap -p > step-00-menu.png || true
adb shell input tap "$TAP" || true
: > focus.txt
i=1
while [ "$i" -le 10 ]; do
    sleep 15
    adb exec-out screencap -p > "step-$i.png" || true
    focused >> focus.txt || true
    if focused | grep -qi "packageinstaller"; then
        adb exec-out screencap -p > installer.png || true
        break
    fi
    i=$((i + 1))
done
adb logcat -d 2>/dev/null | grep -i "install:" > app-install.log || true
tail -5 focus.txt || true
if grep -qi "packageinstaller" focus.txt; then
    echo "RESULT: PASS android's installer took the foreground"
else
    echo "RESULT: FAIL the installer never took the foreground"
    exit 1
fi
