#!/usr/bin/env python3
"""Summaries of the P3-A dynamic runs (results-*.ndjson in this folder) into friction-summary.json.

Definitions (all from the per-frame records written by FrictionMain.swift):
- static (phase 2 D10 rule): last 0.25 s max boundary-velocity RMS < 5e-3 m/s, last-frame ground force within 0.99-1.01 of
  the weight M r g, and the last 0.25 s max of the boundary RMS and of |spin| not above their max in [T-1, T-0.75] s
  (values below 5e-4 m/s and 1e-3 rad/s are not compared).
- contact slip of a body on the ground or on the window: horizontal velocity of its lowest boundary point minus the
  support's velocity; rolling residual: v_cm,x + omega (y_cm - y_lowest) minus the support velocity.
"""
import json
import math
import os
import statistics
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
G = 9.80665
H0 = 1e-5


def load(run):
    path = os.path.join(HERE, "results-%s.ndjson" % run)
    if not os.path.exists(path):
        return None, None
    lines = [json.loads(line) for line in open(path)]
    return lines[0], lines[1:]


def windows(records, seconds, width=0.25):
    """Max over each 0.25 s window of f(record), windows ending at multiples of width."""
    out = []
    per = int(round(width * 120))
    for start in range(0, len(records) - per + 1, per):
        out.append(records[start:start + per])
    return out


def static_at(header, records, t_end, body=0):
    frames = [r for r in records if r["timeSeconds"] <= t_end + 1e-9]
    if len(frames) < 120 or records[-1]["timeSeconds"] < t_end - 1e-9:
        return None
    last = [r for r in frames if r["timeSeconds"] > t_end - 0.25 + 1e-9]
    early = [r for r in frames if t_end - 1.0 + 1e-9 < r["timeSeconds"] <= t_end - 0.75 + 1e-9]
    b = header["bodies"][body]
    weight = b["inertialMassKg"] * b["weightToInertiaRatio"] * G
    rms_last = max(r["bodies"][body]["boundaryVelocityRMS"] for r in last)
    rms_early = max(r["bodies"][body]["boundaryVelocityRMS"] for r in early)
    spin_last = max(abs(r["bodies"][body]["spinAngularVelocity"]) for r in last)
    spin_early = max(abs(r["bodies"][body]["spinAngularVelocity"]) for r in early)
    force = frames[-1]["bodies"][body]["groundForceNewton"] / weight
    trend = (rms_last <= rms_early or rms_last < 5e-4) and (spin_last <= spin_early or spin_last < 1e-3)
    return {
        "time": t_end, "lastWindowRMS": rms_last, "earlyWindowRMS": rms_early, "lastWindowSpin": spin_last,
        "earlyWindowSpin": spin_early, "groundForceOverWeight": force, "lastFrameRMS": frames[-1]["bodies"][body]["boundaryVelocityRMS"],
        "lastFrameSpin": frames[-1]["bodies"][body]["spinAngularVelocity"],
        "static": rms_last < 5e-3 and 0.99 <= force <= 1.01 and trend,
    }


