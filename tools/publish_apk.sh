#!/usr/bin/env bash
# publish_apk.sh — مسار النشر الوحيد المسموح.
#
#   LOG_URL=https://... TESTS_CMD="./gradlew :app:testReleaseUnitTest -PnoMinify" \
#   BUILD_CMD="./gradlew :app:assembleRelease -PnoMinify" \
#   tools/publish_apk.sh <ملف.apk> <tag> [owner/repo]
#
# proof_mode: local — البناء محلي، ومفيش أي طلب لـGitHub للتحقق.
# الدليل هو اللوج المنشور على لينك عام: الحارس بينزّله ويقراه بنفسه،
# وياخد منه عدد التستات و rc=0 وعلامات الفشل.
# وبعد الرفع: الإصدار لازم يبقى منشور مش draft، والملف لازم ينزل فعلًا.
set -euo pipefail

APK="${1:?استخدام: LOG_URL=... TESTS_CMD=... BUILD_CMD=... tools/publish_apk.sh <apk> <tag> [owner/repo]}"
TAG="${2:?tag مطلوب}"
REPO="${3:-${GITHUB_REPOSITORY:-}}"
REGISTRY_URL="${REGISTRY_URL:-https://raw.githubusercontent.com/AbdoAlaa2025/release-registry/main/signing-fingerprints.json}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${GH_TOKEN:=${GITHUB_TOKEN:-}}"
export GH_TOKEN GITHUB_TOKEN

[ -f "$APK" ] || { echo "مفيش ملف: $APK" >&2; exit 2; }
[ -n "$REPO" ] || { echo "حدد الريبو: owner/repo" >&2; exit 2; }
command -v gh >/dev/null || { echo "gh مش موجود — محتاجه للرفع" >&2; exit 2; }

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

echo "— بوابة المحاكي (إثبات emu-smoke على نفس الـAPK)"
# البوابة لازم تتنفذ هنا، في مسار النشر نفسه — مش في سكربت تاني حد بيشغّله لو افتكر.
# بوابة موجودة ومش بتتنفذ أسوأ من مفيش بوابة: بتدّي طمأنينة كدّابة.
EMU_GATE="${EMU_GATE:-${FARMWORLD_DIR:-/workspace/farmworld}/tools/emu_gate.sh}"
[ -f "$EMU_GATE" ] || { echo "::error::بوابة المحاكي مش موجودة: $EMU_GATE" >&2; exit 1; }
EMU_PROOF="${EMU_PROOF:-${FARMWORLD_DIR:-/workspace/farmworld}/site/emu-proof.json}"
export EMU_PROOF
VER_ONLY="${TAG#v}"; VER_ONLY="${VER_ONLY%-vc*}"
VC_ONLY="${TAG##*-vc}"

# ١) البوابة بتتنفذ فعلًا وبتعرف ترفض: إثبات مزيّف بحالة FAIL لازم يتمسك.
emu_selftest() {
  local t; t="$(mktemp -d)"
  printf '{"status":"FAIL","apk_sha256":"%s","version":"9.9.9","versionCode":"1","verified_at":"%s"}' \
    "$(sha256sum "$APK" | cut -d' ' -f1)" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$t/bad.json"
  if EMU_PROOF="$t/bad.json" bash "$EMU_GATE" "$APK" "9.9.9" "1" >/dev/null 2>&1; then
    echo "::error::البوابة مرّرت إثبات مزيّف بحالة FAIL — البوابة مش شغالة" >&2
    rm -rf "$t"; return 1
  fi
  printf '{"status":"PASS","apk_sha256":"%s","version":"9.9.9","versionCode":"1","verified_at":"%s","package":"com.aladdinadv.farmworld","colors":70,"texts":5,"foreground":true}' \
    "$(sha256sum "$APK" | cut -d' ' -f1)" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$t/good.json"
  if ! EMU_PROOF="$t/good.json" bash "$EMU_GATE" "$APK" "9.9.9" "1" >/dev/null 2>&1; then
    echo "::error::البوابة رفضت إثبات سليم — البوابة مكسورة" >&2
    rm -rf "$t"; return 1
  fi
  rm -rf "$t"; return 0
}
emu_selftest || { echo "::error::بوابة المحاكي مش شغالة — وقفت قبل أي رفع" >&2; exit 1; }
echo "   اختبار البوابة: بترفض FAIL وبتمرّر PASS"

