"""Lexical/API review and reference arithmetic only; never launch Swift or generators."""
from pathlib import Path
import ast
import hashlib
import json
import re

OUT = Path(__file__).resolve().parents[1]
ROOT = OUT.parents[3]
def digest(path):
    b = path.read_bytes()
    return {'path': str(path.relative_to(ROOT)), 'bytes': len(b), 'sha256': hashlib.sha256(b).hexdigest()}

inputs = [
    'docs/handoff/svg-standard-ssf-port-2026-10-01.md',
    'docs/handoff/svg-neck-cut-geometry-2026-10-01.md',
    'docs/handoff/expanded-backlog-decisions-2026-10-01.md',
    'docs/requirements-open-questions.md',
    'Sources/BalloonSpace/CustomShapeGeometryInput.swift',
    'Sources/BalloonSpace/CustomShapeNeckCutGeometry.swift',
    'Sources/BalloonMeshKit/NozzleSynthesis.swift',
    'Sources/BalloonMeshKit/Partitioner.swift',
    'Sources/BalloonMeshKit/Resampler.swift',
    'scripts/ssf_standard/api.py', 'scripts/ssf_standard/ssf_generator_rn3.py',
    'scripts/ssf_reference/build_round_final.py',
    'data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/scripts/outlines_v3.py',
    'data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/scripts/build_v3.py',
    'data/investigations/svg-import-preview-2026-10-01/static-reference-port-v1/frozen/references/round-final/round.balloonmesh',
    'data/investigations/svg-import-preview-2026-10-01/standard-mesh-compiler-contract-audit-v1/README.md',
]
(OUT / 'evidence/input-manifest.json').write_text(json.dumps({'baselineHEAD': '07b68f7365a21155ff9acc07d1cc747baffa8bd6', 'kind': 'observed read-only input bytes, not pre/post execution drift proof', 'files': [digest(ROOT / p) for p in inputs]}, indent=2) + '\n')

def delimiters(source):
    # Remove raw Swift string literals, ordinary strings, and comments.
    # This is NOT a Swift parser or typechecker.
    clean = re.sub(r'#".*?"#', '', source, flags=re.S)
    clean = re.sub(r'"(?:\\.|[^"\\])*"', '', clean)
    clean = re.sub(r'//[^\n]*|/\*.*?\*/', '', clean, flags=re.S)
    stack = []
    pairs = {')': '(', ']': '[', '}': '{'}
    for c in clean:
        if c in '([{': stack.append(c)
        elif c in ')]}':
            if not stack or stack.pop() != pairs[c]: return False
    return not stack

files = []
for revision in ('candidate', 'revision-v2/candidate'):
    tests = OUT / revision / 'CustomShapeStandardNeckBoundaryTests.swift'
    names = re.findall(r'func (test\w+)\(', tests.read_text())
    assert len(names) == len(set(names))
    for p in sorted((OUT / revision).glob('*.swift')):
        assert delimiters(p.read_text()), p
        item = digest(p)
        item['lexicalDelimiterCheckOnly'] = True
        if p == tests: item['xctestMethods'] = names
        files.append(item)
v2 = (OUT / 'revision-v2/candidate/CustomShapeStandardNeckBoundary.swift').read_text()
test2 = (OUT / 'revision-v2/candidate/CustomShapeStandardNeckBoundaryTests.swift').read_text()
assert 'let holeOriginalEdgeIndices: [[Int]]' in v2
assert 'holeOriginalEdgeIndices:' in v2 and 'b.holeOriginalEdgeIndices' in test2
assert '(h * h).isFinite' in v2
assert 'let commonShift = (1 - multiplier) * meanTubeLength' in v2
assert 'let y = index < bottom ? p.y + commonShift' in v2
assert test2.count('func test') == 14
for p in (OUT / 'scripts').glob('*.py'): ast.parse(p.read_text())

reference = json.loads((OUT / 'evidence/reference-profile.json').read_text())
lengths = {side: f['localMeters'][-1]['y'] - f['localMeters'][f['tubeBottomOffset']]['y'] for side, f in ((s, reference[s]) for s in ('left', 'right'))}
failure = {'kind': 'Root static-discovered v1 implementation error; not an executed Swift red test',
           'preservedCandidate': 'candidate/', 'correctedCandidate': 'revision-v2/candidate/',
           'sourceSHA256': reference['sourceSHA256'], 'tubeLengthsMeters': lengths,
           'meanTubeLengthMeters': sum(lengths.values()) / 2,
           'v1RelativeClosingTranslationChangeMetersByMultiplier': {str(m): (1-m) * (lengths['left'] - lengths['right']) for m in (0.6, 1.5)},
           'v2Formula': 'commonShift=(1-m)*Lmean; closing p.y+commonShift; tube p.y+commonShift+(m-1)*(p.y-bottomSide.y)',
           'v2ExpectedCrossSideRelativeTranslationChangeMeters': 0,
           'verificationPending': 'Root Swift build/XCTest and independent reference readback'}
(OUT / 'evidence/v1-known-failure.json').write_text(json.dumps(failure, indent=2) + '\n')
(OUT / 'evidence/candidate-manifest.json').write_text(json.dumps({'files': files}, indent=2) + '\n')
(OUT / 'evidence/static-review.json').write_text(json.dumps({'status': 'staticReviewedUncompiled',
    'pythonAST': 'passed', 'swiftLexicalDelimiterCheck': 'passed, not syntax parsing',
    'manualAPIReview': ['hole vertex/edge fields and tests aligned', 'proper frame uses real cut endpoints', 'semantic roots separate from body join', 'finite height squared budget explicit', 'v2 common mouth translation and independent 18-point cross-side test'],
    'v1MethodCount': 13, 'v2MethodCount': 14,
    'notRun': ['Swift syntax parser', 'Swift compiler', 'XCTest', 'historical main', 'App', 'mesh generation', 'SSF', 'certification', 'physics', 'Notes', 'benchmark']}, indent=2) + '\n')
print(json.dumps({'staticReviewedUncompiled': True, 'v2XCTestMethods': 14, 'inputFiles': len(inputs), 'candidateFiles': len(files)}))
