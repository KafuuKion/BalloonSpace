#!/usr/bin/env python3
"""Summarize the raw HD7/HD8 dead-zone calibration logs as TSV."""

from pathlib import Path
import re

root = Path(__file__).resolve().parent
print("speed_m_per_s\tpassed\tdisc20_h95_s\tdisc50_h95_s\tdisc80_h95_s\tround_h95_s\tround_apex_mm\tround_end_x_m\tround_end_y_m")
for path in sorted(root.glob("deadzone-*-HD7-HD8.log")):
    raw = path.read_text()
    speed = path.name.removeprefix("deadzone-").removesuffix("-HD7-HD8.log")
    result = re.search(r"RESULT passed=(\d+) failed=(\d+) total=(\d+)", raw)
    hd7 = next((line for line in raw.splitlines() if line.startswith("HD7 ")), "")
    disc = []
    for slider in (20, 50, 80):
        match = re.search(rf"\bs{slider} q=.*?\bhold:.*?\bheight95=([0-9.]+)s", hd7)
        disc.append(match.group(1) if match else "")
    hd8 = next((line for line in raw.splitlines() if line.startswith("HD8 ")), "")
    round_match = re.search(r"apexRise=([-0-9.]+)mm endCentroid=\(([-0-9.]+),([-0-9.]+)\).*?height95=([0-9.]+)s", hd8)
    round_data = [round_match.group(i) for i in (4, 1, 2, 3)] if round_match else ["", "", "", ""]
    print("\t".join([speed, "yes" if result and result.group(2) == "0" else "no", *disc, *round_data]))
