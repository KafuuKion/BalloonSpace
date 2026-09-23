#!/usr/bin/env python3
"""Summarize the I3 NDJSON outputs (squeeze, stack, drop, push, cost, rebound) into multi-asset-summary.json."""
import json
import math
from pathlib import Path

HERE = Path(__file__).resolve().parent
H = 1e-5
DT = 1.0 / 120.0
SHAPES = ["round", "treble", "notes", "bunny", "donut", "heart", "rabbit-cookie"]
STATES = ["deflated", "normal", "max"]


def load(run):
    path = HERE / f"results-{run}.ndjson"
    if not path.exists():
        return None
    lines = [json.loads(line) for line in path.read_text().splitlines()]
    headers = [l for l in lines if l.get("kind") == "header"]
    frames = [l for l in lines if l.get("kind") != "header"]
    failure = HERE / f"failure-{run}.json"
    return headers, frames, json.loads(failure.read_text()) if failure.exists() else None


def percentile(values, q):
    s = sorted(values)
    if not s:
        return None
    k = (len(s) - 1) * q
    lo, hi = math.floor(k), math.ceil(k)
    return s[lo] + (s[hi] - s[lo]) * (k - lo)


def split_causes(frames):
    causes = {}
    for f in frames:
        for c in f.get("splitCauses", []):
            causes[c] = causes.get(c, 0) + 1
    return causes


def chord_kinds(frames):
    """Chord events of polyline-certified pieces by kind (event rows: piece, point owner, point, edge owner, ...)."""
    kinds = {}
    for f in frames:
        for e in f.get("chordEvents", []):
            point_owner, edge_owner = int(e[1]), int(e[3])
            kind = "ground" if e[4] < 0 else ("external" if edge_owner < 0 or point_owner < 0 else ("self" if point_owner == edge_owner else "cross"))
            kinds[kind] = kinds.get(kind, 0) + 1
    return kinds


def common(headers, frames, failure):
    reasons = [r for f in frames for r in f["substepStopReasons"]]
    body_count = max(len(f["bodies"]) for f in frames)
    gaps = {k: [f[k] for f in frames if f.get(k) is not None] for k in
            ["minimumSubstepGroundGapMeters", "minimumSubstepExternalGapMeters", "minimumSubstepCrossGapMeters"]}
    return {
        "taskID": headers[0]["taskID"],
        "sourceCommit": headers[0]["sourceCommit"],
        "startedAt": headers[0]["startedAt"],
        "framesRun": len(frames),
        "framesPlanned": sum(h["frames"] for h in headers),
        "completed": failure is None and len(frames) == sum(h["frames"] for h in headers),
        "failure": None if failure is None else {k: failure[k] for k in ["phase", "frame", "stopReason", "timeSeconds", "h", "splitDepth", "seedRounds", "failingEvent"]},
        "stopReasonCounts": {r: reasons.count(r) for r in sorted(set(reasons))},
        "splitsTotal": sum(f["splits"] for f in frames),
        "splitCauses": split_causes(frames),
        "polylineCertifiedPieces": sum(1 for f in frames for legs in f["polylineLegs"] if legs > 0),
        "maxPolylineLegs": max((legs for f in frames for legs in f["polylineLegs"]), default=0),
        "polylineFrames": [f["frame"] for f in frames if any(legs > 0 for legs in f["polylineLegs"])],
        "chordEventKinds": chord_kinds(frames),
        "seedConstrainedPieces": sum(1 for f in frames for c in f["seedConstraints"] if c > 0),
        "maxSeedRounds": max(max(f["seedRounds"]) for f in frames),
        "maxSelfRows": max(f["selfRows"] for f in frames),
        "maxCrossRowsDuringSolve": max(f["maxCrossRowsDuringSolve"] for f in frames),
        "maxExternalRowsDuringSolve": max(f["maxExternalRowsDuringSolve"] for f in frames),
        "maxGroundRowsDuringSolve": max(f["maxGroundRowsDuringSolve"] for f in frames),
        "minimumGroundGapMeters": min(gaps["minimumSubstepGroundGapMeters"], default=None),
        "minimumExternalGapMeters": min(gaps["minimumSubstepExternalGapMeters"], default=None),
        "minimumCrossGapInContactMeters": min((f["minimumSubstepCrossGapMeters"] for f in frames
                                               if f.get("minimumSubstepCrossGapMeters") is not None and f["maxCrossRowsDuringSolve"] > 0), default=None),
        "peakSelfCrossings": max(b["strictSelfCrossings"] for f in frames for b in f["bodies"]),
        "peakCrossBodyCrossings": max(f["crossBodyCrossings"] for f in frames),
        "peakWallCrossings": max(f["wallCrossings"] for f in frames),
        "peakBoundaryPointsInsideWall": max(f["boundaryPointsInsideWall"] for f in frames),
        "peakInvertedTriangles": max(b["invertedTriangles"] for f in frames for b in f["bodies"]),
        "minimumTriangleAreaRatio": [min(f["bodies"][b]["minimumTriangleAreaRatio"] for f in frames if len(f["bodies"]) > b) for b in range(body_count)],
        "cpuSecondsTotal": sum(f["cpuSeconds"] for f in frames),
        "cpuSecondsPerFrameMax": max(f["cpuSeconds"] for f in frames),
        "ledgerCPUSeconds": sum(f["ledgerCPUSeconds"] for f in frames),
    }


