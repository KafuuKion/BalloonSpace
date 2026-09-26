#!/usr/bin/env python3
"""P3-H follow-up hold dynamics: one line per run (results-<mode>-<hold>-<asset>.ndjson) with the controller events and the
1.x replay's first mismatch, H2 violations, crossings and splits, and for every ball that retreated the HD7 readings of the
0.6 s after its first retreat (peak mass-centroid speed, largest per-frame mass-centroid displacement, rise of the highest
outline point above its resting height, rise of the mass centroid over its height at the retreat), the hold pieces, and
the deformation decay: E_rel = stored energy before the switch frame minus the pair potentials it switched off, E_floor =
the least stored energy of the 1.5 s after the retreat, decay10 = first frame end with E - E_floor <= 0.1 (E_rel - E_floor);
height95 = first frame end with height ratio >= 0.95. Writes summary.log next to this script."""
import json, os, glob, sys
here = os.path.dirname(os.path.abspath(__file__))
dt = 1.0 / 120.0
out = []
args = [a for a in sys.argv[1:] if not a.startswith("--out=")]
target = next((a[6:] for a in sys.argv[1:] if a.startswith("--out=")), None)
paths = args or sorted(glob.glob(os.path.join(here, "results-*.ndjson")))
for path in paths:
    rows = [json.loads(l) for l in open(path)]
    head, frames, s = rows[0], [r for r in rows if r["kind"] == "frame"], rows[-1]
    name = os.path.basename(path)[8:-7]
    line = [f"{name}: commit {head['sourceCommit']} frames {s['frames']}" + (f" FAILED at {s['failedAt']:.3f}s ({s['failure']})" if s.get("failedAt") is not None else "")]
    line.append(f"events {s['events']}")
    if s.get("firstMismatch1x") is not None: line.append(f"1.x {'identical' if s['firstMismatch1x'] == 'identical' else s['firstMismatch1x'][:120]}")
    line.append(f"H2 violations {s['atomicViolations']} crossings {s['crossings']} splits {s['splits']}")
    line.append(f"max squeeze {s['maxSqueeze']:.3f} max deficit {s['maxAreaDeficit']:.4f}")
    for k in range(len(frames[0]["bodies"])):
        trig = next((i for i, f in enumerate(frames) if any(e.startswith("retreat") for e in f["events"]) and k == 0), None) if len(frames[0]["bodies"]) == 1 else None
        rel = next((r for r in s.get("holdReleases", []) if r["body"] == k), None)
        if rel is None: continue
        trig = rel["retreatFrame"]
        f0 = frames[trig]
        t0 = f0["time"] - dt
        window = [f for f in frames[trig:] if f["time"] - t0 <= 1.5 + 1e-9]
        if "storedStart" in f0:
            e_rel = f0["storedStart"] + f0["switchedOff"]
            floor = min(f["stored"] for f in window)
            decay = next((f["time"] - t0 for f in window if f["stored"] - floor <= 0.1 * (e_rel - floor)), None)
            decay1 = next((f["time"] - t0 for f in window if f["stored"] - floor <= 0.01 * (e_rel - floor)), None)
        else:
            e_rel, floor, decay, decay1 = float("nan"), 0.0, rel.get("decayTo10"), None
        h95 = next((f["time"] - t0 for f in window if f["bodies"][k]["heightRatio"] >= 0.95), None)
        line.append(f"ball {k}: retreat {t0:.3f}s | peak centroid speed {rel['peakCentroidSpeed']:.3f} m/s, max frame centroid step {1000 * rel['maxFrameCentroidStep']:.2f} mm, apex rise {1000 * rel['apexRise']:.1f} mm, centroid rise {1000 * rel['centroidRise']:.1f} mm | E_rel {e_rel - floor:.4g} J over floor, decay10 {decay if decay is None else round(decay, 4)} s, decay1 {decay1 if decay1 is None else round(decay1, 4)} s, height95 {h95 if h95 is None else round(h95, 4)} s, hold pieces {rel['holdPieces']} | end centroid ({rel['endCentroid'][0]:.3f},{rel['endCentroid'][1]:.3f})")
    line.append(f"mean CPU {s['meanCPUms']:.1f} ms/frame")
    out.append(" | ".join(line))
if target or not args:
    open(target or os.path.join(here, "summary.log"), "w").write("\n".join(out) + "\n")
print("\n".join(out))
