#!/usr/bin/env python3
"""حارس وصف التغيير — أي إصدار منشور لازم يكون معاه سطر يقول غيّر إيه.

السبب (2026-12-22): إصدارات بتتنشر ووصفها «release vX-vcN» أو فاضي، فشاشة
«الجديد في النسخة» بتطلع فاضية عند المستخدم. المستخدم طلب إن كل تحديث يقول غيّر إيه.

الاستخدام كسكربت (في أي workflow):
    python3 tools/changelog_guard.py --body-file /tmp/release-body.txt
    python3 tools/changelog_guard.py --body "نسخة 1.2.3: ..."
    gh release view "$TAG" --json body -q .body | python3 tools/changelog_guard.py --stdin

الاستخدام كمكتبة (من signing_guard.py أو غيره):
    from changelog_guard import error_for
    err = error_for(release_body, tag)      # None = تمام · نص = سبب الرفض

بيخرج بـ1 ويطبع رسالة الرفض لو الوصف مش مقبول.
"""
import argparse
import re
import sys

BOIL = re.compile(r"^release v[\d.]+(-vc\d+)?$", re.I)
BAD_WORDS = ("debug build", "debug apk", "للتصوير", "screenshot build", "proof build")

MSG = ("ارفض: مفيش وصف تغيير — اكتب سطر واحد بالمصري يقول المستخدم غيّر إيه في النسخة دي "
       "(مثال: «البحث في الألبومات بقى زي الأغاني وأسرع») بدل «release v1.2.3» أو وصف فاضي.")


def error_for(body, tag=""):
    """None لو الوصف مقبول، وإلا نص الرفض."""
    b = str(body or "").strip()
    if not b:
        return MSG
    if BOIL.match(b):
        return MSG
    low = b.lower()
    if any(w in low for w in BAD_WORDS) or "shoot" in str(tag or "").lower() or "proof" in str(tag or "").lower():
        return "ارفض: الإصدار ده بناء تصوير/debug — الإصدارات اللي بتوصل للمستخدم لازم تكون نسخة حقيقية معاها وصف تغيير."
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--body")
    ap.add_argument("--body-file")
    ap.add_argument("--stdin", action="store_true")
    ap.add_argument("--tag", default="")
    a = ap.parse_args()
    if a.body_file:
        body = open(a.body_file, encoding="utf-8").read()
    elif a.stdin:
        body = sys.stdin.read()
    else:
        body = a.body or ""
    err = error_for(body, a.tag)
    if err:
        print(err)
        return 1
    print("changelog: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
