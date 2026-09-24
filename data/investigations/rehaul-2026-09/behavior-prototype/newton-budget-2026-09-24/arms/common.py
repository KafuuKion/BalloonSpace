"""Shared helpers of the perf-struct arms: exact single-match text replacement on source copies in $TMPDIR."""
import sys


def replace_once(text, old, new, label):
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"{label}: expected 1 match, found {count}")
    return text.replace(old, new)


def edit(path, edits):
    text = open(path).read()
    for label, old, new in edits:
        text = replace_once(text, old, new, label)
    open(path, "w").write(text)