def rest(frame, header, b):
    body = frame["bodies"][b]
    weight = header["bodies"][b]["weightMassKg"] * 9.80665
    return {
        "boundaryVelocityRMS": body["boundaryVelocityRMS"],
        "residualSpeedRMS": body.get("residualSpeedRMS"),
        "centroidVelocity": body["centroidVelocity"],
        "spinAngularVelocity": body["spinAngularVelocity"],
        "kineticEnergyJ": body["kineticEnergyJ"],
        "groundForceOverWeight": body["groundForceNewton"] / weight if weight > 0 else None,
        "rigidRemovedDeformationMeters": body["rigidRemovedDeformationMeters"],
    }


def window_rms(frames, b, start, end, key="boundaryVelocityRMS"):
    values = [f["bodies"][b].get(key) for f in frames if start < f["timeSeconds"] <= end + 1e-9 and f["bodies"][b].get(key) is not None]
    return max(values) if values else None


def squeeze(run):
    data = load(run)
    if data is None:
        return None
    headers, frames, failure = data
    header = headers[0]
    hold = float(header["parameters"]["hold"])
    release = 0.5 + hold
    out = common(headers, frames, failure)
    grab = [f for f in frames if f["bodies"][0].get("grabForceNewton") is not None]
    contact = [f for f in frames if f["maxCrossRowsDuringSolve"] > 0 or f["crossRows"] > 0]
    peak_force = max(grab, key=lambda f: max(b.get("grabForceNewton") for b in f["bodies"]))
    peak_contact = max(frames, key=lambda f: min(f["contactLengthsWithin1mmMeters"]))
    peak_def = max(frames, key=lambda f: max(b["rigidRemovedDeformationMeters"] for b in f["bodies"]))
    after = [f for f in frames if f["timeSeconds"] > release + 1e-9]
    held_contact = [f["frame"] for f in contact if f["timeSeconds"] <= release + 1e-9]
    released_contact = [f["frame"] for f in contact if f["timeSeconds"] > release + 1e-9]
    def rel(f):
        va, vb = f["bodies"][0]["centroidVelocity"], f["bodies"][1]["centroidVelocity"]
        ca, cb = f["bodies"][0]["centroid"], f["bodies"][1]["centroid"]
        d = [cb[0] - ca[0], cb[1] - ca[1]]
        n = math.hypot(*d)
        return ((vb[0] - va[0]) * d[0] + (vb[1] - va[1]) * d[1]) / n, n
    at_release = next(f for f in frames if f["timeSeconds"] >= release - 1e-9)
    windows = [(t, t + 0.25) for t in [0.0, 0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.25, 2.5, 2.75, 3.0, 3.25]]
    out.update({
        "holdSeconds": hold,
        "releaseTime": release,
        "peakGrabForceNewton": [max(b.get("grabForceNewton") for b in peak_force["bodies"]), peak_force["frame"]],
        "grabForceAtRampEndNewton": [b.get("grabForceNewton") for b in next(f for f in frames if abs(f["timeSeconds"] - 0.5) < 1e-6)["bodies"]],
        "peakContactLengthWithin1mmMeters": [peak_contact["contactLengthsWithin1mmMeters"], peak_contact["frame"]],
        "peakContactLengthWithin10hMeters": max(min(f["contactLengthsWithin10hMeters"]) for f in frames),
        "peakRigidRemovedDeformationRMSMeters": [[b["rigidRemovedDeformationMeters"] for b in peak_def["bodies"]], peak_def["frame"]],
        "peakRigidRemovedDisplacementMeters": max(b["maxRigidRemovedDisplacementMeters"] for f in frames for b in f["bodies"]),
        "contactFramesWhileHeld": [held_contact[0], held_contact[-1]] if held_contact else None,
        "contactFramesAfterRelease": [released_contact[0], released_contact[-1], len(released_contact)] if released_contact else None,
        "atRelease": {
            "frame": at_release["frame"], "centroids": [b["centroid"] for b in at_release["bodies"]],
            "centroidVelocities": [b["centroidVelocity"] for b in at_release["bodies"]],
            "spin": [b["spinAngularVelocity"] for b in at_release["bodies"]],
            "crossRows": at_release["crossRows"], "contactLength1mm": at_release["contactLengthsWithin1mmMeters"],
            "storedEnergyJ": at_release["storedEnergyJ"], "kineticEnergyJ": sum(b["kineticEnergyJ"] for b in at_release["bodies"]),
        },
        "separationSpeedAfterRelease": [
            {"frame": f["frame"], "t": round(f["timeSeconds"], 4), "relativeNormalSpeed": rel(f)[0], "centroidDistance": rel(f)[1],
             "minCrossGap": f.get("minimumSubstepCrossGapMeters")}
            for f in after if (f["frame"] - after[0]["frame"]) in (0, 5, 10, 20, 30, 60, 120, 239)
        ],
        "boundaryVelocityRMSWindows": [
            {"window": [a, b], "boundaryMax": [window_rms(frames, 0, a, b), window_rms(frames, 1, a, b)],
             "residualMax": [window_rms(frames, 0, a, b, "residualSpeedRMS"), window_rms(frames, 1, a, b, "residualSpeedRMS")]}
            for a, b in windows if a < frames[-1]["timeSeconds"]
        ],
        "end": [rest(frames[-1], header, b) for b in range(2)],
        "kineticEnergyEndJ": sum(b["kineticEnergyJ"] for b in frames[-1]["bodies"]),
        "storedEnergyEndJ": frames[-1]["storedEnergyJ"],
        "cumulativeDragJ": frames[-1]["cumulativeDragDissipationJ"],
        "cumulativeMaterialJ": frames[-1]["cumulativeMaterialDissipationJ"],
        "trace": [
            {"frame": f["frame"], "t": round(f["timeSeconds"], 4), "grabForce": [b.get("grabForceNewton") for b in f["bodies"]],
             "contact1mm": f["contactLengthsWithin1mmMeters"], "crossRows": f["crossRows"],
             "centroids": [b["centroid"] for b in f["bodies"]], "velocities": [b["centroidVelocity"] for b in f["bodies"]],
             "spin": [b["spinAngularVelocity"] for b in f["bodies"]], "deformationRMS": [b["rigidRemovedDeformationMeters"] for b in f["bodies"]],
             "boundaryRMS": [b["boundaryVelocityRMS"] for b in f["bodies"]], "stored": f["storedEnergyJ"],
             "kinetic": sum(b["kineticEnergyJ"] for b in f["bodies"])}
            for f in frames if f["frame"] % 10 == 0
        ],
    })
    return out


