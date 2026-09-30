"""Read archived profile CSVs; boundary-only eligibility cannot prove whole-body sleep."""
import csv
import hashlib
import json
from pathlib import Path

directory = Path(__file__).resolve().parent
results = []
for path in sorted(directory.glob("profile-sleep-gas-fixed-1800-workers-*.csv")):
    raw = path.read_bytes()
    rows = list(csv.DictReader(raw.decode().splitlines()))
    runs = []
    start = None
    for index, row in enumerate(rows):
        if float(row["max_boundary_speed_m_s"]) <= 1e-4:
            if start is None:
                start = index
        elif start is not None:
            runs.append((index - start, start, index - 1))
            start = None
    if start is not None:
        runs.append((len(rows) - start, start, len(rows) - 1))
    results.append({"source": path.name, "sha256": hashlib.sha256(raw).hexdigest(),
                    "frames": len(rows), "threshold_m_s": 1e-4,
                    "longest_boundary_runs": [{"frames": count, "first_frame": first, "last_frame": last}
                                               for count, first, last in sorted(runs, reverse=True)[:6]]})
output = directory / "sleep-boundary-run-analysis.json"
output.write_text(json.dumps(results, indent=2) + "\n")
