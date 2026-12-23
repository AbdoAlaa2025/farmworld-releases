#!/usr/bin/env python3
"""بوابة وصف الإصدار: إصدار من غير سطر تغيير حقيقي مينفعش ينشر.

شاشة «الجديد في النسخة» جوه اللعبة بتقرا الوصف. 57 إصدار في يوم من غير وصف
معناه إن الشاشة فاضية عند اللاعب، مهما كان اللي اتصلح في الكود. البوابة دي
بتقف قبل الرفع، زي بوابة التستات بالظبط، وبتشتغل على نفسها الأول عشان تتأكد
إنها بترفض الحالة الغلط.

    python3 tools/notes_gate.py --self-test
    python3 tools/notes_gate.py --file docs/CHANGELOG_PENDING_AR.md --tag v0.10.60-vc118
"""
import argparse
import os
import re
import sys

ARABIC = re.compile(r"[\u0600-\u06FF]")
PLACEHOLDERS = ("مفيش حاجة معلّقة", "مفيش حاجة معلقة", "no notes", "tbd", "todo", "اكتب هنا", "اكتب اللي اتغيّر")


def problem(text, tag=""):
    """السبب اللي الوصف بسببه مش صالح، أو نص فاضي لو صالح."""
    body = (text or "").strip()
    if not body:
        return "الوصف فاضي"
    low = body.lower()
    for bad in PLACEHOLDERS:
        if bad in body:
            return "الوصف لسه placeholder: %s" % bad
    if tag and body.strip().lower() in ("release " + tag.lower(), tag.lower()):
        return "الوصف هو اسم التاج بس"
    bad_ver = stale_version(body, tag)
    if bad_ver:
        return bad_ver
    bullets = [line for line in body.splitlines() if line.strip().startswith("-")]
    letters = len(ARABIC.findall(body))
    if letters < 40:
        return "الوصف فيه %d حرف عربي بس — محتاج سطر تغيير حقيقي" % letters
    if not bullets and len(body.splitlines()) > 3:
        return "مفيش ولا سطر تغيير (سطر بيبدأ بشرطة)"
    return ""



# الأرقام العربية-الهندية والفاصلة العشرية العربية «٫» تتحول لشكل لاتيني عشان نقدر نقرا النسخة
AR_DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩٫", "0123456789.")
VER_RE = re.compile(r"(?<![\d.])(\d+)\.(\d+)\.(\d+)(?![\d])")


def versions_in(text):
    """كل أرقام النسخ اللي في النص، بعد تحويل الأرقام العربية-الهندية."""
    return set(VER_RE.findall((text or "").translate(AR_DIGITS)))


def tag_version(tag):
    """v0.4.102-vc135 → ('0','4','102')."""
    m = re.search(r"(\d+)\.(\d+)\.(\d+)", (tag or "").translate(AR_DIGITS))
    return m.groups() if m else None


def stale_version(text, tag):
    """لو الوصف بيذكر نسخة غير نسخة الإصدار، أو أول سطر بيذكر نسخة غلط."""
    want = tag_version(tag)
    if not want:
        return ""
    first = next((l for l in (text or "").splitlines() if l.strip()), "")
    found = versions_in(text)
    if not found:
        # الوصف لازم يقول هو عن أنهي نسخة. من غير الرقم، وصف قديم بيعدّي على إصدار جديد.
        return "الوصف مش بيذكر رقم النسخة (%s) — اكتبه في أول سطر" % ".".join(want)
    if want not in versions_in(first):
        return "أول سطر في الوصف مش بيذكر نسخة الإصدار %s" % ".".join(want)
    if want not in found:
        shown = ".".join(sorted(".".join(v) for v in found)[:2])
        return "الوصف بيذكر نسخة تانية (%s) والإصدار هو %s" % (shown, ".".join(want))
    return ""


BAD = {
    "empty": "",
    "placeholder": "# سجل تحديثات لسه ما اتنشرتش\n\nمفيش حاجة معلّقة دلوقتي.\n",
    "tag_only": "release v0.10.60-vc118",
    "latin": "fix the download\nfix the install\n",
}


def self_test():
    ok = True
    for name, text in BAD.items():
        if not problem(text, "v0.10.60-vc118"):
            print("SELF-TEST FAIL: قبل الوصف الغلط: %s" % name)
            ok = False
    good = ("## الجديد في النسخة 0.10.60\n\n"
            "- زرار «ثبّت» بقى بيتنفّذ بدل ما الكارت يستنى للأبد، والتحديث بيكمل لوحده.\n")
    template = ("## الجديد في النسخة 0.10.60\n\n- اكتب هنا اللي اتغيّر في النسخة دي، سطر لكل تغيير.\n")
    if not problem(template, "v0.10.60-vc118"):
        print("SELF-TEST FAIL: قبل قالب فاضي")
        ok = False
    stale = ("- ٠٫٤٫١٠١: استيراد مخزون من متجري بقى بيعرض معاينة قبل أي تغيير في المخزون.\n")
    if not problem("- استيراد مخزون من متجري بقى بيعرض معاينة قبل أي تغيير في المخزون.", "v0.4.102"):
        print("SELF-TEST FAIL: قبل وصف من غير رقم نسخة")
        ok = False
    if not problem(stale, "v0.4.102"):
        print("SELF-TEST FAIL: قبل وصف بيذكر نسخة قديمة")
        ok = False
    if problem("- ٠٫٤٫١٠٢: استيراد مخزون من متجري بقى بيعرض معاينة قبل أي تغيير في المخزون.\n", "v0.4.102"):
        print("SELF-TEST FAIL: رفض وصف بيذكر نسخة الإصدار الصح")
        ok = False
    if problem(good, "v0.10.60-vc118"):
        print("SELF-TEST FAIL: رفض الوصف الصح: %s" % problem(good, "v0.10.60-vc118"))
        ok = False
    if ok:
        print("SELF-TEST PASS: بترفض الفاضي والـplaceholder واسم التاج والإنجليزي والنسخة القديمة، وبتقبل السطر العربي")
    return 0 if ok else 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--self-test", action="store_true")
    ap.add_argument("--file", default="")
    ap.add_argument("--tag", default="")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    if not args.file:
        print("مرفوض: لازم --file لملف الوصف", file=sys.stderr)
        return 1
    if not os.path.isfile(args.file):
        print("مرفوض: ملف الوصف مش موجود: %s" % args.file, file=sys.stderr)
        return 1
    text = open(args.file, encoding="utf-8").read()
    why = problem(text, args.tag)
    if why:
        print("مرفوض: %s (%s)" % (why, args.file), file=sys.stderr)
        return 1
    print("   الوصف مقبول: %d حرف عربي · %d سطر" % (
        len(ARABIC.findall(text)), len([l for l in text.splitlines() if l.strip()])))
    return 0


if __name__ == "__main__":
    sys.exit(main())
