#!/usr/bin/env bash
# Drives the installed game on the emulator and leaves screenshots behind.
# Runs as a file, not as a YAML block: the runner executes a YAML `script`
# line by line, so any multi-line if/for in it dies with "expecting fi".
set -x
PKG=com.aladdinadv.farmworld
TAPS="${TAPS:-}"
BURST="${BURST:-}"

adb shell settings put secure immersive_mode_confirmations confirmed || true
adb shell settings put global hide_error_dialogs 1 || true
adb shell wm size reset || true
adb shell wm density reset || true
adb install -r app.apk || exit 1
adb shell dumpsys package $PKG | grep -E "versionCode|versionName" | head -4 | tee version.txt
# Launch, and if the launcher keeps the screen, force-stop and try again: a
# stale intent or a home screen that will not yield costs the whole run.
: > focus-poll.txt
FOCUSED=0
for attempt in 1 2 3; do
  adb shell am force-stop $PKG || true
  sleep 2
  adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || true
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
    F=$(adb shell dumpsys window | grep mCurrentFocus | head -1)
    echo "$(date -u +%T) try$attempt $F" >> focus-poll.txt
    case "$F" in *farmworld*) FOCUSED=1; break;; esac
    sleep 3
  done
  [ "$FOCUSED" = "1" ] && break
  echo "$(date -u +%T) attempt $attempt did not get focus" >> focus-poll.txt
done
if [ "$FOCUSED" != "1" ]; then
  echo "$(date -u +%T) FOCUS LOST after 3 attempts" >> focus-poll.txt
fi
sleep 14
adb shell wm size | tee screen-size.txt
adb shell wm density | tee -a screen-size.txt
adb shell dumpsys input | head -30 > input-dump.txt || true
adb shell uiautomator dump /sdcard/ui0.xml >/dev/null 2>&1 || true
adb pull /sdcard/ui0.xml ui0.xml >/dev/null 2>&1 || true
adb exec-out screencap -p > s0.png
B0=$(sha256sum s0.png | cut -d' ' -f1)
# A diagnostic hold: the build stops for six seconds right after the props
# stage, so the one screenshot that can catch a stage name has a target. The
# app reads the property and does nothing when it is absent.
adb shell setprop debug.farmworld.stagehold 6000 >/dev/null 2>&1 || true

echo "base=$B0 $(date -u +%T)" | tee attempts.txt