def common(header, records):
    stops = [s for r in records for s in r["substepStopReasons"]]
    return {
        "task": header["taskID"], "commit": header["sourceCommit"], "startedAt": header["startedAt"],
        "frames": len(records), "lastTime": records[-1]["timeSeconds"] if records else 0.0,
        "converged": stops.count("converged"), "completed": stops.count("completed"),
        "splits": sum(r["splits"] for r in records), "splitCauses": sorted({c for r in records for c in r["splitCauses"]}),
        "selfCrossings": max(max(b["strictSelfCrossings"] for b in r["bodies"]) for r in records),
        "invertedTriangles": max(max(b["invertedTriangles"] for b in r["bodies"]) for r in records),
        "minimumTriangleAreaRatio": min(min(b["minimumTriangleAreaRatio"] for b in r["bodies"]) for r in records),
        "crossBodyCrossings": max(r["crossBodyCrossings"] for r in records),
        "wallCrossings": max(r["wallCrossings"] for r in records),
        "minimumPieceFrictionDissipation": min(r["minimumPieceFrictionDissipationJ"] for r in records),
        "cumulativeFrictionDissipation": records[-1]["cumulativeFrictionDissipationJ"],
        "cumulativeMaterialDissipation": records[-1]["cumulativeMaterialDissipationJ"],
        "energyResidual": records[-1]["energyResidualJ"],
        # frictionInputWork (work of the moving window or polyline through friction) exists in the records from the review fix
        # on; the residual of such a record subtracts it. Records of c88cc86 have no such field (None here).
        "cumulativeFrictionInputWork": records[-1].get("cumulativeFrictionInputWorkJ"),
        "maxFrictionRows": max(r["maxFrictionRowsDuringSolve"] for r in records),
        "maxFrictionFrames": max(max(r["frictionFrames"] or [0]) for r in records),
        "minCrossGap": min([r.get("minimumSubstepCrossGapMeters") for r in records if r.get("minimumSubstepCrossGapMeters") is not None] or [None], key=lambda v: v if v is not None else math.inf),
        "minGroundGap": min([r.get("minimumSubstepGroundGapMeters") for r in records if r.get("minimumSubstepGroundGapMeters") is not None] or [None], key=lambda v: v if v is not None else math.inf),
        "minExternalGap": min([r.get("minimumSubstepExternalGapMeters") for r in records if r.get("minimumSubstepExternalGapMeters") is not None] or [None], key=lambda v: v if v is not None else math.inf),
        "cpuMedian": statistics.median(r["cpuSeconds"] for r in records), "cpuMax": max(r["cpuSeconds"] for r in records),
        "cpuTotal": sum(r["cpuSeconds"] for r in records),
        "outerPerPiece": sum(sum(r["outerIterations"]) for r in records) / sum(len(r["outerIterations"]) for r in records),
        "failed": os.path.exists(os.path.join(HERE, "failure-%s.json" % header.get("run", ""))),
    }


def carry(run):
    header, records = load(run)
    if header is None:
        return None
    b0 = header["bodies"][0]
    mass = b0["inertialMassKg"]
    out = common(header, records)
    rows = []
    previous = 0.0
    for r in records:
        b = r["bodies"][0]
        t = r["timeSeconds"] - 0.5
        radius = b["centroid"][1] - b["lowestPoint"][1]
        # window velocity over the frame just advanced (offset difference; the record's instantaneous value is 0 at the end)
        v_support = (r["externalOffset"][0] - previous) / (1.0 / 120.0)
        previous = r["externalOffset"][0]
        rows.append({
            "t": t, "vcm": b["centroidVelocity"][0], "slip": b["lowestPointVelocity"][0] - v_support,
            "rolling": b["centroidVelocity"][0] + b["spinAngularVelocity"] * radius - v_support,
            "expected": 0.2 / (1.0 + mass * radius * radius / b["inertiaMomentKgM2"]), "radius": radius,
            "inertia": b["inertiaMomentKgM2"], "support": v_support,
        })
    after = [x for x in rows if x["t"] >= 0.3 - 1e-9]
    at03 = min(after, key=lambda x: abs(x["t"] - 0.3))
    means = []
    for k in range(int(0.3 * 120), len(rows) - 30, 30):
        seg = [x["vcm"] for x in rows if 0.3 - 1e-9 <= x["t"] and k <= rows.index(x) < k + 30]
    # 0.25 s window means of v_cm from t = 0.3 s
    start = next(i for i, x in enumerate(rows) if x["t"] >= 0.3 - 1e-9)
    for i in range(start, len(rows) - 29, 30):
        means.append(sum(x["vcm"] for x in rows[i:i + 30]) / 30.0)
    out.update({
        "maxSlipAfter0.3s": max(abs(x["slip"]) for x in after), "maxRollingResidualAfter0.3s": max(abs(x["rolling"]) for x in after),
        "vcmAt0.3s": at03["vcm"], "expectedAt0.3s": at03["expected"], "vcmRelativeToExpected": at03["vcm"] / at03["expected"] - 1.0,
        "radiusAt0.3s": at03["radius"], "inertiaAt0.3s": at03["inertia"], "windowMeansFrom0.3s": means,
        "nonDecreasing": all(b >= a - 1e-4 for a, b in zip(means, means[1:])),
        "maxAbsVcmWhileMoving": max(abs(x["vcm"]) for x in rows if x["t"] > 0.0),
        "vcmBeforeStep": rows[int(0.5 * 120) - 1]["vcm"], "vcmEnd": rows[-1]["vcm"],
        "series": [[round(x["t"], 4), x["vcm"], x["slip"], x["rolling"]] for x in rows[::6]],
    })
    return out


