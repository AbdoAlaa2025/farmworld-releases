#!/usr/bin/env bash
# The install proof, as one script: the emulator runner runs each line of an
# inline block in its own shell, so a variable set on one line is gone by the
# next and the loop never runs. Everything here is one process.
#
# Three things made a working update button look dead before this: Android's
# "Viewing full screen / Got it" card held the focus and ate the taps, the app
# needed longer than a fixed sleep to leave its own splash, and the taps were in
# the wrong coordinate space. The panel is 1080x2400 while the screen the app
# draws on came back as 1598x719, so a tap computed from the panel landed off the
# display. Every point here is a fraction of the screenshot, which is the space
# taps live in, and every tap prints its numbers and the window that has focus
# afterwards.
set -uo pipefail
PKG="${PKG:-com.aladdinadv.farmworld}"
# Fractions, measured on the captured frames:
#   menu «تحديث»                      0.500, 0.861
#   splash «نزل التحديث» / «تثبيت»     0.571, 0.554
#   menu «حدّث الآن» / «تثبيت»         0.600, 0.470
#   immersive card's «Got it»          0.644, 0.493
TAP_F="${TAP_F:-0.500,0.861}"
DOWNLOAD_F="${DOWNLOAD_F:-0.571,0.554}"
MENU_CARD_F="${MENU_CARD_F:-0.600,0.470}"
GOT_IT_F="${GOT_IT_F:-0.644,0.493}"

# The tap space is the display's *current* space, and the app changes it: the
# emulator reports 1080x2400 while the app is drawing on 1598x719. So the space is
# re-read from a screenshot every time, not once at the start when the device is
# still portrait and the app has not started.
refresh_space() {
    adb exec-out screencap -p > tap-space.png || true
    SIZE=$(python3 - tap-space.png <<'PYSIZE' 2>/dev/null || true
import struct, sys
d = open(sys.argv[1], "rb").read(33)
w, h = struct.unpack(">II", d[16:24])
print("%dx%d" % (w, h))
PYSIZE
)
    [[ "$SIZE" =~ ^[0-9]+x[0-9]+$ ]] || SIZE=1080x2400
    W=${SIZE%x*}
    H=${SIZE#*x}
}

refresh_space
echo "tap space now: $SIZE"
echo "wm size: $(adb shell wm size 2>/dev/null | tr -d '\r' | tr '\n' ' ')"
echo "wm density: $(adb shell wm density 2>/dev/null | tr -d '\r' | tr '\n' ' ')"
echo "display: $(adb shell dumpsys window displays 2>/dev/null | grep -m1 -o 'cur=[0-9]*x[0-9]*' || true)"

focused() {
    adb shell dumpsys window 2>/dev/null | grep -E "mCurrentFocus" | head -1
}

tapf() {
    # tapf FX,FY -> adb shell input tap X Y
    local fx fy x y
    fx=${1%%,*}
    fy=${1##*,}
    x=$(awk -v w="$W" -v f="$fx" 'BEGIN{printf "%d", w*f}')
    y=$(awk -v h="$H" -v f="$fy" 'BEGIN{printf "%d", h*f}')
    echo "tap $1 -> $x,$y (screen ${W}x${H})"
    adb shell input tap "$x" "$y" || true
    sleep 2
    echo "  focus after tap: $(focused)"
}

adb install -r old.apk 2>&1 | tee install-old.log || true
adb shell pm list packages 2>/dev/null | grep -F "$PKG" | tee installed.txt || true
adb shell settings put secure immersive_mode_confirmations confirmed || true
# The proof is about the app's own path, not about Android's "allow this source"
# screen: grant that permission up front so the installer dialog is what comes
# up. On a phone that screen is real and the app already handles it.
adb shell appops set "$PKG" REQUEST_INSTALL_PACKAGES allow || true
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
    tapf "$GOT_IT_F"
    sleep 3
fi
adb exec-out screencap -p > step-00-menu.png || true

# The app's own boot is slower than any fixed sleep: the splash spends its last
# step on the update check and only then shows the menu. So the loop taps every
# place the card can be, over and over, and lets the focused window decide when it
# worked. A tap that lands on the card's dim is swallowed, so a wasted tap costs
# nothing and no ordering has to be guessed.
sleep 15
refresh_space
echo "tap space with the app up: $SIZE"
: > focus.txt
i=1
while [ "$i" -le 24 ]; do
    adb exec-out screencap -p > "step-$i.png" || true
    focused >> focus.txt || true
    if focused | grep -qi "packageinstaller"; then
        adb exec-out screencap -p > installer.png || true
        break
    fi
    refresh_space
    tapf "$TAP_F"
    refresh_space
    tapf "$DOWNLOAD_F"
    refresh_space
    tapf "$MENU_CARD_F"
    sleep 8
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
