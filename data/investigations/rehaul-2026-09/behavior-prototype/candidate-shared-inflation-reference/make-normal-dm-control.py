#!/usr/bin/env python3
"""Create the one authorized diagnostic Kernel copy with fixed normal Dm."""

import sys
from pathlib import Path


source = Path(sys.argv[1]).read_text()
old = "        activeShapeMetrics = reference.triangleConstraints.map { $0.metric(referencePositions: positions) }"
new = """        let dynamicMetrics = reference.triangleConstraints.map { $0.metric(referencePositions: positions) }
        activeShapeMetrics = zip(reference.triangleConstraints, dynamicMetrics).map { constraint, dynamicMetric in
            TriangleShapeMetric(
                inv00: constraint.inv00,
                inv01: constraint.inv01,
                inv10: constraint.inv10,
                inv11: constraint.inv11,
                referenceArea: dynamicMetric.referenceArea
            )
        }"""
if source.count(old) != 1:
    raise SystemExit("expected exactly one active shape metric assignment")
Path(sys.argv[2]).write_text(source.replace(old, new))
