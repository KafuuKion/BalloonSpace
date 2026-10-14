#!/usr/bin/env python3
"""Read-only source hash and static call-scope audit. No Swift/SSF execution."""
import hashlib
import json
from pathlib import Path
REPO = Path(__file__).resolve().parents[5]
PACKAGE = Path(__file__).resolve().parents[1]
m = json.loads((PACKAGE / 'source-manifest.json').read_text())
for entry in m['sources'] + m['candidates']:
    raw = (REPO / entry['path']).read_bytes()
    assert len(raw) == entry['bytes'], entry['path']
    assert hashlib.sha256(raw).hexdigest() == entry['sha256'], entry['path']
s = (PACKAGE / 'candidate/CustomShapeStandardMeshSeedExporter.swift').read_text()
t = (PACKAGE / 'candidate/CustomShapeStandardMeshSeedExporterTests.swift').read_text()
assert s.count('KeyframeGenerator.makeBalloon(') == 1
for forbidden in ('KeyframeGenerator.generate', '.substep(', 'gas.update(', 'applyNozzleTransition(', 'BalloonMeshAsset(', 'FileManager', 'UserDefaults', 'Process('):
    assert forbidden not in s, forbidden
for field in ('standardmeshseed/1.0', 'compiledRestEdgeLength', 'regionOrder', 'calibratedRegions', 'boundaryEdgeOwner', 'retainedNozzleEdges', 'preparedSHA256', 'initializationContextDrift', 'nozzleTransitionApplied: false'):
    assert field in s, field
assert t.count('    func test') == 12
print(json.dumps({'status':'static-source-audit-passed','sourceCount':len(m['sources']),'candidateCount':len(m['candidates']),'preparedTestCount':12,'swiftCompiled':False,'testsExecuted':False,'generatorExecuted':False,'certifierExecuted':False,'appExecuted':False},indent=2))