# ٢) البوابة على الـAPK الحقيقي — مفيش رفع من غيرها.
if ! bash "$EMU_GATE" "$APK" "$VER_ONLY" "$VC_ONLY"; then
  echo "EMU-GATE: REFUSED $TAG"
  echo "::error::بوابة المحاكي رفضت $TAG — مفيش إثبات emu-smoke صالح لنفس الـAPK. مفيش رفع." >&2
  exit 1
fi
echo "EMU-GATE: PASS $TAG · sha256=$(sha256sum "$APK" | cut -d' ' -f1)"

echo "— بوابة وصف الإصدار"
# شاشة «الجديد في النسخة» بتقرا الوصف. إصدار من غير سطر تغيير = شاشة فاضية عند
# اللاعب، وده حصل 57 مرة في يوم واحد. البوابة بتقف هنا قبل أي رفع، زي بوابة
# التستات، وبتتأكد الأول إنها بترفض الحالة الغلط.
NOTES_FILE="${NOTES_FILE:-docs/CHANGELOG_PENDING_AR.md}"
python3 "$HERE/notes_gate.py" --self-test || { echo "مرفوض: بوابة الوصف مش شغالة" >&2; exit 1; }
python3 "$HERE/notes_gate.py" --file "$NOTES_FILE" --tag "$TAG" || {
  echo "::error::مفيش وصف تغيير للإصدار $TAG — اكتب سطر عربي في $NOTES_FILE الأول (إيه اللي اتغير من وجهة نظر اللاعب)." >&2
  exit 1
}

echo "— فحص سكربتات البناء (تستات بتطبع rc وتكمّل)"
python3 "$HERE/test_rc_scan.py" --root . || { echo "مرفوض: في سكربت بيكمّل بعد فشل تستات" >&2; exit 1; }

echo "— السجل المركزي"
# الخدمة بترد 503 أحيانًا. محاولة واحدة = إصدار draft في صمت، فبنجرب ٦ مرات
# وبعدها بنفشل بصوت عالي قبل أي رفع.
bash "$HERE/fetch_with_retry.sh" "$REGISTRY_URL" "$tmp/fp.json" || {
  echo "::error::سجل البصمات مش متاح ($REGISTRY_URL) بعد ٦ محاولات — مش هنشر من غير فحص التوقيع." >&2; exit 1; }
python3 -c 'import json,sys;json.load(open(sys.argv[1]))' "$tmp/fp.json" || {
  echo "::error::سجل البصمات اللي نزل مش JSON صالح — مش هنشر من غير فحص التوقيع." >&2; exit 1; }

echo "— فحص التوقيع والحزمة"
PKG="$(python3 "$HERE/signing_guard.py" --apk "$APK" --registry "$tmp/fp.json" --check-only \
      | python3 -c 'import sys,json;print(json.load(sys.stdin)["package"] or "")')"
HAS_TESTS="$(python3 -c 'import json,sys;r=json.load(open(sys.argv[1]));print(str(r["apps"].get(sys.argv[2],{}).get("has_tests")).lower())' "$tmp/fp.json" "$PKG")"
echo "   الحزمة: $PKG · has_tests=$HAS_TESTS"

echo "— الحارس اللي هيشتغل على الإصدار"
# إصدارات release بتشتغل بالـworkflow اللي في كوميت التاج، مش من main.
# تاج على كوميت قديم = حارس قديم = الإصدار يرجع draft في صمت.
if [ -n "$REPO" ]; then
  TARGET_SHA="$(git rev-parse HEAD 2>/dev/null || true)"
  if [ -n "$TARGET_SHA" ]; then
    WF_A="$(gh api "repos/$REPO/contents/.github/workflows/signing-guard.yml?ref=$TARGET_SHA" --jq .sha 2>/dev/null || true)"
    WF_M="$(gh api "repos/$REPO/contents/.github/workflows/signing-guard.yml?ref=main" --jq .sha 2>/dev/null || true)"
    if [ -n "$WF_A" ] && [ -n "$WF_M" ] && [ "$WF_A" != "$WF_M" ]; then
      echo "::error::كوميت الإصدار فيه نسخة قديمة من الحارس (${WF_A:0:8}) مش نسخة main (${WF_M:0:8}) — الإصدار هيترجع draft. اعمل الإصدار من كوميت على main فيه الحارس الحالي." >&2
      exit 1
    fi
    if [ -n "$WF_A" ]; then echo "   الحارس في كوميت الإصدار مطابق لـmain (${WF_A:0:8})"; fi
  fi