def stack():
    data = load("stack")
    if data is None:
        return None
    headers, frames, failure = data
    out = common(headers, frames, failure)
    settle = [f for f in frames if f["phase"] == 0]
    drop = [f for f in frames if f["phase"] == 1]
    h1 = headers[1]
    contact = [f for f in drop if f["maxCrossRowsDuringSolve"] > 0]
    top_ground = [f["frame"] for f in drop if f["bodies"][2].get("minimumGroundGapMeters", 1.0) < H]
    def dist(f):
        a, b = f["bodies"][0]["centroid"], f["bodies"][1]["centroid"]
        return b[0] - a[0]
    out.update({
        "settleEnd": [rest(settle[-1], headers[0], b) for b in range(2)],
        "phase1Start": {"topBounds": h1["bodies"][2]["bounds"], "lowerBounds": [h1["bodies"][b]["bounds"] for b in range(2)]},
        "firstCrossContactFrame": contact[0]["frame"] if contact else None,
        "crossContactFrames": len(contact),
        "topBallTouchesGroundFrames": [top_ground[0], top_ground[-1], len(top_ground)] if top_ground else None,
        "lowerCentroidSpacing": [{"frame": f["frame"], "t": round(f["timeSeconds"], 3), "dx": dist(f), "topY": f["bodies"][2]["centroid"][1],
                                  "velocities": [b["centroidVelocity"] for b in f["bodies"]]}
                                 for f in drop if (f["frame"] - drop[0]["frame"]) % 30 == 0 or f is drop[-1]],
        "end": [rest(drop[-1], h1, b) for b in range(3)],
        "peakDeformationRMS": [max(f["bodies"][b]["rigidRemovedDeformationMeters"] for f in drop) for b in range(3)],
    })
    return out


