import csv
import json
import re
import sys
from pathlib import Path

run = Path(sys.argv[1])
summary = Path(sys.argv[2])
summary.mkdir(parents=True, exist_ok=True)
value = r"[-+]?\d+(?:\.\d+)?"
withdrawal = re.compile(
    rf"(?P<shape>\S+) top: appear max (?P<loading_mm>{value}) mm \(shape {value}\); "
    rf"pressed centroid (?P<pressed_centroid_mm>{value}) mm; gone max (?P<peak_mm>{value}) mm "
    rf"\(shape (?P<peak_shape_only_mm>{value})\) at frame (?P<peak_frame>\d+), "
    rf"frame 0 (?P<first_frame_mm>{value}) mm, frames >5 mm (?P<frames_over_5_mm>\d+); "
    rf"rise above rest (?P<rise_above_rest_mm>{value}) mm \(above pressed (?P<rise_above_pressed_mm>{value})\); "
    r"settled after (?P<settled_frame_count>\d+) frames"
)
trace = re.compile(
    rf"trace (?P<case>\S+) f(?P<sample>\d+) (?P<phase>\S+) (?P<accepted>\S+) layer (?P<layer>\S+) "
    rf"(?P<reason>.*?) cov (?P<coverage>{value}) all (?P<all_overlap>{value}) blk (?P<blocker_overlap>{value}) "
    rf"entry (?P<entry_seconds>{value}) c \((?P<cx_m>{value}), (?P<cy_m>{value})\) jerk (?P<jerk_mm>{value}) "
    rf"inside (?P<vertices_in_window>\d+) depth (?P<window_depth_mm>{value}) cut (?P<cut>{value}) "
    rf"area (?P<area_ratio>{value}) selfX (?P<edge_crossings>\d+)"
)


def write_csv(name, fields, rows):
    with (summary / name).open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)


ordinary = []
for path in sorted(run.glob("ordinary-*.log")):
    result = withdrawal.search(path.read_text())
    if not result:
        continue
    _, shape, motion, mode = path.stem.split("-")
    ordinary.append({
        **result.groupdict(),
        "nominal_press_mm": 55 if shape == "bunny" else 75,
        "withdrawal": motion,
        "window_speed_mps": {"fast": 1.5, "slow": 0.1, "gone": ""}[motion],
        "mode": mode,
    })
ordinary_fields = ["shape", "nominal_press_mm", "withdrawal", "window_speed_mps", "mode"]
ordinary_fields += [key for key in withdrawal.groupindex if key != "shape"]
write_csv("ordinary-withdrawal.csv", ordinary_fields, ordinary)

cases = []
returns = []
timeline = []
case_fields = release_fields = None
for path in sorted(run.glob("cross-*.log")):
    _, motion, version = path.stem.split("-")
    lines = path.read_text().splitlines()
    header = {line[0]: next(csv.reader([line]))[1:] for line in lines if line.startswith(("C,family,", "R,family,"))}
    for prefix, rows in (("C", cases), ("R", returns)):
        records = [next(csv.reader([line]))[1:] for line in lines if line.startswith(prefix + ",") and not line.startswith(prefix + ",family,")]
        if prefix in header:
            rows.extend({"binary": version, **dict(zip(header[prefix], row))} for row in records)
    case_fields = header.get("C", case_fields)
    release_fields = header.get("R", release_fields)
    frames = [match.groupdict() for line in lines if (match := trace.match(line))]
    transitions = {}
    for field in ("moving", "leave", "after"):
        at = next((int(frame["sample"]) for frame in frames if frame["phase"] == field), None)
        if at is not None:
            transitions[field] = at
    for previous, frame in zip(frames, frames[1:]):
        if frame["layer"] != previous["layer"]:
            kind = "return" if frame["layer"] == "normal" else "retreat"
            transitions.setdefault(kind, int(frame["sample"]))
    return_frame = transitions.get("return")
    if return_frame is not None:
        last_contact = max((int(f["sample"]) for f in frames if int(f["sample"]) >= return_frame
                            and int(f["vertices_in_window"]) > 0), default=return_frame - 1)
        if last_contact < int(frames[-1]["sample"]):
            transitions["clear"] = last_contact + 1
    if frames:
        transitions["end"] = int(frames[-1]["sample"])
    for frame in frames:
        sample = int(frame["sample"])
        marks = [f"{name}{sample-at:+d}" for name, at in transitions.items()
                 if sample-at in {-2, -1, 0, 1, 2, 3, 4, 5, 10, 15, 20, 30}]
        if marks:
            timeline.append({"binary": version, "event": ", ".join(marks), **frame})

if case_fields is not None:
    write_csv("cross-layer-cases.csv", ["binary", *case_fields], cases)
if release_fields is not None:
    write_csv("cross-layer-returns.csv", ["binary", *release_fields], returns)
write_csv("cross-layer-timeline.csv", ["binary", "event", *trace.groupindex], timeline)
print(json.dumps({"ordinary_rows":len(ordinary), "cases":cases, "returns":returns, "timeline_rows":len(timeline)}, ensure_ascii=False))