def press(run):
    header, records = load(run)
    if header is None:
        return None
    out = common(header, records)
    rows = []
    for r in records:
        p = r["pairs"][0]
        a, b = r["bodies"]
        rows.append({
            "t": r["timeSeconds"], "gap": p["gapMeters"], "vt": p["relativeTangentialSpeed"], "spinA": a["spinAngularVelocity"],
            "spinB": b["spinAngularVelocity"], "grab": b.get("grabForce"), "vA": a["centroidVelocity"][0], "vB": b["centroidVelocity"][0],
            "deformA": a["maxRigidRemovedDisplacementMeters"], "deformB": b["maxRigidRemovedDisplacementMeters"],
            "xA": a["centroid"][0], "xB": b["centroid"][0],
        })
    drag = [x for x in rows if 0.5 < x["t"] <= 1.5 + 1e-9]
    contact = [x for x in drag if x["gap"] < 10 * H0]
    press_phase = [x for x in rows if 0.3 < x["t"] <= 0.5 + 1e-9]
    out.update({
        "pressNormalForce": statistics.mean(-x["grab"][1] for x in press_phase if x["grab"]) if press_phase else None,
        "contactFramesDuringDrag": len(contact), "dragFrames": len(drag),
        "meanAbsTangentialSlipInContact": statistics.mean(abs(x["vt"]) for x in contact) if contact else None,
        "maxAbsTangentialSlipInContact": max(abs(x["vt"]) for x in contact) if contact else None,
        "maxSpinA": max(abs(x["spinA"]) for x in drag), "maxSpinB": max(abs(x["spinB"]) for x in drag),
        "displacementA": rows[-1]["xA"] - rows[0]["xA"], "displacementB": rows[-1]["xB"] - rows[0]["xB"],
        "maxGrabTangential": max(abs(x["grab"][0]) for x in drag if x["grab"]),
        "maxDeformation": max(max(x["deformA"], x["deformB"]) for x in rows),
        "series": [[round(x["t"], 4), x["gap"], x["vt"], x["spinA"], x["spinB"], x["grab"], x["xA"], x["xB"]] for x in rows[::6]],
    })
    return out


def drop(run, t_list=(2.0, 3.0, 10.0)):
    header, records = load(run)
    if header is None:
        return None
    out = common(header, records)
    for t in t_list:
        s = static_at(header, records, t)
        if s:
            out["static%gs" % t] = s
    # rolling during the tipping: frames where the centroid moves horizontally faster than 5 mm/s on the ground
    rolling = []
    for r in records:
        b = r["bodies"][0]
        v = b["centroidVelocity"][0]
        if abs(v) > 5e-3 and b.get("minimumGroundGapMeters") is not None and b["minimumGroundGapMeters"] < H0:
            radius = b["centroid"][1] - b["lowestPoint"][1]
            rolling.append((r["timeSeconds"], v, b["lowestPointVelocity"][0], v + b["spinAngularVelocity"] * radius))
    if rolling:
        out["rollingFrames"] = len(rolling)
        out["medianRollingResidualOverVcm"] = statistics.median(abs(x[3]) / abs(x[1]) for x in rolling)
        out["medianContactOverVcm"] = statistics.median(abs(x[2]) / abs(x[1]) for x in rolling)
        out["maxAbsVcmOnGround"] = max(abs(x[1]) for x in rolling)
    out["finalBoundaryRMS"] = records[-1]["bodies"][0]["boundaryVelocityRMS"]
    out["finalSpin"] = records[-1]["bodies"][0]["spinAngularVelocity"]
    out["finalCentroidVelocity"] = records[-1]["bodies"][0]["centroidVelocity"]
    out["rmsPerSecond"] = [max(r["bodies"][0]["boundaryVelocityRMS"] for r in records[i:i + 120]) for i in range(0, len(records), 120)]
    out["spinPerSecond"] = [max(abs(r["bodies"][0]["spinAngularVelocity"]) for r in records[i:i + 120]) for i in range(0, len(records), 120)]
    return out


