#!/usr/bin/env python3
"""make-table.py <prototype> <out>: the regen table of this integration (rows new|origin|original name|version diffs, paths
relative to the prototype directory). Every control of phase3-integration-acd-2026-09-24/math/red-registry.tsv (R1-R110,
RF, RA, RC, RD, RX) keeps its name and takes the ACD diff (regenerated there on the ACD sources) as its version; R23, R59,
R73, R94 and R110 also take the boundary drag branch's regenerated diff. The boundary drag faults R111-R159 of
boundary-drag-impl-2026-09-24/math become RB1-RB49 (R110 + k -> RBk)."""
import os, sys
proto, out = sys.argv[1:3]
acd = "phase3-integration-acd-2026-09-24/math"
bfd = "boundary-drag-impl-2026-09-24/math"
rows = []
for line in open(os.path.join(proto, acd, "red-registry.tsv")).read().split("\n")[1:]:
    if not line.strip(): continue
    name, origin, orig = line.split("\t")[:3]
    versions = ["%s/red-%s.diff" % (acd, name)]
    if name in ("R23", "R59", "R73", "R94", "R110"):
        versions.append("%s/red-%s.diff" % (bfd, name))
    rows.append("%s|%s|%s|%s" % (name, origin, orig, ",".join(versions)))
for k in range(1, 50):
    rows.append("RB%d|BFD|R%d|%s/red-R%d.diff" % (k, 110 + k, bfd, 110 + k))
open(out, "w").write("\n".join(rows) + "\n")
