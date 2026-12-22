#!/usr/bin/env bash
# The install proof, as one script: the emulator runner runs each line of an
# inline block in its own shell, so a variable set on one line is gone by the
# next and the loop never runs. Everything here is one process.
#
# Two things made a working update button look dead before this: Android's
# "Viewing full screen / Got it" card held the focus and ate the taps, and the
# app itself needed longer than a fixed sleep to reach the foreground. So the
# script waits for the app to be the focused window, clears the card, and only
# reports PASS when the package installer is the focused window.
set -uo pipefail
PKG="${PKG:-com.aladdinadv.farmworld}"
TAP="${TAP:-800,618}"
GOT_IT="${GOT_IT:-1030,355}"
# The update dialog puts "نزّل التحديث" (download) here, and the install button
# takes the same place once the download finishes.
DOWNLOAD_TAP="${DOWNLOAD_TAP:-915,400}"

focused() {
    adb shell dumpsys window 2>/dev/null | grep -E "mCurrentFocus" | head -1
}

adb install -r old.apk 2>&1 | tee install-old.log || true
adb shell pm list packages 2>/dev/null | grep -F "$PKG" | tee installed.txt || true
adb shell settings put secure immersive_mode_confirmations confirmed || true
adb logcat -c || true
adb shell am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p "$PKG" 2>&1 | tee launch.log || true

i=1
while [ "$i" -le 12 ]; do
    sleep 10
    if focused | grep -q "$PKG"; then
        echo "the app is in the foreground after $((i * 10))s"
        break
    fi
    i=$((i + 1))
done
if ! focused | grep -q "$PKG"; then
    adb logcat -d 2>/dev/null | grep -iE "farmworld|AndroidRuntime|FATAL" | tail -40 > crash.log || true
    adb exec-out screencap -p > step-00-menu.png || true
    echo "RESULT: FAIL the app never reached the foreground"
    exit 1
fi

if focused | grep -qi "ImmersiveModeConfirmation"; then
    adb shell input tap "$GOT_IT" || true
    sleep 3
fi
adb exec-out screencap -p > step-00-menu.png || true
adb shell input tap "$TAP" || true
sleep 8
adb exec-out screencap -p > step-dialog.png || true
adb shell input tap "$DOWNLOAD_TAP" || true
: > focus.txt
i=1
while [ "$i" -le 18 ]; do
    sleep 12
    adb exec-out screencap -p > "step-$i.png" || true
    focused >> focus.txt || true
    if [ $((i % 3)) -eq 0 ]; then
        adb shell input tap "$DOWNLOAD_TAP" || true
    fi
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
