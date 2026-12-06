#!/usr/bin/env python3
"""usage: table.py <dir> [<dir> ...]  press-run summary: peak overlap pt2, >10pt jumps, max jump pt, jag mean/max, cpu."""
import re, sys, os
rows = ["press-heart-0.85", "press-heart-0.75", "press-heart-0.6", "press-heart-0.55",
        "press-gd-0.85", "press-gd-0.75", "press-gd-0.6", "press-gd-0.55",
        "press-bunny-0.6", "press-notes-0.6", "press-rabbit-cookie-0.6", "press-treble-0.6"]
def read(d, r):
    p = os.path.join(d, r, "log.txt")
    if not os.path.exists(p): return "-"
    t = open(p).read()
    ov = re.search(r"= (\d+) pt2 at frame", t); bj = re.search(r"jump > 10 pt: (\d+)", t)
    mj = re.search(r"centroid jump [0-9.]+ m \(([0-9.]+) pt\)", t)
    jg = re.search(r"seam jag \(hold\) mean ([0-9.]+) mm, max ([0-9.]+)", t)
    cpu = re.search(r"thread CPU ([0-9.]+)", t)
    if not ov: return "FAIL" + (" EXIT" + t.split("EXIT")[-1].strip()[:3] if "EXIT" in t else "")
    return "%4s %s/%4s j%s/%s c%s" % (ov.group(1), bj.group(1), mj.group(1), jg.group(1)[:4], jg.group(2)[:5], cpu.group(1) if cpu else "?")
dirs = sys.argv[1:]
print("%-24s" % "run" + "".join("%-34s" % os.path.basename(d.rstrip("/")) for d in dirs))
for r in rows:
    print("%-24s" % r[6:] + "".join("%-34s" % read(d, r) for d in dirs))
