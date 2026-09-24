#!/usr/bin/env python3
"""Regenerate red-control diffs against the integrated sources.
usage: regen.py <prototype dir> <table> <out dir>
table lines: new|origin track|original name|versiondiff1,versiondiff2,... (paths relative to the prototype directory)
For every version that applies with fuzz 0 (patch -p1 -F0) to the integrated sources, a new diff is produced with diff -u;
the removed and added lines of the new diff must equal those of that version. Writes <out>/red-<new>.diff and prints one
status line per red control."""
import os, subprocess, sys, tempfile, shutil
FILES = ["World.swift", "Kernel.swift", "P3ContactMath.swift", "P3GasMediumMath.swift", "WorldGas.swift", "WorldTests.swift"]
proto, table, out = sys.argv[1:4]
os.makedirs(out, exist_ok=True)

def changed(text):
    lines = []
    for l in text.split("\n"):
        if l.startswith("---") or l.startswith("+++"):
            continue
        if l.startswith("-") or l.startswith("+"):
            lines.append(l)
    return lines

def files_of(text):
    return [l[6:].strip() for l in text.split("\n") if l.startswith("+++ b/")]

for row in open(table):
    row = row.strip()
    if not row or row.startswith("#"):
        continue
    new, origin, orig, versions = row.split("|")
    results = []
    versions = ",".join(os.path.join(proto, v) for v in versions.split(","))
    for v in versions.split(","):
        text = open(v).read()
        tmp = tempfile.mkdtemp()
        for f in FILES:
            shutil.copy(os.path.join(proto, f), tmp)
        r = subprocess.run(["patch", "-s", "-p1", "-F0", "--no-backup-if-mismatch", "-i", os.path.abspath(v)], cwd=tmp, capture_output=True, text=True)
        if r.returncode != 0:
            shutil.rmtree(tmp); results.append((v, None, "does not apply")); continue
        diff = ""
        for f in files_of(text):
            d = subprocess.run(["diff", "-u", "--label", "a/" + f, "--label", "b/" + f, os.path.join(proto, f), os.path.join(tmp, f)], capture_output=True, text=True).stdout
            diff += d
        shutil.rmtree(tmp)
        same = changed(diff) == changed(text)
        results.append((v, diff, "same changed lines" if same else "changed lines differ"))
    good = [r for r in results if r[1] is not None and r[2] == "same changed lines"]
    if not good:
        # Context changed: anchor every change group (consecutive removed then added lines) on its removed lines alone,
        # which must occur exactly once in the integrated file; the changed lines stay those of the version.
        for v in versions.split(","):
            text = open(v).read()
            diff = ""
            ok = True
            for f in files_of(text):
                block = text.split("+++ b/" + f, 1)[1].split("\n--- a/", 1)[0]
                lines = open(os.path.join(proto, f)).read().split("\n")
                groups, cur = [], None
                for l in block.split("\n")[1:]:
                    if l.startswith("-") or l.startswith("+"):
                        if cur is None: cur = ([], [])
                        (cur[0] if l.startswith("-") else cur[1]).append(l[1:])
                    else:
                        if cur is not None: groups.append(cur); cur = None
                if cur is not None: groups.append(cur)
                patched = list(lines)
                for removed, added in groups:
                    hits = [i for i in range(len(patched) - len(removed) + 1) if patched[i:i + len(removed)] == removed] if removed else []
                    if len(hits) != 1: ok = False; break
                    i = hits[0]
                    patched[i:i + len(removed)] = added
                if not ok: break
                tmp = tempfile.mkdtemp()
                open(os.path.join(tmp, f), "w").write("\n".join(patched))
                diff += subprocess.run(["diff", "-u", "--label", "a/" + f, "--label", "b/" + f, os.path.join(proto, f), os.path.join(tmp, f)], capture_output=True, text=True).stdout
                shutil.rmtree(tmp)
            if ok and changed(diff) == changed(text):
                results.append((v, diff, "same changed lines"))
                good = [results[-1]]
                break
    diffs = sorted(set(r[1] for r in good))
    if len(diffs) == 1:
        open(os.path.join(out, "red-%s.diff" % new), "w").write(diffs[0])
        print("%s|%s|%s|%s|%s" % (new, origin, orig, "reanchored" if len(results) > len(versions.split(",")) else "ok", ",".join(os.path.relpath(r[0], proto) for r in good)))
    else:
        print("%s|%s|%s|MANUAL|%s" % (new, origin, orig, "; ".join("%s: %s" % (os.path.relpath(r[0], proto), r[2]) for r in results)))