def push(run):
    header, records = load(run)
    if header is None:
        return None
    out = common(header, records)
    b0 = header["bodies"][0]
    contact = [r for r in records if r.get("minimumSubstepExternalGapMeters") is not None and r.get("minimumSubstepExternalGapMeters") < H0]
    rows = []
    for r in records:
        b = r["bodies"][0]
        radius = b["centroid"][1] - b["lowestPoint"][1]
        rows.append((r["timeSeconds"], b["centroidVelocity"][0], b["lowestPointVelocity"][0], b["spinAngularVelocity"], radius, r["externalOffset"][0]))
    moving = [x for x in rows if abs(x[1]) > 5e-3]
    out.update({
        "wallContactFrames": [contact[0]["frame"], contact[-1]["frame"], len(contact)] if contact else None,
        "maxVcm": max(x[1] for x in rows), "finalVcm": rows[-1][1], "finalSpin": rows[-1][3],
        "medianContactOverVcm": statistics.median(abs(x[2]) / abs(x[1]) for x in moving) if moving else None,
        "series": [[round(x[0], 4), x[1], x[2], x[3], x[5]] for x in rows[::6]],
    })
    for t in (3.0,):
        s = static_at(header, records, t)
        if s:
            out["static%gs" % t] = s
    return out


def squeeze(run):
    header, records = load(run)
    if header is None:
        return None
    out = common(header, records)
    release = 0.5 + float(header["parameters"].get("hold", "1.0"))
    out["releaseTime"] = release
    after = [r for r in records if r["timeSeconds"] > release + 1e-9]
    before = [r for r in records if r["timeSeconds"] <= release + 1e-9]
    out["lastFrame"] = records[-1]["frame"]
    out["gapAtRelease"] = before[-1]["pairs"][0]["gapMeters"] if before else None
    out["maxCrossRowsBeforeRelease"] = max(r["crossRows"] for r in before) if before else None
    out["spinAtRelease"] = [b["spinAngularVelocity"] for b in before[-1]["bodies"]] if before else None
    if after:
        gaps = [(r["timeSeconds"] - release, r["pairs"][0]["gapMeters"], r["pairs"][0]["relativeTangentialSpeed"], r["pairs"][0]["relativeNormalSpeed"]) for r in after]
        out["gapAfterRelease"] = [[round(t, 4), g, vt, vn] for t, g, vt, vn in gaps[::6]]
        out["gapAt0.042s"] = gaps[4][1] if len(gaps) > 4 else None
        g05 = [g for t, g, _, _ in gaps if t <= 0.5 + 1e-9]
        g1 = [x for x in gaps if abs(x[0] - 1.0) < 1e-6]
        out["gapAt0.5s"] = g05[-1] if g05 else None
        out["gapMonotoneFirst0.5s"] = all(b >= a - 1e-9 for a, b in zip(g05, g05[1:]))
        out["gapAt1s"] = g1[0][1] if g1 else None
        out["relativeSpeedAt1s"] = [g1[0][2], g1[0][3]] if g1 else None
    out["crossContactSeries"] = [[r["frame"], r["crossRows"], r["pairs"][0]["gapMeters"], r["pairs"][0]["relativeTangentialSpeed"],
                                  [b["spinAngularVelocity"] for b in r["bodies"]], [b["minimumTriangleAreaRatio"] for b in r["bodies"]],
                                  r["substepStopReasons"], r["splits"]] for r in records[::6]]
    return out


