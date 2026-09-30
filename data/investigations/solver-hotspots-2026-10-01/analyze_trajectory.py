"""Recompute descriptive paired timings; these are not displayed App FPS."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import re
import statistics


def percentile(values, fraction):
    values = sorted(values)
    i = (len(values) - 1) * fraction
    lo = int(i)
    hi = min(lo + 1, len(values) - 1)
    return values[lo] + (values[hi] - values[lo]) * (i - lo)


def summary(rows):
    a = [r["baselineSeconds"] for r in rows]
    b = [r["optimizedSeconds"] for r in rows]
    def describe(values):
        return {"n": len(values), "total_s": sum(values), "median_ms": statistics.median(values) * 1000, "mean_ms": statistics.mean(values) * 1000, "p95_ms_linear_interpolation": percentile(values, .95) * 1000, "max_ms": max(values) * 1000}
    return {"baseline": describe(a), "optimized": describe(b), "optimized_over_baseline_total": sum(b) / sum(a), "median_paired_ratio": statistics.median(y / x for x, y in zip(a, b))}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("log", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    rows = []
    header = None
    text = args.log.read_text()
    logical = []
    reconstructed = []
    pending = None
    for number, line in enumerate(text.splitlines(), 1):
        if line.startswith("hotspot-timing,"):
            assert pending is None, "Missing timing continuation"
            if "Test Case " in line:
                prefix, message = line.split("Test Case ", 1)
                pending = prefix
                reconstructed.append({"start_line": number, "removed_xctest_lines": ["Test Case " + message]})
            else:
                logical.append(line)
        elif pending is not None:
            if line.startswith(("Test Case ", "Test Suite ", "\t Executed ")):
                reconstructed[-1]["removed_xctest_lines"].append(line)
            else:
                assert re.fullmatch(r"[0-9eE+.,-]+", line), "Unexpected timing continuation"
                logical.append(pending + line)
                reconstructed[-1].update(end_line=number, reconstructed_csv=pending + line)
                pending = None
    assert pending is None
    for line in logical:
        fields = next(csv.reader([line]))[1:]
        if fields[0] == "shape":
            header = fields
            continue
        assert header is not None
        r = dict(zip(header, fields, strict=True))
        for field in ["bodies", "frame", "baselineTrials", "optimizedTrials"]:
            r[field] = int(r[field])
        for field in ["baselineSeconds", "optimizedSeconds"]:
            r[field] = float(r[field])
            assert r[field] > 0
        assert r["baselineTrials"] == r["optimizedTrials"]
        assert r["order"] == ("AB" if r["frame"] % 2 == 0 else "BA")
        rows.append(r)
    cases = {}
    for shape, bodies in sorted(set((r["shape"], r["bodies"]) for r in rows)):
        selected = [r for r in rows if (r["shape"], r["bodies"]) == (shape, bodies)]
        assert [r["frame"] for r in selected] == list(range(len(selected)))
        portions = {"all": selected, "before_grab": [r for r in selected if r["frame"] < 24], "with_grab": [r for r in selected if r["frame"] >= 24], "AB": [r for r in selected if r["order"] == "AB"], "BA": [r for r in selected if r["order"] == "BA"]}
        cases[f"{shape}-{bodies}"] = {name: summary(part) for name, part in portions.items() if part}
    assert len(cases) == 2, "Expected both physical trajectory cases"
    result = {"log": str(args.log), "log_sha256": hashlib.sha256(args.log.read_bytes()).hexdigest(), "analyzer_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(), "rows": len(rows), "cases": cases, "reconstructed_stderr_interleavings": reconstructed, "trace_coverage_lines": [line for line in text.splitlines() if line.startswith("hotspot-reference")], "limitations": "Descriptive same-executable alternating AB/BA with symmetric trace-observer work inside World.step. No App presentation, optical FPS, power matching, or statistical causal guarantee. Confirm runner exit and source hashes separately."}
    args.output.write_text(json.dumps(result, indent=2))
    print(json.dumps({case: portions["all"] for case, portions in cases.items()}, indent=2))


if __name__ == "__main__":
    main()
