#!/usr/bin/env python3
"""Extract exact baseline and working-tree dense SPD solvers for a small probe."""

from __future__ import annotations

import hashlib
import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[4]
OUT = pathlib.Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parent
OUT.mkdir(parents=True, exist_ok=True)
SOURCE_REL = pathlib.Path("Sources/BalloonWorld2/Kernel.swift")
SIGNATURE = re.compile(r"private\s+static\s+func\s+solveDensePositiveDefinite\s*\(")


def extract_function(source: str) -> str:
    match = SIGNATURE.search(source)
    if match is None:
        raise RuntimeError("solveDensePositiveDefinite signature not found")
    opening = source.find("{", match.end())
    if opening < 0:
        raise RuntimeError("function opening brace not found")
    depth = 0
    in_string = False
    escaped = False
    in_line_comment = False
    in_block_comment = False
    index = opening
    while index < len(source):
        char = source[index]
        next_char = source[index + 1] if index + 1 < len(source) else ""
        if in_line_comment:
            if char == "\n":
                in_line_comment = False
        elif in_block_comment:
            if char == "*" and next_char == "/":
                in_block_comment = False
                index += 1
        elif in_string:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                in_string = False
        elif char == "/" and next_char == "/":
            in_line_comment = True
            index += 1
        elif char == "/" and next_char == "*":
            in_block_comment = True
            index += 1
        elif char == '"':
            in_string = True
        elif char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return source[match.start() : index + 1]
        index += 1
    raise RuntimeError("function braces were unbalanced")


def renamed(function: str, name: str) -> str:
    return re.sub(
        r"private\s+static\s+func\s+solveDensePositiveDefinite",
        f"func {name}",
        function,
        count=1,
    )


baseline_source = subprocess.run(
    ["git", "show", "955608d:Sources/BalloonWorld2/Kernel.swift"],
    cwd=ROOT,
    check=True,
    text=True,
    capture_output=True,
).stdout
candidate_source = (ROOT / SOURCE_REL).read_text()
baseline_function = extract_function(baseline_source)
candidate_function = extract_function(candidate_source)
baseline_top = renamed(baseline_function, "denseSolveBaseline")
candidate_top = renamed(candidate_function, "denseSolveCandidate")

harness = r'''import Accelerate
import Darwin
import Foundation

''' + baseline_top + "\n\n" + candidate_top + r'''

func makeMatrix(_ count: Int) -> [[Double]] {
    var matrix = Array(repeating: Array(repeating: 0.0, count: count), count: count)
    for row in 0..<count {
        matrix[row][row] = 2.0
        if row + 1 < count {
            for column in (row + 1)..<count {
                let phase = Double((row + 1) * 7919 + (column + 1) * 104729)
                let value = 0.15 * sin(phase * 0.000013) * cos(phase * 0.0000031) / Double(count)
                matrix[row][column] = value
                matrix[column][row] = value
            }
        }
    }
    return matrix
}

func makeRightHandSide(_ count: Int) -> [Double] {
    (0..<count).map { sin(Double($0 + 1) * 0.37) }
}

func norm(_ values: [Double]) -> Double {
    sqrt(values.reduce(0.0) { $0 + $1 * $1 })
}

func relativeResidual(matrix: [[Double]], solution: [Double], rhs: [Double]) -> Double {
    let residual = matrix.indices.map { row in
        matrix[row].indices.reduce(-rhs[row]) { $0 + matrix[row][$1] * solution[$1] }
    }
    return norm(residual) / max(norm(rhs), 1.0)
}

func relativeDifference(_ lhs: [Double], _ rhs: [Double]) -> Double {
    norm(zip(lhs, rhs).map(-)) / max(norm(lhs), 1.0)
}

func elapsedMilliseconds(_ body: () -> Void) -> Double {
    let start = DispatchTime.now().uptimeNanoseconds
    body()
    return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
}

let cases: [(Int, Int)] = [(1, 5), (16, 5), (96, 3), (331, 1), (560, 1)]
var results: [[String: Any]] = []
for (count, repeats) in cases {
    let matrix = makeMatrix(count)
    let rhs = makeRightHandSide(count)
    var baselineMilliseconds: [Double] = []
    var candidateMilliseconds: [Double] = []
    var baselineSolution: [Double] = []
    var candidateSolution: [Double] = []
    for _ in 0..<repeats {
        let baselineTime = elapsedMilliseconds {
            baselineSolution = denseSolveBaseline(matrix: matrix, rightHandSide: rhs) ?? []
        }
        baselineMilliseconds.append(baselineTime)
        let candidateTime = elapsedMilliseconds {
            candidateSolution = denseSolveCandidate(matrix: matrix, rightHandSide: rhs) ?? []
        }
        candidateMilliseconds.append(candidateTime)
    }
    guard baselineSolution.count == count, candidateSolution.count == count else {
        fatalError("solver returned nil for SPD matrix size \(count)")
    }
    results.append([
        "size": count,
        "repeats": repeats,
        "baseline_ms": baselineMilliseconds,
        "candidate_ms": candidateMilliseconds,
        "baseline_relative_residual": relativeResidual(matrix: matrix, solution: baselineSolution, rhs: rhs),
        "candidate_relative_residual": relativeResidual(matrix: matrix, solution: candidateSolution, rhs: rhs),
        "relative_solution_difference": relativeDifference(baselineSolution, candidateSolution),
    ])
}

let nonPositiveDefinite = [[1.0, 2.0], [2.0, 1.0]]
let invalidRHS = [1.0, 1.0]
let baselineRejects = denseSolveBaseline(matrix: nonPositiveDefinite, rightHandSide: invalidRHS) == nil
let candidateRejects = denseSolveCandidate(matrix: nonPositiveDefinite, rightHandSide: invalidRHS) == nil
guard baselineRejects && candidateRejects else {
    fatalError("non-positive-definite case was not rejected by both solvers")
}

let document: [String: Any] = [
    "cases": results,
    "non_positive_definite": ["baseline_rejected": baselineRejects, "candidate_rejected": candidateRejects],
]
let json = try JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys])
print(String(decoding: json, as: UTF8.self))
'''

swift_path = OUT / "dense-cholesky-probe.swift"
swift_path.write_text(harness)
metadata = {
    "baseline_ref": "955608d:Sources/BalloonWorld2/Kernel.swift",
    "candidate_path": str(SOURCE_REL),
    "baseline_function_sha256": hashlib.sha256(baseline_function.encode()).hexdigest(),
    "candidate_function_sha256": hashlib.sha256(candidate_function.encode()).hexdigest(),
    "generated_swift_sha256": hashlib.sha256(harness.encode()).hexdigest(),
    "baseline_function_bytes": len(baseline_function.encode()),
    "candidate_function_bytes": len(candidate_function.encode()),
    "matrix_sizes_and_repeats": [[1, 5], [16, 5], [96, 3], [331, 1], [560, 1]],
    "matrix_definition": "synthetic symmetric, strictly diagonally dominant matrix with diagonal 2 and deterministic O(1/n) off-diagonals",
    "extraction_method": "brace-balanced extraction from each exact function declaration; only access/static context and function name changed for top-level harness use",
    "swift_file": str(swift_path.name),
}
(OUT / "probe-preparation.json").write_text(json.dumps(metadata, indent=2) + "\n")
print(json.dumps(metadata, indent=2))