REST_RMS = 5e-3  # m/s, boundary velocity RMS
REST_FORCE = 0.01  # |ground reaction / weight - 1|
REST_SPIN_FLOOR = 1e-3  # rad/s


def rest_verdict(frames, header):
    """Rest at the end of a drop run: the level test (boundary velocity RMS below REST_RMS over the last 0.25 s and the
    ground reaction within REST_FORCE of the weight) and a trend test (neither the RMS nor |spin| over the last 0.25 s
    exceeds its maximum over [T-1, T-0.75], so a slow topple that is still growing fails; values below a tenth of
    REST_RMS or below REST_SPIN_FLOOR are not compared, their changes are rounding or frictionless drift). A rocking
    whose period is comparable to the window can pass both near a zero crossing of the spin; only a longer run settles
    that."""
    t = frames[-1]["timeSeconds"]
    spin = lambda a, b: max((abs(f["bodies"][0]["spinAngularVelocity"]) for f in frames if a < f["timeSeconds"] <= b + 1e-9), default=None)
    last, early = window_rms(frames, 0, t - 0.25, t), window_rms(frames, 0, t - 1.0, t - 0.75)
    force = rest(frames[-1], header, 0)["groundForceOverWeight"]
    level = last < REST_RMS and abs(force - 1.0) <= REST_FORCE
    growing = (last > early and last > 0.1 * REST_RMS) or (spin(t - 0.25, t) > spin(t - 1.0, t - 0.75) and spin(t - 0.25, t) > REST_SPIN_FLOOR)
    return {"level": level, "growing": growing, "rest": level and not growing,
            "rmsLast0p25sMax": last, "rmsWindow1to0p75sBeforeEndMax": early,
            "spinLast0p25sMax": spin(t - 0.25, t), "spinWindow1to0p75sBeforeEndMax": spin(t - 1.0, t - 0.75)}


def drop(shape, state, prefix="drop"):
    data = load(f"{prefix}-{shape}-{state}")
    if data is None:
        return None
    headers, frames, failure = data
    header = headers[0]
    out = common(headers, frames, failure)
    touch = next((f["frame"] for f in frames if f["maxGroundRowsDuringSolve"] > 0), None)
    end = frames[-1]
    out.update({
        "weightToInertia": header["bodies"][0]["weightToInertiaRatio"],
        "fill": header["bodies"][0]["fill"],
        "firstGroundContactFrame": touch,
        "end": rest(end, header, 0),
        "endBoundaryVelocityRMSLast0p25sMax": window_rms(frames, 0, frames[-1]["timeSeconds"] - 0.25, frames[-1]["timeSeconds"]),
        "endResidualSpeedRMSLast0p25sMax": window_rms(frames, 0, frames[-1]["timeSeconds"] - 0.25, frames[-1]["timeSeconds"], "residualSpeedRMS"),
        "peakRigidRemovedDisplacementMeters": max(f["bodies"][0]["maxRigidRemovedDisplacementMeters"] for f in frames),
        "restVerdict": rest_verdict(frames, header),
    })
    if prefix == "drop10s":
        # Rest from frame f on: boundary velocity RMS below REST_RMS in every later frame; spin extremes per second.
        lasting = next((f["frame"] for i, f in enumerate(frames) if all(g["bodies"][0]["boundaryVelocityRMS"] < REST_RMS for g in frames[i:])), None)
        out["restLastingFromFrame"] = lasting
        out["spinAbsMaxPerSecond"] = [max(abs(f["bodies"][0]["spinAngularVelocity"]) for f in frames if k < f["timeSeconds"] <= k + 1 + 1e-9) for k in range(int(round(frames[-1]["timeSeconds"])))]
        out["rmsMaxPerSecond"] = [max(f["bodies"][0]["boundaryVelocityRMS"] for f in frames if k < f["timeSeconds"] <= k + 1 + 1e-9) for k in range(int(round(frames[-1]["timeSeconds"])))]
        # The first 240 frames must equal the 2 s run value for value (CPU fields aside).
        short = load(f"drop-{shape}-{state}")
        skip = {"cpuSeconds", "ledgerCPUSeconds", "newtonCPUSeconds", "segmentCPUSeconds"}
        strip = lambda f: {k: v for k, v in f.items() if k not in skip}
        out["first240FramesEqualTo2sRun"] = short is not None and len(short[1]) == 240 and all(strip(a) == strip(b) for a, b in zip(short[1], frames[:240]))
    return out