def ear(run):
    header, records = load(run)
    if header is None:
        return None
    out = common(header, records)
    release = 0.75 if header["mode"] == "ear" else 0.0
    rows = [(r["timeSeconds"], r.get("earVerticesInHull"), r.get("earDepthInHullMeters"), r["pairs"][0]["gapMeters"], r["pairs"][0]["relativeTangentialSpeed"], r["pairs"][0]["relativeNormalSpeed"]) for r in records]
    before = [x for x in rows if x[0] <= release + 1e-9]
    after = [x for x in rows if x[0] > release + 1e-9]
    out["maxEarVerticesInHull"] = max(x[1] for x in rows)
    out["maxEarDepthInHull"] = max(x[2] for x in rows)
    out["atRelease"] = before[-1][1:] if before else None
    if header["mode"] == "ear":
        exit_time = None
        for x in after:
            if x[1] == 0:
                exit_time = x[0] - release
                break
        out["earExitAfterRelease"] = exit_time
    else:
        # ear-throw has no release: the ear enters the hull on impact; exit is the first frame after the first in-hull
        # frame with no ear vertex in the hull.
        entered = next((i for i, x in enumerate(rows) if x[1] > 0), None)
        exit_index = next((i for i in range(entered, len(rows)) if rows[i][1] == 0), None) if entered is not None else None
        out["earFirstInHullTime"] = rows[entered][0] if entered is not None else None
        out["earExitTime"] = rows[exit_index][0] if exit_index is not None else None
        out["earFramesInHull"] = exit_index - entered if exit_index is not None else None
        out["earExitAfterFirstInHull"] = rows[exit_index][0] - rows[entered][0] if exit_index is not None else None
    within2 = [x for x in after if x[0] - release <= 2.0 + 1e-9]
    out["earInHullAt2s"] = within2[-1][1:3] if within2 else None
    out["gapAt2s"] = within2[-1][3] if within2 else None
    out["relativeSpeedAt2s"] = within2[-1][4:6] if within2 else None
    out["finalGap"] = rows[-1][3]
    out["series"] = [[round(x[0], 4), x[1], x[2], x[3], x[4], x[5]] for x in rows[::6]]
    return out


def rest(run):
    header, records = load(run)
    if header is None:
        return None
    out = common(header, records)
    per = []
    for w in windows(records, 2.0):
        per.append([max(r["bodies"][b]["boundaryVelocityRMS"] for r in w) for b in range(len(header["bodies"]))])
    out["rmsPerQuarterSecond"] = per
    out["monotone"] = [all(per[i + 1][b] <= per[i][b] for i in range(len(per) - 1)) for b in range(len(header["bodies"]))]
    out["finalWindowRMS"] = per[-1]
    # stick-slip or rocking: sign changes of the centroid x velocity in the last second with |v| > 1e-5 m/s
    last = records[-120:]
    changes = []
    for b in range(len(header["bodies"])):
        v = [r["bodies"][b]["centroidVelocity"][0] for r in last if abs(r["bodies"][b]["centroidVelocity"][0]) > 1e-5]
        changes.append(sum(1 for a, c in zip(v, v[1:]) if a * c < 0))
    out["signChangesLastSecond"] = changes
    out["finalCentroids"] = [r for r in [b["centroid"] for b in records[-1]["bodies"]]]
    out["initialCentroids"] = [h["initialCentroid"] for h in header["bodies"]]
    return out


