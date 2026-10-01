#!/usr/bin/env python3
import hashlib,json
from pathlib import Path
HERE=Path(__file__).resolve().parent;ROOT=HERE.parents[3]
sha=lambda b:hashlib.sha256(b).hexdigest()
m=json.loads((HERE/'build-execution.json').read_text())
assert m['exit_code']==0
assert sha((HERE/'main.swift').read_bytes())==m['fixture_main_sha256']
assert sha((HERE/'ExtractedDeclarations.swift').read_bytes())==m['aggregate_support_sha256']
pieces=[]
for x in m['extractions']:
 raw=(ROOT/x['path']).read_bytes();assert sha(raw)==x['sha256'];t=raw.decode('utf-8')
 if x['category']=='unchanged_declaration_fragment':
  a=x['start_character'];b=x['end_character_exclusive'];ba=x['start_byte_utf8'];bb=x['end_byte_utf8_exclusive']
  assert len(t[:a].encode())==ba and len(t[:b].encode())==bb
  piece=t[a:b].encode();assert piece==raw[ba:bb];assert sha(piece)==x['extracted_sha256'];pieces.append(piece)
 else:
  assert x['category']=='storage_path_only_diagnostic_copy'
  assert sha((HERE/Path(x['path']).name).read_bytes())==x['diagnostic_sha256']
reconstruction=b'import SwiftUI\nimport AppKit\nimport Combine\nimport BalloonCore\n'+b''.join(pieces[:-1])+b'enum World2BackendCandidate {\n'+pieces[-1]+b'\n}\n'
assert sha(reconstruction)==m['aggregate_support_sha256']
for x in m['sources']+m['objects']:assert sha((ROOT/x['path']).read_bytes())==x['sha256']
binary=ROOT/'.build-pattern-ui-fixture-v8/PatternComponentFixture.app/Contents/MacOS/PatternComponentFixture'
assert sha(binary.read_bytes())==m['binary_sha256']
print(json.dumps({'verified':True,'declaration_fragments':len(pieces),'main_and_aggregate_sha_recorded':True,'character_and_utf8_byte_boundaries_verified':True,'gui_started':False}))
