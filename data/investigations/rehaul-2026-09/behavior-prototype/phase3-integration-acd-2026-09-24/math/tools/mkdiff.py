#!/usr/bin/env python3
"""mkdiff.py <prototype> <file> <out.diff> <replacements.py>: applies (old, new) string pairs (each old must occur exactly
once) to a copy of <file> and writes the unified diff with a/ b/ labels."""
import os, subprocess, sys, tempfile
proto, f, out, spec = sys.argv[1:5]
pairs = {}
exec(open(spec).read(), pairs)
text = open(os.path.join(proto, f)).read()
for old, new in pairs["REPLACEMENTS"]:
    assert text.count(old) == 1, "anchor must occur once: %r" % old[:120]
    text = text.replace(old, new)
tmp = tempfile.mkdtemp()
open(os.path.join(tmp, f), "w").write(text)
d = subprocess.run(["diff", "-u", "--label", "a/" + f, "--label", "b/" + f, os.path.join(proto, f), os.path.join(tmp, f)], capture_output=True, text=True).stdout
assert d, "no change"
open(out, "w").write(d)
