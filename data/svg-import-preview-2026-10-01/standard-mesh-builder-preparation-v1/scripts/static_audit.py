#!/usr/bin/env python3
"""Read-only static source/contract audit. Never imports or executes Swift/SSF."""
import hashlib
import json
from pathlib import Path

REPO = Path(__file__).resolve().parents[4]
PACKAGE = Path(__file__).resolve().parents[1]
manifest = json.loads((PACKAGE / 'source-manifest.json').read_text())
for entry in manifest['sources'] + manifest['candidates']:
    p = REPO / entry['path']
    raw = p.read_bytes()
    assert len(raw) == entry['bytes'], entry['path']
    assert hashlib.sha256(raw).hexdigest() == entry['sha256'], entry['path']
swift = (PACKAGE / 'candidate/CustomShapeStandardMeshBuilder.swift').read_text()
tests = (PACKAGE / 'candidate/CustomShapeStandardMeshBuilderTests.swift').read_text()
for forbidden in ('KeyframeGenerator.generate', 'MeshPipeline.build', 'Partitioner.partition', 'WorldCommand.registerMesh', 'BalloonMeshAsset('):
    assert forbidden not in swift, forbidden
for required in ('rebuilt == boundary', 'frozen.count == 44', 'standardMeshPrepared', 'incompleteDerivedFields', 'h - ulp', 'hy - ulp', 'recoveryScanProxy', 'geometricEdges', 'reconstructed.distance', 'edgeCounts[edge.reverse] == 1'):
    assert required in swift, required
assert tests.count('    func test') == 12
print(json.dumps({'status': 'static-source-audit-passed', 'sourceCount': len(manifest['sources']), 'candidateCount': len(manifest['candidates']), 'preparedTestCount': 12, 'swiftCompiled': False, 'testsExecuted': False, 'generatorExecuted': False, 'certifierExecuted': False, 'appExecuted': False}, indent=2))
