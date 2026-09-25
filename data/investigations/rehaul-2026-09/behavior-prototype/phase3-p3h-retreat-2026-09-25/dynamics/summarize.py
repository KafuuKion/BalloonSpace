#!/usr/bin/env python3
"""P3-H dynamics: one line per run from results-<run>.ndjson (header, frames, summary): the controller events of 2.x and of
the 1.x replay and their first mismatch, H2 violations and crossings, the largest squeeze and area deficit, retreat and
return times, the HD7 release readings, the window pair's deferred and admitted times, the stacked pair's admission and
speeds, the drive work, the end state and the mean CPU per frame. Writes summary.log next to this script."""
import json, os, glob
here = os.path.dirname(os.path.abspath(__file__))
out = []
for path in sorted(glob.glob(os.path.join(here, "results-*.ndjson"))):
    rows = [json.loads(l) for l in open(path)]
    head, frames, s = rows[0], [r for r in rows if r["kind"] == "frame"], rows[-1]
    run = head["mode"]
    dt = 1.0 / 120.0
    line = [f"{run}: commit {head['sourceCommit']} frames {s['frames']}" + (f" FAILED at {s['failedAt']:.3f}s ({s['failure']})" if s.get("failedAt") is not None else "")]
    line.append(f"events 2.x {s['events']}")
    if s.get("firstMismatch1x") is not None: line.append(f"1.x {s['events1x']} first mismatch: {s['firstMismatch1x']}")
    line.append(f"H2 violations {s['atomicViolations']} crossings {s['crossings']} splits {s['splits']}")
    line.append(f"max squeeze {s['maxSqueeze']:.3f} max deficit {s['maxAreaDeficit']:.4f}")
    if s.get("retreatTime") is not None: line.append(f"retreat {s['retreatTime']:.3f}s")
    if s.get("returnTime") is not None: line.append(f"return {s['returnTime']:.3f}s")
    if s.get("releasePeakVertexSpeed") is not None:
        line.append(f"release (0.5 s after the retreat): peak vertex speed {s['releasePeakVertexSpeed']:.3f} m/s, max frame centroid displacement {1000 * s['releaseMaxFrameDisplacement']:.2f} mm, height back to 0.95 after {s['releaseRecoveryTime']}")
    if frames and frames[0]["windowPairs"]:
        states = [f["windowPairs"][0] for f in frames]
        deferred = [f["time"] for f in frames if f["windowPairs"][0] == "deferred"]
        if deferred:
            first_def, last_def = deferred[0], deferred[-1]
            adm = next((f["time"] for f in frames if f["time"] > first_def and f["windowPairs"][0] == "admitted"), None)
            line.append(f"window pair deferred {first_def - dt:.3f}-{last_def:.3f}s, admitted {adm if adm is None else round(adm, 3)}, end {states[-1]}")
        line.append(f"max coverage {max(f['coverage'] for f in frames):.3f}")
    if s.get("admittedTime") is not None or run.startswith("c4"):
        line.append(f"stacked pair admitted {s.get('admittedTime')}, max centroid speed while deferred {s.get('maxCentroidSpeedWhileDeferred'):.3f} m/s, max vertex speed while deferred {s.get('maxVertexSpeedWhileDeferred'):.3f} m/s, drive work {s['driveWork']:.2e} J")
    last = frames[-1]
    b = last["bodies"][0]
    line.append(f"end: layer {b['layer']} centroid ({b['centroid'][0]:.3f},{b['centroid'][1]:.3f}) height ratio {b['heightRatio']:.3f} peak vertex speed {max(max(bb['maxVertexSpeed'] for bb in f['bodies']) for f in frames):.3f} m/s")
    line.append(f"mean CPU {s['meanCPUms']:.1f} ms/frame")
    out.append(" | ".join(line))
open(os.path.join(here, "summary.log"), "w").write("\n".join(out) + "\n")
print("\n".join(out))