fi

echo "— فحص التتابع الفعلي (الـAPK المنشور اللي قبله)"
# السجل بيقول الختم الصح للتطبيق. الفحص ده بيقول حاجة تانية: هل الجهاز اللي عليه
# النسخة المنشورة هيقبل التحديث ده؟ (applicationId · الشهادة · versionCode · سلسلة التدوير)
CONT_TOKEN="${GITHUB_TOKEN:-$(gh auth token 2>/dev/null || true)}"
if ! python3 "$HERE/check_continuity.py" --apk "$APK" --repo "$REPO" --tag "$TAG" \
        --registry "$REGISTRY_URL" --token "$CONT_TOKEN" --allow-first-release; then
  echo "::error::التتابع مرفوض — التحديث ده مش هيركب على الأجهزة اللي عليها النسخة المنشورة" >&2
  exit 1
fi

: "${LOG_URL:?لازم LOG_URL — لينك عام للوج البناء (الحارس بينزّله ويقراه)}"
: "${BUILD_CMD:?لازم BUILD_CMD — أمر البناء اللي انتج الـAPK}"
if [ "$HAS_TESTS" != "false" ]; then : "${TESTS_CMD:?لازم TESTS_CMD — أمر التستات اللي اتشغّل}"; fi
TESTS_CMD="${TESTS_CMD:-}"

echo "— حالة الشجرة"
DIRTY="$(git status --porcelain --untracked-files=no 2>/dev/null | awk '{print $2}' | paste -sd, - || true)"
if [ -n "$DIRTY" ]; then
  echo "::error::في ملفات متعدّلة ومش متكومتة: $DIRTY — الإثبات لازم يبقى على شجرة نضيفة" >&2
  exit 1
fi
DIRTY_JSON="[]"

echo "— عدد التستات من اللوج المنشور"
TESTS_COUNT="$(python3 "$HERE/signing_guard.py" --apk "$APK" --registry "$tmp/fp.json" \
               --log-url "$LOG_URL" --print-tests-count 2>/dev/null | head -1 || true)"
case "$TESTS_COUNT" in ''|*[!0-9]*) TESTS_COUNT=0;; esac
echo "   عدد التستات: $TESTS_COUNT"

