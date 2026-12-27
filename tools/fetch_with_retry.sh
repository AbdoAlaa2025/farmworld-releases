#!/usr/bin/env bash
# fetch_with_retry.sh <url> <out> [attempts]
#
# حارس التوقيع بيقرا سجل البصمات من raw.githubusercontent.com، والخدمة دي بترد
# 503 أحيانًا. مرة واحدة بس كفاية إن الإصدار يتنشر draft في صمت والفيد يفضل
# على لينك قديم. فبنجرب ٦ مرات بمهلة بينهم، ولو كلهم فشلوا بنفشل بصوت عالي
# (rc=1 + سطر ::error::) — مفيش تنزيل نصّه ولا عدّي صامت.
set -uo pipefail
URL="${1:?url}"; OUT="${2:?out}"; ATTEMPTS="${3:-6}"
for a in $(seq 1 "$ATTEMPTS"); do
  if curl -fsSL --max-time 20 --retry 0 "$URL" -o "$OUT" 2>/dev/null && [ -s "$OUT" ]; then
    exit 0
  fi
  echo "   محاولة $a من $ATTEMPTS فشلت: $URL" >&2
  [ "$a" = "$ATTEMPTS" ] || sleep $((a * 3))
done
echo "::error::مش قادر أجيب $URL بعد $ATTEMPTS محاولات — مفيش فحص توقيع من غيره" >&2
exit 1
