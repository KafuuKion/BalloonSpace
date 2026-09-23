#!/usr/bin/env python3
"""Summaries of the I2 dynamic runs (results-<run>.ndjson) into ground-hole-summary.json."""
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
G = 9.80665
RUNS = ["drop", "drop-full-weight", "drop-10s", "ground-push", "hole-push"]


def load(run):
    lines = [json.loads(line) for line in (HERE / f"results-{run}.ndjson").read_text().splitlines() if line.strip()]
    return lines[0], lines[1:]


def intervals(flags):
    """Contiguous runs of True as [first, last] frame numbers (flags indexed from frame 1)."""
    out, start = [], None
    for i, flag in enumerate(flags, start=1):
        if flag and start is None:
            start = i
        if not flag and start is not None:
            out.append([start, i - 1])
            start = None
    if start is not None:
        out.append([start, len(flags)])
    return out


def common(header, frames):
    reasons = [r for f in frames for r in f["substepStopReasons"]]
    seeds = [(rounds, constraints) for f in frames for rounds, constraints in zip(f["seedRounds"], f["seedConstraints"])]
    bodies = len(header["bodies"])
    cpu = [f["cpuSeconds"] for f in frames]
    return {
        "task": header["taskID"], "sourceCommit": header["sourceCommit"], "startedAt": header["startedAt"],
        "frames": len(frames), "plannedFrames": header["frames"], "completed": len(frames) == header["frames"] and frames[-1]["stopReason"] in ("converged", "completed"),
        "substeps": len(reasons), "converged": reasons.count("converged"), "budgetExhaustedCompleted": reasons.count("completed"),
        "completedFrames": [f["frame"] for f in frames if "completed" in f["substepStopReasons"]],
        "splits": sum(f["splits"] for f in frames),
        "seedMaxRounds": max(r for r, _ in seeds), "seedMaxConstraints": max(c for _, c in seeds),
        "substepsWithSeedConstraints": sum(1 for _, c in seeds if c > 0),
        "maxOuter": max(max(f["outerIterations"]) for f in frames),
        "maxRelativeLinearResidual": max(f["maxRelativeLinearResidual"] for f in frames),
        "maxStrictSelfCrossings": [max(f["bodies"][b]["strictSelfCrossings"] for f in frames) for b in range(bodies)],
        "maxInvertedTriangles": [max(f["bodies"][b]["invertedTriangles"] for f in frames) for b in range(bodies)],
        "minTriangleAreaRatio": [min(f["bodies"][b]["minimumTriangleAreaRatio"] for f in frames) for b in range(bodies)],
        "maxCrossBodyCrossings": max(f["crossBodyCrossings"] for f in frames),
        "maxWallCrossings": max(f["wallCrossings"] for f in frames),
        "maxPointsInsideWall": max(f["boundaryPointsInsideWall"] for f in frames),
        "cumulativeDragJ": frames[-1]["cumulativeDragDissipationJ"], "cumulativeMaterialJ": frames[-1]["cumulativeMaterialDissipationJ"],
        "cumulativeExternalWorkJ": frames[-1]["cumulativeExternalWorkJ"], "cumulativePathExternalWorkJ": frames[-1]["cumulativePathExternalWorkJ"],
        "energyResidualJ": frames[-1]["energyResidualJ"], "pathEnergyResidualJ": frames[-1]["pathEnergyResidualJ"],
        "cpuTotalSeconds": sum(cpu), "cpuMaxFrameSeconds": max(cpu), "ledgerSeconds": sum(f["ledgerCPUSeconds"] for f in frames),
    }


def body_series(frames, b, every):
    return [
        {"frame": f["frame"], "t": round(f["timeSeconds"], 6), "centroidY": f["bodies"][b]["centroid"][1],
         "velocity": f["bodies"][b]["centroidVelocity"], "spin": f["bodies"][b]["spinAngularVelocity"],
         "boundaryVelocityRMS": f["bodies"][b]["boundaryVelocityRMS"], "rigidRemovedRMS": f["bodies"][b]["rigidRemovedDeformationMeters"],
         "bottomFlattening": f["bodies"][b]["bottomFlatteningMeters"], "pointsNearGround": f["bodies"][b]["pointsNearGround"],
         "groundForce": f["bodies"][b]["groundForceNewton"], "kinetic": f["bodies"][b]["kineticEnergyJ"]}
        for f in frames if f["frame"] % every == 0
    ]


