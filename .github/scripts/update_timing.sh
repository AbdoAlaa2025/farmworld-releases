#!/usr/bin/env bash
# Proves an update installs over the build players already have, without wiping
# their data, and then times cold starts of the new build inside this one
# session. Two builds timed in two different sessions are not comparable, so the
# number this prints is only ever the p50 of the runs below.
set -u

PKG="${PKG:-com.aladdinadv.farmworld}"
RUNS="${RUNS:-5}"
TAPS="${TAPS:-1202,270}"
REPORT=update-report.txt
TIMING=timing.txt
: > "$REPORT"
: > "$TIMING"

field() {
	adb shell dumpsys package "$PKG" | grep -E "^\s+$1=" | head -1 | sed 's/^ *//' | tr -d '\r'
}

echo "== old build ==" | tee -a "$REPORT"
if ! adb install -r old.apk > install-old.log 2>&1; then
	echo "RESULT: FAIL the old build would not install" | tee -a "$REPORT"
	tail -20 install-old.log >> "$REPORT"
	exit 1
fi
OLD_VERSION=$(field versionName)
OLD_FIRST=$(field firstInstallTime)
echo "old versionName: $OLD_VERSION" | tee -a "$REPORT"
echo "old firstInstallTime: $OLD_FIRST" | tee -a "$REPORT"

echo "== update ==" | tee -a "$REPORT"
if ! adb install -r new.apk > install-new.log 2>&1; then
	echo "RESULT: FAIL the new build did not install over the old one" | tee -a "$REPORT"
	tail -20 install-new.log >> "$REPORT"
	exit 1
fi
NEW_VERSION=$(field versionName)
NEW_FIRST=$(field firstInstallTime)
NEW_CODE=$(field versionCode)
echo "new versionName: $NEW_VERSION" | tee -a "$REPORT"
echo "new versionCode: $NEW_CODE" | tee -a "$REPORT"
echo "new firstInstallTime: $NEW_FIRST" | tee -a "$REPORT"

if [ "$OLD_FIRST" != "$NEW_FIRST" ] || [ -z "$NEW_FIRST" ]; then
	echo "RESULT: FAIL firstInstallTime changed: the update wiped the app data" | tee -a "$REPORT"
	exit 1
fi
if [ "$OLD_VERSION" = "$NEW_VERSION" ] || [ -z "$NEW_VERSION" ]; then
	echo "RESULT: FAIL versionName did not change" | tee -a "$REPORT"
	exit 1
fi
echo "RESULT: PASS update installed over the old build, data kept" | tee -a "$REPORT"

echo "== cold starts ==" | tee -a "$REPORT"
i=1
while [ "$i" -le "$RUNS" ]; do
	adb shell am force-stop "$PKG"
	adb logcat -c
	adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1
	sleep 9
	for tp in $(echo "$TAPS" | tr ';' ' '); do
		adb shell input tap "${tp%,*}" "${tp#*,}"
		sleep 3
	done
	line=""
	for w in $(seq 1 20); do
		line=$(adb logcat -d | grep -a "farm_shell._ready done" | tail -1)
		[ -n "$line" ] && break
		sleep 1
	done
	ready=$(echo "$line" | sed -E 's/.*done ([0-9]+) ms.*/\1/')
	props=$(adb logcat -d | grep -a "world.props" | tail -1 | sed -E 's/.*props ([0-9]+) ms.*/\1/')
	build=$(adb logcat -d | grep -a "farm_shell world build" | tail -1 | sed -E 's/.*build ([0-9]+) ms.*/\1/')
	echo "run $i ready=${ready:-none} build=${build:-none} props=${props:-none}" | tee -a "$TIMING"
	if [ "$i" = "1" ]; then
		adb exec-out screencap -p > "farm-$i.png"
	fi
	i=$((i + 1))
	sleep 2
done

nums=$(grep -oE "ready=[0-9]+" "$TIMING" | cut -d= -f2 | sort -n)
count=$(echo "$nums" | wc -l | tr -d ' ')
if [ "$count" -gt 0 ]; then
	p50=$(echo "$nums" | awk -v n="$count" '{a[NR]=$1} END { if (n % 2 == 1) print a[(n+1)/2]; else print int((a[n/2] + a[n/2+1]) / 2) }')
	pmin=$(echo "$nums" | head -1)
	pmax=$(echo "$nums" | tail -1)
	echo "ready p50=${p50} min=${pmin} max=${pmax} over ${count} cold starts" | tee -a "$REPORT"
fi
echo "RESULT: DONE" | tee -a "$REPORT"