def push(shape):
    data = load(f"push-{shape}")
    if data is None:
        return None
    headers, frames, failure = data
    header = headers[0]
    out = common(headers, frames, failure)
    wall = [f["frame"] for f in frames if f["maxExternalRowsDuringSolve"] > 0]
    cross = [f["frame"] for f in frames if f["maxCrossRowsDuringSolve"] > 0]
    out.update({
        "wallContactFrames": [wall[0], wall[-1], len(wall)] if wall else None,
        "crossContactFrames": [cross[0], cross[-1], len(cross)] if cross else None,
        "peakRoundSpeed": max(math.hypot(*f["bodies"][1]["centroidVelocity"]) for f in frames),
        "peakShapeSpeed": max(math.hypot(*f["bodies"][0]["centroidVelocity"]) for f in frames),
        "end": [rest(frames[-1], header, b) for b in range(2)],
        "peakRigidRemovedDisplacementMeters": [max(f["bodies"][b]["maxRigidRemovedDisplacementMeters"] for f in frames) for b in range(2)],
        "cumulativeExternalWorkJ": frames[-1]["cumulativeExternalWorkJ"],
        "energyResidualEndJ": frames[-1]["energyResidualJ"],
    })
    return out


def cost(n):
    data = load(f"cost-{n}")
    if data is None:
        return None
    headers, frames, failure = data
    out = common(headers, frames, failure)
    cpu = [f["cpuSeconds"] for f in frames]
    solve = [f["cpuSeconds"] - f["ledgerCPUSeconds"] for f in frames]
    islands = [len(i) for f in frames for i in f["islands"]]
    dofs = [d for f in frames for s in f["islandDOFs"] for d in s]
    rows = [r for f in frames for s in f["islandLowRankRows"] for r in s]
    joint = [d for f in frames for s, isl in zip(f["islandDOFs"], f["islands"]) for d, g in zip(s, isl) if len(g) > 1]
    out.update({
        "bodies": n,
        "cpuPerFrameMedian": percentile(cpu, 0.5),
        "cpuPerFrameP99": percentile(cpu, 0.99),
        "cpuPerFrameMax": max(cpu),
        "cpuPerFrameWithoutLedger": {"median": percentile(solve, 0.5), "p99": percentile(solve, 0.99), "max": max(solve)},
        "islandsPerSubstep": {"min": min(islands), "max": max(islands), "median": percentile(islands, 0.5)},
        "islandDOFsMax": max(dofs),
        "jointIslandDOFsMax": max(joint) if joint else None,
        "jointIslandSubsteps": sum(1 for f in frames for isl in f["islands"] for g in isl if len(g) > 1),
        "lowRankRowsPerIsland": {"median": percentile(rows, 0.5), "max": max(rows)},
        "lowRankRowsPerSubstepTotalMax": max(sum(s) for f in frames for s in f["islandLowRankRows"]),
        "outerIterationsMax": max(max(f["outerIterations"]) for f in frames),
        "end": [rest(frames[-1], headers[0], b) for b in range(n)],
    })
    return out