def ground_summary(header, frames):
    body = header["bodies"][0]
    weight = body["weightMassKg"] * G
    contact = [f["maxGroundRowsDuringSolve"] > 0 or f["groundRows"] > 0 for f in frames]
    spans = intervals(contact)
    first = spans[0][0]
    before = frames[first - 2]["bodies"][0]["centroidVelocity"][1] if first > 1 else None
    airborne = [[a[1] + 1, b[0] - 1] for a, b in zip(spans, spans[1:])]
    bounces = []
    for a, b in airborne:
        seg = frames[a - 1:b]
        top = max(seg, key=lambda f: f["bodies"][0]["centroid"][1])
        bounces.append({"frames": [a, b], "apexFrame": top["frame"], "apexCentroidY": top["bodies"][0]["centroid"][1],
                        "launchVelocityY": frames[a - 1]["bodies"][0]["centroidVelocity"][1]})
    gaps = [f["minimumSubstepGroundGapMeters"] for f in frames if f.get("minimumSubstepGroundGapMeters") is not None]
    flat = max(frames, key=lambda f: f["bodies"][0]["bottomFlatteningMeters"])
    end = frames[-1]["bodies"][0]
    quiet = [f["bodies"][0]["boundaryVelocityRMS"] < 5e-3 for f in frames]
    return {
        "weightN": weight, "groundContactSpans": spans, "firstContactFrame": first, "centroidVelocityYBeforeFirstContact": before,
        "airborneBounces": bounces, "minimumGroundGapMeters": min(gaps),
        "peakBottomFlattening": {"frame": flat["frame"], "meters": flat["bodies"][0]["bottomFlatteningMeters"],
                                 "pointsNearGround": flat["bodies"][0]["pointsNearGround"], "nearGroundWidth": flat["bodies"][0]["nearGroundWidthMeters"],
                                 "minTriangleAreaRatio": flat["bodies"][0]["minimumTriangleAreaRatio"]},
        "peakRigidRemovedRMS": max(f["bodies"][0]["rigidRemovedDeformationMeters"] for f in frames),
        "quietSpans(boundaryVelocityRMS<5e-3)": intervals(quiet),
        "end": {"centroidY": end["centroid"][1], "velocity": end["centroidVelocity"], "spin": end["spinAngularVelocity"],
                "boundaryVelocityRMS": end["boundaryVelocityRMS"], "rigidRemovedRMS": end["rigidRemovedDeformationMeters"],
                "bottomFlattening": end["bottomFlatteningMeters"], "pointsNearGround": end["pointsNearGround"],
                "nearGroundWidth": end["nearGroundWidthMeters"], "groundForceN": end["groundForceNewton"],
                "groundForceOverWeight": end["groundForceNewton"] / weight, "kinetic": end["kineticEnergyJ"]},
        "maxSpinAbs": max(abs(f["bodies"][0]["spinAngularVelocity"]) for f in frames),
    }


