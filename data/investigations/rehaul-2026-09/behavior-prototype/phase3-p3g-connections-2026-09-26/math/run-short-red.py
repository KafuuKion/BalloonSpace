#!/usr/bin/env python3
"""Compile isolated P3-G mutations and require their designated short gates to fail."""

from pathlib import Path
import difflib
import os
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
SOURCE = ROOT / "World.swift"
SWIFT_FILES = [
    "Kernel.swift", "PortableSparseCholesky.swift", "P3ContactMath.swift", "P3GasMediumMath.swift",
    "P3RetreatController.swift", "WorldGas.swift", "World.swift", "WorldTests.swift",
    "probe/AssetAdapter.swift", "probe/Metrics.swift",
    "candidate-local-inflation/CandidateLocalInflationAdapter.swift",
    "candidate-shared-inflation-reference/SharedInflationAdapter.swift",
]
MUTATIONS = [
    (
        "RG5-short", "GCS3", "FAIL GCS3 exact bind with ground contact",
        "            node.joined = true\n            completeBindTree(&node, at: time, positions: x0)",
        "            node.joined = false // Mutation: leave the approach penalty active instead of installing the exact join.\n",
    ),
    (
        "RGA-rollback", "GCS4", "FAIL GCS4 failed binding piece is atomic",
        "        guard solution.stopReason.isSuccess else {\n",
        "        guard solution.stopReason.isSuccess else {\n            self = trial // Mutation: leak the failed trial's binding transition.\n",
    ),
]


def main() -> int:
    original = SOURCE.read_text()
    with tempfile.TemporaryDirectory(prefix="balloon-p3g-red-") as scratch_name:
        scratch = Path(scratch_name)
        for name, gate, expected, old, new in MUTATIONS:
            if original.count(old) != 1:
                raise RuntimeError(f"{name}: source anchor count is {original.count(old)}, expected one")
            mutated = original.replace(old, new, 1)
            diff = "".join(difflib.unified_diff(original.splitlines(True), mutated.splitlines(True),
                                                fromfile="a/World.swift", tofile="b/World.swift"))
            (HERE / f"red-{name}.diff").write_text(diff)
            replacement = scratch / f"World-{name}.swift"
            replacement.write_text(mutated)
            executable = scratch / f"world-{name}"
            sources = [str(replacement if relative == "World.swift" else ROOT / relative) for relative in SWIFT_FILES]
            build = subprocess.run(["swiftc", "-swift-version", "6", "-Onone", "-warnings-as-errors",
                                    "-module-cache-path", str(scratch / "module-cache"), "-framework", "Accelerate",
                                    *sources, "-o", str(executable)], capture_output=True, text=True)
            if build.returncode:
                sys.stderr.write(build.stdout + build.stderr)
                raise RuntimeError(f"{name}: mutated source did not compile")
            environment = dict(os.environ, WORLD_TESTS_ONLY=gate)
            result = subprocess.run([str(executable)], cwd=ROOT, env=environment, capture_output=True, text=True)
            output = result.stdout + result.stderr
            if result.returncode == 0 or expected not in output:
                sys.stderr.write(output)
                raise RuntimeError(f"{name}: designated gate did not detect the mutation")
            failure = next(line for line in output.splitlines() if line.startswith(expected))
            print(f"{name}: {failure}; exit={result.returncode}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
