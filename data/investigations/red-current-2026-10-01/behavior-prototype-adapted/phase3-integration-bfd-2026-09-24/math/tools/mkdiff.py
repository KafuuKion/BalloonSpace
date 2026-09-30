#!/usr/bin/env python3
"""mkdiff.py <prototype> <out.diff> <replacements.py>: applies the (old, new) string pairs of REPLACEMENTS (each old must
occur exactly once) to a copy of FILE (default World.swift) of the spec and writes the unified diff with a/ b/ labels.
Copied from phase3-integration-acd-2026-09-24/math/tools/mkdiff.py with the file taken from the spec."""
import os, subprocess, sys, tempfile
proto, out, spec = sys.argv[1:4]
pairs = {"FILE": "World.swift"}
exec(open(spec).read(), pairs)
f = pairs["FILE"]
text = open(os.path.join(proto, f)).read()
for old, new in pairs["REPLACEMENTS"]:
    assert text.count(old) == 1, "anchor must occur once: %r" % old[:120]
    text = text.replace(old, new)
tmp = tempfile.mkdtemp()
open(os.path.join(tmp, f), "w").write(text)
d = subprocess.run(["diff", "-U" + str(pairs.get("CONTEXT", 3)), "--label", "a/" + f, "--label", "b/" + f, os.path.join(proto, f), os.path.join(tmp, f)], capture_output=True, text=True).stdout
assert d, "no change"
open(out, "w").write(d)