def push_summary(header, frames):
    base = ground_summary(header, frames)
    wall = intervals([f["maxExternalRowsDuringSolve"] > 0 or f["externalRows"] > 0 for f in frames])
    gaps = [f["minimumSubstepExternalGapMeters"] for f in frames if f.get("minimumSubstepExternalGapMeters") is not None and f["externalRows"] > 0]
    before = frames[59]["bodies"][0]
    stop = frames[179]
    vx = [f["bodies"][0]["centroidVelocity"][0] for f in frames]
    peak = max(range(len(vx)), key=lambda i: vx[i])
    return base | {
        "restBeforePush(frame60)": {"boundaryVelocityRMS": before["boundaryVelocityRMS"], "groundForceOverWeight": before["groundForceNewton"] / base["weightN"],
                                    "centroidY": before["centroid"][1], "spin": before["spinAngularVelocity"]},
        "wallContactSpans": wall, "minimumWallGapInContact": min(gaps) if gaps else None,
        "peakCentroidVx": {"frame": peak + 1, "value": vx[peak], "overWallSpeed": vx[peak] / 0.3},
        "atWallStop(frame180)": {"vx": stop["bodies"][0]["centroidVelocity"][0], "wallGap": stop.get("minimumSubstepExternalGapMeters"),
                                 "centroidY": stop["bodies"][0]["centroid"][1]},
        "endVx": vx[-1], "centroidYRange": [min(f["bodies"][0]["centroid"][1] for f in frames), max(f["bodies"][0]["centroid"][1] for f in frames)],
    }


def hole_summary(header, frames):
    contact = intervals([f["maxCrossRowsDuringSolve"] > 0 or f["crossRows"] > 0 for f in frames])
    gaps = [f["minimumSubstepCrossGapMeters"] for f in frames if f.get("minimumSubstepCrossGapMeters") is not None and f["crossRows"] > 0]
    masses = [b["inertialMassKg"] for b in header["bodies"]]
    momentum = [sum(m * f["bodies"][b]["centroidVelocity"][0] for b, m in enumerate(masses)) for f in frames]
    return {
        "crossContactSpans": contact, "contactFrames": sum(b - a + 1 for a, b in contact),
        "minimumCrossGapInContact": min(gaps), "maxCrossRows": max(f["maxCrossRowsDuringSolve"] for f in frames),
        "maxDiscPointsOutsideHole": max(f["discPointsOutsideHole"] for f in frames),
        "maxDiscPointsInDonutMaterial": max(f["discPointsInDonutMaterial"] for f in frames),
        "velocityAfterFrame1": [f["centroidVelocity"] for f in frames[0]["bodies"]],
        "endVelocity": [f["centroidVelocity"] for f in frames[-1]["bodies"]],
        "maxDiscVx": max(f["bodies"][1]["centroidVelocity"][0] for f in frames),
        "endSpin": [f["spinAngularVelocity"] for f in frames[-1]["bodies"]],
        "peakRigidRemovedRMS": [max(f["bodies"][b]["rigidRemovedDeformationMeters"] for f in frames) for b in range(2)],
        "peakMaxRigidRemoved": [max(f["bodies"][b]["maxRigidRemovedDisplacementMeters"] for f in frames) for b in range(2)],
        "xMomentumFrame1End": [momentum[0], momentum[-1]],
        "endRelativeCentroid": [a - b for a, b in zip(frames[-1]["bodies"][1]["centroid"], frames[-1]["bodies"][0]["centroid"])],
    }


def main():
    summary = {}
    for run in RUNS:
        path = HERE / f"results-{run}.ndjson"
        if not path.exists():
            continue
        header, frames = load(run)
        entry = {"header": {k: header.get(k) for k in ("mode", "gravity", "groundY", "wallKeyframes", "frames")},
                 "bodies": header["bodies"], "common": common(header, frames)}
        if header["mode"] == "hole-push":
            entry["hole"] = hole_summary(header, frames)
            entry["series"] = [body_series(frames, b, 12) for b in range(2)]
        elif header["mode"] == "ground-push":
            entry["push"] = push_summary(header, frames)
            entry["series"] = body_series(frames, 0, 12)
        else:
            entry["ground"] = ground_summary(header, frames)
            entry["series"] = body_series(frames, 0, 12 if len(frames) <= 360 else 60)
        summary[run] = entry
    (HERE / "ground-hole-summary.json").write_text(json.dumps(summary, indent=1, sort_keys=True) + "\n")
    for run, entry in summary.items():
        print(run, json.dumps({k: v for k, v in entry.items() if k not in ("series", "bodies", "header")}, sort_keys=True))


if __name__ == "__main__":
    main()
