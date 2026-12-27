#!/usr/bin/env bash
# Proves the update card's own button reaches Android's installer, with no finger
# involved: the app is launched with a self-test flag that shows the card for a
# given APK and presses the same signal a finger would, and every step it takes is
# read back from the device log. PASS needs a log line, not a guess about pixels.
set -uo pipefail
PKG="${PKG:-com.aladdinadv.farmworld}"
URL="${URL:?need the apk url the card should try}"
SHA="${SHA:?need that apk's sha256}"
SIZE="${SIZE:?need that apk's size in bytes}"

adb install -r app.apk 2>&1 | tee install-app.log || true
adb shell settings put secure immersive_mode_confirmations confirmed || true
adb shell appops set "$PKG" REQUEST_INSTALL_PACKAGES allow || true
# The flag goes in as a file, not as an intent extra: measured on the emulator, a
# launch with --es reached the app with empty arguments. Two places are written,
# because the app looks in both: its own user folder (needs adb root) and its
# external files folder (needs no permission). The app is started once first so
# its folders exist, then stopped before the file goes in.
printf '%s\n%s\n%s\n' "$URL" "$SHA" "$SIZE" > selftest.txt
adb shell am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p "$PKG" >/dev/null 2>&1 || true
sleep 10
adb shell am force-stop "$PKG" || true
adb root >/dev/null 2>&1 || true
sleep 3
adb shell mkdir -p "/data/user/0/$PKG/files" 2>&1 | tee -a launch.log || true
adb push selftest.txt "/data/user/0/$PKG/files/farmworld-selftest.txt" 2>&1 | tee -a launch.log || true
adb shell chmod 644 "/data/user/0/$PKG/files/farmworld-selftest.txt" 2>&1 | tee -a launch.log || true
adb shell mkdir -p "/sdcard/Android/data/$PKG/files" 2>&1 | tee -a launch.log || true
adb push selftest.txt "/sdcard/Android/data/$PKG/files/farmworld-selftest.txt" 2>&1 | tee -a launch.log || true
adb shell ls -l "/data/user/0/$PKG/files/farmworld-selftest.txt" "/sdcard/Android/data/$PKG/files/farmworld-selftest.txt" 2>&1 | tee -a launch.log || true
adb logcat -c || true
adb shell am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p "$PKG" 2>&1 | tee -a launch.log || true

# Does the device itself reach the download host? A code bug and a dead link look
# the same from inside the app, so the device is asked directly first.
{
  echo "--- ping"; adb shell 'ping -c 2 -W 2 github.com' 2>&1 | tail -3
  adb shell 'ping -c 2 -W 2 objects.githubusercontent.com' 2>&1 | tail -3
  echo "--- tools"; adb shell 'command -v wget; command -v curl' 2>&1
  echo "--- fetch headers"; adb shell "wget -S -O /dev/null --timeout=25 '$URL' || curl -sSI --max-time 25 '$URL'" 2>&1 | head -25
} | tee network-check.txt

: > focus.txt
i=1
intent_seen=0
window_seen=0
intent_at=""
while [ "$i" -le 72 ]; do
    sleep 5
    adb logcat -d 2>/dev/null | grep -E "\[App\] (launch args|selftest|update:|install:)|SCRIPT ERROR|Invalid call|Invalid get index" > app-update.log || true
    adb shell dumpsys window 2>/dev/null | grep -E "mCurrentFocus|mFocusedApp" | head -2 >> focus.txt || true
    if grep -qi "packageinstaller" focus.txt; then
        window_seen=1
        adb exec-out screencap -p > installer.png || true
        break
    fi
    if grep -qiE "install: (VIEW intent handed to the system|UpdateInstaller opened=true)" app-update.log; then
        intent_seen=1
        # النية بتتسلّم قبل ما النافذة تظهر بثانية أو اتنين، فالخروج عند النية
        # كان بيخلّي التست يقول «النافذة مش باينة» وهو أصلاً ما استناهاش.
        if [ -z "$intent_at" ]; then
            intent_at=$i
            adb exec-out screencap -p > after-intent.png || true
        fi
        # بعد النية بنستنى ٣٠ ثانية (٦ لفّات × ٥ ثواني) للنافذة تبان.
        if [ $((i - intent_at)) -ge 6 ]; then
            break
        fi
    fi
    i=$((i + 1))
done
adb logcat -d 2>/dev/null | grep -E "\[App\] (launch args|selftest|update:|install:)|SCRIPT ERROR|Invalid call|Invalid get index" | tee -a app-update.log || true
# The app can die without writing a line of its own; the system log is the only
# place that says why, so it goes into the artifact whole.
adb logcat -d > logcat-full.txt 2>/dev/null || true
grep -E "FATAL EXCEPTION|lowmemorykiller|OutOfMemory|ANR in com.aladdinadv|Process com.aladdinadv.farmworld .*died" logcat-full.txt | tail -20 || true
# الحكم من اللوج واللقطة نفسهم، مش من متغيرات اللوب: اللوب ممكن يخرج من
# فرع النافذة قبل ما يقفل على النية، وكان بيعمل FAIL على إصدار سليم.
INTENT_LINE="$(grep -iE 'install: (VIEW intent handed to the system|UpdateInstaller opened=true)' app-update.log | tail -1 || true)"
WINDOW_LINE="$(grep -i 'packageinstaller' focus.txt | tail -1 || true)"
if [ -n "$INTENT_LINE" ]; then
    echo "RESULT: PASS the card's button reached the installer intent"
    if [ -n "$WINDOW_LINE" ]; then
        echo "RESULT: PASS android's installer took the foreground (window in installer.png)"
        exit 0
    fi
    # الشكوى الأصلية كانت «شاشة التثبيت تفتح» — فنية اتسلّمت ونافذة مش باينة
    # مش نجاح. بنفشل بصوت عالي ومعانا آخر حالة فوكس للتشخيص.
    echo "RESULT: FAIL the installer window never came to the foreground in the 30s after the intent"
    echo "--- last focus lines:"
    tail -6 focus.txt || true
    exit 1
fi
if grep -qi "install: " app-update.log; then
    echo "RESULT: FAIL the install path stopped: $(grep -i 'install: ' app-update.log | tail -1)"
    exit 1
fi
echo "RESULT: FAIL the card never reached the install path"
tail -20 app-update.log || true
exit 1