def rebound(run):
    header, records = load(run)
    if header is None:
        return None
    out = common(header, records)
    masses = [b["inertialMassKg"] for b in header["bodies"]]
    ke0 = sum(0.5 * m * 0.25 for m in masses)
    last = records[-1]
    va, vb = last["bodies"][0]["centroidVelocity"][0], last["bodies"][1]["centroidVelocity"][0]
    trans = sum(b["translationalKineticEnergyJ"] for b in last["bodies"])
    spin = sum(b["spinKineticEnergyJ"] for b in last["bodies"])
    kinetic = sum(b["kineticEnergyJ"] for b in last["bodies"])
    out.update({
        "restitution": (vb - va) / 1.0, "translationShare": trans / ke0, "spinShare": spin / ke0,
        "internalShare": (kinetic - trans - spin) / ke0, "storedShare": (last["storedEnergyJ"] - header["initialStoredEnergyJ"]) / ke0,
        "materialShare": last["cumulativeMaterialDissipationJ"] / ke0, "frictionShare": last["cumulativeFrictionDissipationJ"] / ke0,
        "numericalShare": -last["energyResidualJ"] / ke0, "spinShareOfFinalKinetic": spin / (trans + spin),
        "finalSpins": [b["spinAngularVelocity"] for b in last["bodies"]], "ke0": ke0,
        "contactFrames": [r["frame"] for r in records if r["crossRows"] > 0 or r["maxFrictionRowsDuringSolve"] > 0][:1] + [r["frame"] for r in records if r["crossRows"] > 0][-1:],
    })
    return out


def main():
    summary = {}
    for run in ["carry-w60", "carry-w0"]:
        summary[run] = carry(run)
    for run in ["press-b0", "press-b60", "press-b80"]:
        summary[run] = press(run)
    for run in ["drop50-w60", "drop50-w0"]:
        summary[run] = drop(run)
    summary["push"] = push("push")
    for run in ["squeeze-b80w60", "squeeze-b100w100", "squeeze-rf5", "squeeze-hold0-b0w0", "squeeze-hold0-b80w60", "squeeze-hold0-b100w100", "squeeze-hold0-rf5",
                "rf5b-hold0-rf5", "rf5b-hold0-b80w60", "squeeze-b100w100-outer16", "squeeze-b100w100-outer64"]:
        summary[run] = squeeze(run)
    for run in ["ear-b80w60", "ear-b100w100", "ear-throw-b80w60", "ear-throw-b100w100"]:
        summary[run] = ear(run)
    for run in ["stack-rest", "pyramid-rest", "wall-rest"]:
        summary[run] = rest(run)
    for run in ["rebound-0.04-2", "rebound-0.04-8", "rebound-0.04-2-b0", "rebound-0.04-8-b0"]:
        summary[run] = rebound(run)
    for shape_state in ["round-deflated", "round-normal", "round-max", "treble-normal", "treble-max", "bunny-max", "heart-normal",
                        "heart-max", "rabbit-cookie-normal", "rabbit-cookie-max", "bunny-normal", "bunny-deflated"]:
        summary["drop10-" + shape_state] = drop("drop10-" + shape_state)
        summary["drop10f0-" + shape_state] = drop("drop10f0-" + shape_state)
    # Cost comparison: the same runs built with ../math/red-RA11.diff (slip tolerance left at 1e-7 m).
    for run in ["drop10-treble-max", "drop10-heart-max", "drop50-w60", "wall-rest", "carry-w60", "press-b80", "rebound-0.04-2", "squeeze-b100w100"]:
        header, records = load("ra11-" + run)
        summary["ra11-" + run] = common(header, records) if header is not None else None
    for run, value in summary.items():
        if value is not None:
            value["failed"] = os.path.exists(os.path.join(HERE, "failure-%s.json" % run))
    with open(os.path.join(HERE, "friction-summary.json"), "w") as f:
        json.dump(summary, f, indent=1, sort_keys=True)
    print("wrote friction-summary.json with", sum(v is not None for v in summary.values()), "runs")


if __name__ == "__main__":
    main()