if [ -n "$TAPS" ]; then
  # The menu is not laid out the moment the first frame appears; a tap that
  # lands during the fade is swallowed. Wait for the app's own ready line.
  for w in 1 2 3 4 5 6 7 8 9 10; do
    adb logcat -d | grep -q "menu rect" && break
    sleep 2
  done
  sleep 3
  i=0
  for tp in $(echo "$TAPS" | tr ';' ' '); do
    i=$((i+1))
    x=${tp%,*}; y=${tp#*,}
    # The log is cleared per tap: a stale `[App] world.` line from an earlier
    # launch matched instantly and the late capture fired before the build.
    adb logcat -c
    adb shell input swipe "$x" "$y" "$x" "$y" 80
    echo "$(date -u +%T) tap $i at $x,$y" >> attempts.txt
    # The frame right after the tap is the only one that can catch a screen that
    # lives for a couple of seconds, such as the loading card during the farm
    # build. The tap needs a moment to reach the app and the scene change needs
    # one more, so the capture waits before it fires: taken instantly it still
    # shows the screen the tap was aimed at.
    sleep 0.8
    adb exec-out screencap -p > "tap$i-soon.png"
    echo "$(date -u +%T) tap $i soon $(sha256sum "tap$i-soon.png" | cut -c1-12)" >> attempts.txt
    if [ -n "$BURST" ] && [ "$i" = "1" ]; then
      # A screen recording gives real one-per-second frames; screencap on this
      # emulator costs ~1.5 s a shot, so the still burst is the slower fallback.
      adb shell screenrecord --time-limit "$((BURST + 4))" --bit-rate 3000000 /sdcard/burst.mp4 >/dev/null 2>&1 &
      REC=$!
      b=0
      while [ "$b" -lt "$BURST" ]; do
        b=$((b+1))
        adb exec-out screencap -p > "burst$b.png"
        echo "$(date -u +%T) burst $b" >> attempts.txt
      done
      wait $REC || true
      adb pull /sdcard/burst.mp4 burst.mp4 >/dev/null 2>&1 || true
      if [ -s burst.mp4 ] && command -v ffmpeg >/dev/null 2>&1; then
        ffmpeg -loglevel error -y -i burst.mp4 -vf fps=1 -start_number 1 "vframe-%02d.png" || true
        echo "$(date -u +%T) vframes $(ls vframe-*.png 2>/dev/null | wc -l)" >> attempts.txt
      fi
    fi
    if [ "$i" = "1" ]; then
      # The build stage name lives under a second and a half: watch the log for
      # the first world stage line and shoot the moment it lands.
      for w in $(seq 1 40); do
        adb logcat -d | grep -q "\[App\] world\." && break
        sleep 0.2
      done
      # The stage name is set by the signal that follows the log line, and a
      # frame has to be drawn before it shows: shoot after that frame, not on it.
      # The capture runs on the device and is pulled afterwards: `exec-out
      # screencap` costs two seconds, which is longer than the screen being
      # captured, so every earlier attempt photographed the farm instead.
      sleep 0.30
      # Neither command may take the whole run down: a failed capture is a
      # missing picture, not a failed test.
      adb shell screencap -p /sdcard/late.png || true
      adb pull /sdcard/late.png "tap$i-late.png" > /dev/null 2>&1 || true
      echo "$(date -u +%T) tap $i late $(sha256sum "tap$i-late.png" | cut -c1-12)" >> attempts.txt
    fi
    sleep 12
    adb shell uiautomator dump "/sdcard/ui$i.xml" >/dev/null 2>&1 || true
    adb pull "/sdcard/ui$i.xml" "ui$i.xml" >/dev/null 2>&1 || true
    adb exec-out screencap -p > "tap$i.png"
    H=$(sha256sum "tap$i.png" | cut -d' ' -f1)
    if [ "$H" = "$B0" ]; then
      echo "$(date -u +%T) tap $i changed nothing" >> attempts.txt
    else
      echo "$(date -u +%T) tap $i changed the screen ($(echo "$H" | cut -c1-12))" >> attempts.txt
    fi
    adb shell dumpsys window | grep -E 'mCurrentFocus' | head -1 >> attempts.txt
  done
fi

for t in 1 2 3 4 5 6; do
  sleep 8
  adb exec-out screencap -p > "s5-later-$t.png"
  echo "$(date -u +%T) shot s5-later-$t $(sha256sum s5-later-$t.png | cut -c1-12)" >> attempts.txt
done
adb shell pidof $PKG | tee pid-final.txt || echo "process gone" | tee pid-final.txt
adb shell dumpsys window | grep -E 'mCurrentFocus|mFocusedApp' | head -2 | tee focus-final.txt
adb logcat -d > logcat-full.txt || true
adb logcat -d | grep -E "\[App\]|STUCK|STAGED FALLBACK|FATAL|AndroidRuntime" | tail -300 > app-log.txt || true
cat attempts.txt

# A run only counts if the game actually reached the farm. The log is the app's
# own evidence, so a screenshot that missed the button cannot pass as a success.
# No tee on this check: the exit code is the verdict.
if [ -n "$TAPS" ]; then
  if grep -q "farm_shell._ready done" app-log.txt; then
    echo "GATE: farm reached ($(grep -c 'farm_shell._ready done' app-log.txt) ready line(s))"
  else
    echo "GATE FAIL: the tap list ran but the farm never loaded" >&2
    exit 1
  fi
fi