def rebound(tau, k):
    data = load(f"rebound-{tau}-{k}")
    if data is None:
        return None
    headers, frames, failure = data
    header = headers[0]
    out = common(headers, frames, failure)
    contact = [f for f in frames if f["maxCrossRowsDuringSolve"] > 0 or f["crossRows"] > 0]
    first, last = contact[0]["frame"], contact[-1]["frame"]
    # Relative centroid velocity of B minus A along x in the frame before the first contact (initially -1 m/s).
    before = next((f for f in frames if f["frame"] == first - 1), None)
    v_before = -1.0 if before is None else before["bodies"][1]["centroidVelocity"][0] - before["bodies"][0]["centroidVelocity"][0]
    end = frames[-1]
    v_after = end["bodies"][1]["centroidVelocity"][0] - end["bodies"][0]["centroidVelocity"][0]
    ke0 = sum(0.5 * b["inertialMassKg"] * 0.5 ** 2 for b in header["bodies"])
    ke = sum(b["kineticEnergyJ"] for b in end["bodies"])
    trans = sum(b["translationalKineticEnergyJ"] for b in end["bodies"])
    spin = sum(b["spinKineticEnergyJ"] for b in end["bodies"])
    post = [f for f in frames if f["frame"] > last]
    out.update({
        "tau": tau, "substeps": k, "h": DT / k,
        "firstContactFrame": first, "lastContactFrame": last, "framesRun": end["frame"],
        "restitution": -v_after / v_before,
        "initialKineticEnergyJ": ke0,
        "end": {
            "kineticEnergyJ": ke, "translationalJ": trans, "spinJ": spin, "internalKineticJ": ke - trans - spin,
            "storedEnergyJ": end["storedEnergyJ"], "spinAngularVelocity": [b["spinAngularVelocity"] for b in end["bodies"]],
            "shareOfInitial": {"translational": trans / ke0, "spin": spin / ke0, "internalKinetic": (ke - trans - spin) / ke0,
                               "stored": end["storedEnergyJ"] / ke0, "lost": 1.0 - (ke + end["storedEnergyJ"]) / ke0},
            "shareOfPostKinetic": {"translational": trans / ke, "spin": spin / ke},
        },
        "postSeparationMeanInternalPlusStoredJ": sum(sum(b["kineticEnergyJ"] - b["translationalKineticEnergyJ"] - b["spinKineticEnergyJ"] for b in f["bodies"]) + f["storedEnergyJ"] for f in post) / len(post) if post else None,
        "cumulativeMaterialJ": end["cumulativeMaterialDissipationJ"],
        "numericalDissipationJ": -end["energyResidualJ"],
        "peakRigidRemovedDisplacementMeters": max(b["maxRigidRemovedDisplacementMeters"] for f in frames for b in f["bodies"]),
    })
    return out


def extrapolate(points):
    """points: [(h, value)] with h halving -> first-order Richardson on the two finest, the observed order
    p = log2((v4 - v8)/(v8 - v16)) from the three finest (and from the three coarsest) and Richardson with that p."""
    pts = sorted(points)
    (h1, v1), (h2, v2), (h3, v3) = pts[0], pts[1], pts[2]
    richardson = v1 + (v1 - v2) * h1 / (h2 - h1)
    order = lambda a, b, c: math.log((c - b) / (b - a), 2) if (c - b) * (b - a) > 0 else None
    p = order(v1, v2, v3)
    out = {"richardsonFirstOrderTwoFinest": richardson, "observedOrderThreeFinest": p,
           "richardsonObservedOrder": v1 + (v1 - v2) / (2 ** p - 1) if p else None}
    if len(pts) > 3:
        out["observedOrderThreeCoarsest"] = order(v2, v3, pts[3][1])
    return out


def closure(tau, runs):
    """h -> 0 by the energy identity: at the limit numerical dissipation vanishes (a consistent integrator), so the
    shares satisfy translational + spin + material = 1 (internal and stored energy are below 3e-5 of KE0). Spin and, for
    tau > 0, translational shares are extrapolated with their observed order; the remaining share closes the identity
    (translational at tau = 0, material at tau > 0), and e = sqrt(translational share) (e^2 equals the translational share
    in every run: equal masses, symmetric collision)."""
    valid = [(r["h"], r) for r in runs.values() if r]
    spin = extrapolate([(h, r["end"]["shareOfInitial"]["spin"]) for h, r in valid])
    trans = extrapolate([(h, r["end"]["shareOfInitial"]["translational"]) for h, r in valid])
    spin_limits = [spin["richardsonFirstOrderTwoFinest"], spin["richardsonObservedOrder"]]
    if float(tau) == 0.0:
        trans_limits = [1.0 - v for v in spin_limits]
        material_limits = [0.0, 0.0]
    else:
        trans_limits = [trans["richardsonFirstOrderTwoFinest"], trans["richardsonObservedOrder"]]
        material_limits = [1.0 - a - b for a, b in zip(trans_limits, spin_limits)]
    return {"spinShare": spin_limits, "translationalShare": trans_limits, "materialShare": material_limits,
            "numericalShare": [0.0, 0.0], "restitution": [math.sqrt(v) for v in trans_limits],
            "maxRestitutionSquaredMinusTranslationalShare": max(abs(r["restitution"] ** 2 - r["end"]["shareOfInitial"]["translational"]) for _, r in valid)}


