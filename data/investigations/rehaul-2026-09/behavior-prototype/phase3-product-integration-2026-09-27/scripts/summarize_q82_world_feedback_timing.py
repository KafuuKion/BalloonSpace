#!/usr/bin/env python3
"""Read a Q82 short-test log and summarize instrumented gradient substages."""

import re
import statistics
import sys
from pathlib import Path


log_path = Path(sys.argv[1])
text = log_path.read_text()
start = text.index("Q82_FIRST_CHARGE_FEEDBACK n0=")
end = text.index("Q82_FEEDBACK_TIMING baselineCPU=", start)
window = text[start:end]

print(f"log={log_path}")
print("scope=between material-pressure summary and Q82_FEEDBACK_TIMING; stage times are wall seconds")
for stage in ("triangle_root", "set_local_triangle_fills", "energy_evaluation"):
    values = [float(value) for value in re.findall(
        rf"Q82_FILL_TIMING stage={stage} seconds=([0-9.eE+-]+)", window
    )]
    total = sum(values)
    mean = statistics.mean(values) if values else 0.0
    print(f"{stage} count={len(values)} total_wall_seconds={total:.6f} mean_wall_seconds={mean:.6f}")

match = re.search(r"Q82_FEEDBACK_TIMING baselineCPU=([0-9.eE+-]+) gradientCPU=([0-9.eE+-]+) graphCPU=([0-9.eE+-]+)", text)
if match:
    baseline, gradient, graph = map(float, match.groups())
    print(f"existing_cpu_timing baselineCPU={baseline:.6f} gradientCPU={gradient:.6f} graphCPU={graph:.6f}")