APK_SHA256="$(sha256sum "$APK" | cut -d' ' -f1)"
python3 - "$tmp/test-proof.json" "$REPO" "$HAS_TESTS" "$TESTS_COUNT" "$TESTS_CMD" "$BUILD_CMD" "$LOG_URL" "$APK_SHA256" "$DIRTY_JSON" <<'PY'
import json,sys,datetime
out,repo,has,count,tcmd,bcmd,url,sha,dirty=sys.argv[1:10]
json.dump({"mode":"local","proof_mode":"local",
           "local_build":True,"local_build_reason":"no CI minutes / builds run locally",
           "repo":repo,"has_tests":has=="true","tests_count":int(count),
           "tests_cmd":tcmd,"build_cmd":bcmd,"log_url":url,
           "dirty_files":json.loads(dirty),"apk_sha256":sha,
           "ran_at":datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")},
          open(out,"w"),ensure_ascii=False,indent=1)
PY
cat "$tmp/test-proof.json"

echo "— الحارس بيتأكد من اللوج ومن الإثبات"
python3 "$HERE/signing_guard.py" --apk "$APK" --registry "$tmp/fp.json" \
        --proof "$tmp/test-proof.json" --repo "$REPO" --require-proof \
        --tag "$TAG" --notes-file "$NOTES_FILE" || { echo "::error::الحارس رفض الإصدار $TAG — شوف الرسالة فوق" >&2; exit 1; }

echo "— الرفع"
if ! gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  gh release create "$TAG" --repo "$REPO" --title "$TAG" --notes-file "$NOTES_FILE"
else
  # الإصدار الموجود بيتكتب له الوصف كمان، فإعادة النشر بتصلّح وصف فاضي مش بتسيبه.
  gh release edit "$TAG" --repo "$REPO" --notes-file "$NOTES_FILE" >/dev/null
fi
gh release upload "$TAG" "$APK" "$tmp/test-proof.json" --repo "$REPO" --clobber

echo "— التأكد إن الإصدار منشور مش draft"
public=0
for i in 1 2 3 4 5 6; do
  d="$(gh release view "$TAG" --repo "$REPO" --json isDraft -q .isDraft 2>/dev/null || echo unknown)"
  if [ "$d" = "false" ]; then public=1; break; fi
  echo "   المحاولة $i: isDraft=$d — بفتحه"
  gh release edit "$TAG" --repo "$REPO" --draft=false >/dev/null 2>&1 || true
  sleep 5
done
if [ "$public" != "1" ]; then
  echo "::error::الإصدار $TAG لسه draft بعد الرفع — التحديث مش هيوصل للمستخدم." >&2
  exit 1
fi

echo "— التأكد إن الـAPK قابل للتحميل"
ASSET_JSON="$(gh release view "$TAG" --repo "$REPO" --json assets -q '.assets[] | select(.name=="'"$(basename "$APK")"'") | "\(.id) \(.size) \(.url)"')"
[ -n "$ASSET_JSON" ] || { echo "::error::الـAPK مش موجود في أصول الإصدار" >&2; exit 1; }
API_SIZE="$(echo "$ASSET_JSON" | awk '{print $2}')"
URL="$(echo "$ASSET_JSON" | awk '{print $3}')"
LOCAL_SIZE="$(stat -c%s "$APK" 2>/dev/null || stat -f%z "$APK")"
[ "$API_SIZE" = "$LOCAL_SIZE" ] || { echo "::error::حجم الأصل $API_SIZE مش حجم الملف $LOCAL_SIZE" >&2; exit 1; }
# HEAD مع التوكن بيرجّع content-length = 0 على GitHub؛ بنجرّب Range 0-0 ونقرا Content-Range،
# ولو لسه مش معروف بننزّل الملف ونقيسه. الفشل بس لو الحجم معروف ومش مطابق.
CL="$(curl -sS -L -I -H "Authorization: token ${GH_TOKEN}" -H "Accept: application/octet-stream" "$URL" 2>/dev/null | tr -d '\r' | awk 'tolower($1)=="content-length:"{v=$2} END{print v}')"
if [ -z "$CL" ] || [ "$CL" = "0" ]; then
  CL="$(curl -sS -L -r 0-0 -D - -o /dev/null -H "Authorization: token ${GH_TOKEN}" -H "Accept: application/octet-stream" "$URL" 2>/dev/null | tr -d '\r' | awk 'tolower($1)=="content-range:"{split($2,a,"/"); v=a[2]} END{print v}')"
fi
if [ -z "$CL" ] || [ "$CL" = "0" ]; then
  curl -sS -L -H "Authorization: token ${GH_TOKEN}" -H "Accept: application/octet-stream" "$URL" -o "$tmp/dl.apk" 2>/dev/null || true
  if [ -s "$tmp/dl.apk" ]; then CL="$(stat -c%s "$tmp/dl.apk" 2>/dev/null || stat -f%z "$tmp/dl.apk")"; fi
fi
if [ -n "$CL" ] && [ "$CL" != "0" ] && [ "$CL" != "$LOCAL_SIZE" ]; then
  echo "::error::حجم لينك التحميل ($CL) مش حجم الملف ($LOCAL_SIZE)" >&2; exit 1
fi
echo "   التحميل شغال: $API_SIZE بايت (content-length=${CL:-غير معروف — الحجم من API مطابق})"

# اللي المستخدم بيعمله: يفتح لينك التحميل من غير أي توكن. لو ده مش شغال،
# التحديث «موجود» بس مش بيتنزّل — نفس الحادثة اللي في التطبيق التاني.
echo "— تحقق مجهول: اللينك بينزّل من غير توكن وبنفس البصمة"
LOCAL_SHA="$(sha256sum "$APK" | cut -d' ' -f1)"
ANON_OK=0
for a in 1 2 3 4 5 6; do
  CODE="$(curl -sS -L --max-time 60 -o "$tmp/anon.apk" -w '%{http_code}' "$URL" 2>/dev/null || true)"
  if [ "$CODE" = "200" ] && [ -s "$tmp/anon.apk" ] \
     && [ "$(sha256sum "$tmp/anon.apk" | cut -d' ' -f1)" = "$LOCAL_SHA" ]; then
    ANON_OK=1; break
  fi
  echo "   محاولة $a من ٦: التحميل المجهول رجّع ${CODE:-مفيش رد} — هستنى وأجرب تاني" >&2
  [ "$a" = 6 ] || sleep $((a * 3))
done
[ "$ANON_OK" = 1 ] || {
  echo "::error::التحميل المجهول للينك $URL مش شغال أو البصمة مش مطابقة — الإصدار مش جاهز للمستخدم." >&2; exit 1; }
echo "   مجهول: 200 والبصمة $LOCAL_SHA مطابقة"

# الفيد مش بيتحرك من هنا (قرار المستخدم: يفضل على النسخة المتثبتة عنده لحد ما
# يثبّتها). بنطبع بس على أي نسخة هو شايف، عشان الفرق يبان في اللوج.
FEED_URL="${FEED_URL:-https://farmworld-updates.pages.dev/update.json}"
if FEED_JSON="$(curl -fsSL --max-time 20 "$FEED_URL" 2>/dev/null)"; then
  echo "   الفيد ($FEED_URL): $(echo "$FEED_JSON" | python3 -c 'import json,sys;d=json.load(sys.stdin);print("versionCode="+str(d.get("versionCode") or d.get("version_code") or "?"))' 2>/dev/null || echo "مش قروء") — مش بيتحرك من هنا"
else
  echo "   الفيد ($FEED_URL) مش متاح دلوقتي — ملاحظة، مش فشل رفع" >&2
fi

echo "— تشغيل البوابة من main على الإصدار (مش من كوميت التاج)"
gh workflow run signing-guard.yml --repo "$REPO" --ref main -f tag="$TAG"
GATE=""
for i in 1 2 3 4 5 6 7 8; do
  sleep 5
  GATE="$(gh run list --repo "$REPO" --workflow signing-guard.yml --limit 10 \
          --json databaseId,event,createdAt --jq '[.[] | select(.event=="workflow_dispatch")][0].databaseId' 2>/dev/null || true)"
  [ -n "$GATE" ] && [ "$GATE" != "null" ] && break
done
if [ -z "$GATE" ] || [ "$GATE" = "null" ]; then
  echo "::warning::مقدرتش ألاقي run البوابة — اتأكد يدوي: gh run list --repo $REPO --workflow signing-guard.yml"
else
  echo "   بوابة: https://github.com/$REPO/actions/runs/$GATE"
  if ! gh run watch "$GATE" --repo "$REPO" --exit-status --interval 5 >/dev/null 2>&1; then
    echo "::error::البوابة رفضت الإصدار $TAG — https://github.com/$REPO/actions/runs/$GATE" >&2
    exit 1
  fi
  echo "   البوابة عدّت"
fi

# An extra file on a published release can push it back to draft, and the feed
# then advertises a version whose APK answers 404. The release is allowed to hold
# exactly two assets: the APK and its test proof.
echo "— التأكد إن مفيش ملفات زيادة على الإصدار"
ASSETS_JSON="$(gh release view "$TAG" --repo "$REPO" --json isDraft,assets)"
printf '%s' "$ASSETS_JSON" | python3 -c '
import json, sys
want = {sys.argv[1], "test-proof.json"}
data = json.load(sys.stdin)
names = [a["name"] for a in data.get("assets", [])]
extra = [n for n in names if n not in want]
missing = [n for n in want if n not in names]
if data.get("isDraft"):
    print("::error::الإصدار رجع draft بعد الرفع"); sys.exit(1)
if extra:
    print("::error::أصول زيادة على الإصدار: " + ", ".join(extra)); sys.exit(1)
if missing:
    print("::error::أصول ناقصة: " + ", ".join(missing)); sys.exit(1)
print("   أصول الإصدار: " + ", ".join(sorted(names)))
' "$(basename "$APK")" || exit 1
gh release view "$TAG" --repo "$REPO" --json isDraft,assets --jq '"isDraft=\(.isDraft)", (.assets[] | "  \(.name)  \(.size) bytes")'
echo "تم الرفع والنشر: $TAG"