summary = {"squeeze": squeeze("squeeze"), "squeezeHold0": squeeze("squeeze-hold0"), "squeeze30mm": squeeze("squeeze-30mm"), "stack": stack(),
           "drop": {f"{s}-{t}": drop(s, t) for s in SHAPES for t in STATES},
           "drop10s": {k: v for k, v in ((f"{s}-{t}", drop(s, t, "drop10s")) for s in SHAPES for t in STATES) if v},
           "push": {s: push(s) for s in SHAPES},
           "cost": {str(n): cost(n) for n in [1, 2, 3, 5]},
           "rebound": {}}
for tau in ["0", "0.04"]:
    runs = {str(k): rebound(tau, k) for k in [2, 4, 8, 16]}
    summary["rebound"][tau] = runs
    valid = [(r["h"], r) for r in runs.values() if r]
    if len(valid) >= 3:
        summary["rebound"][tau + "-extrapolation"] = {
            key: extrapolate([(h, fn(r)) for h, r in valid]) for key, fn in {
                "restitution": lambda r: r["restitution"],
                "lostShare": lambda r: r["end"]["shareOfInitial"]["lost"],
                "numericalShare": lambda r: r["numericalDissipationJ"] / r["initialKineticEnergyJ"],
                "materialShare": lambda r: r["cumulativeMaterialJ"] / r["initialKineticEnergyJ"],
                "spinShareOfPostKinetic": lambda r: r["end"]["shareOfPostKinetic"]["spin"],
                "translationalShareOfInitial": lambda r: r["end"]["shareOfInitial"]["translational"],
                "spinShareOfInitial": lambda r: r["end"]["shareOfInitial"]["spin"],
            }.items()
        }
        summary["rebound"][tau + "-closure"] = closure(tau, runs)
        summary["rebound"][tau + "-maxInternalPlusStoredShare"] = max(r["end"]["shareOfInitial"]["internalKinetic"] + r["end"]["shareOfInitial"]["stored"] for _, r in valid)
(HERE / "multi-asset-summary.json").write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n")

brief = ["completed", "stopReasonCounts", "splitsTotal", "splitCauses", "polylineCertifiedPieces", "peakSelfCrossings", "peakCrossBodyCrossings",
         "peakWallCrossings", "peakInvertedTriangles", "minimumGroundGapMeters", "minimumExternalGapMeters", "minimumCrossGapInContactMeters",
         "maxSelfRows", "cpuSecondsTotal", "cpuSecondsPerFrameMax"]
for key in ["squeeze", "squeezeHold0", "squeeze30mm", "stack"]:
    if summary[key]:
        print(key, {k: summary[key][k] for k in brief})
for group in ["drop", "drop10s", "push", "cost"]:
    for name, s in summary[group].items():
        if s:
            print(group, name, {k: s[k] for k in brief})
for tau in ["0", "0.04"]:
    for k, r in summary["rebound"][tau].items():
        if r:
            print("rebound", tau, k, {"e": r["restitution"], "shares": r["end"]["shareOfInitial"], "post": r["end"]["shareOfPostKinetic"], "cpu": r["cpuSecondsTotal"]})
    if tau + "-extrapolation" in summary["rebound"]:
        print("extrapolation", tau, summary["rebound"][tau + "-extrapolation"])
        print("closure", tau, summary["rebound"][tau + "-closure"])
for group in ["drop", "drop10s"]:
    for name, s in summary[group].items():
        if s:
            print(group, name, "rest", s["restVerdict"], {k: s[k] for k in ["restLastingFromFrame", "first240FramesEqualTo2sRun", "spinAbsMaxPerSecond", "rmsMaxPerSecond"] if k in s})
