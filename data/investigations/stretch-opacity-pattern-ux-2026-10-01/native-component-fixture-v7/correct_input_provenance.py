#!/usr/bin/env python3
"""Read-only reconstruction of current provenance; never build or launch a process."""
import argparse,datetime,difflib,hashlib,json
from pathlib import Path
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[3]
parser=argparse.ArgumentParser();parser.add_argument('--verify',action='store_true');args=parser.parse_args()
original=HERE/'build-execution.json';old_bytes=original.read_bytes();old=json.loads(old_bytes)
sha=lambda b:hashlib.sha256(b).hexdigest()
segments=[];storage=[];pieces=[]
for entry in old['extractions']:
 source=ROOT/entry['path'];raw=source.read_bytes();text=raw.decode('utf-8')
 assert sha(raw)==entry['sha256'],f'Original source changed: {source}'
 if 'extracted_sha256' in entry:
  a=entry['start_byte'];b=entry['end_byte_exclusive']
  encoded=text[a:b].encode('utf-8');ba=len(text[:a].encode('utf-8'));bb=len(text[:b].encode('utf-8'))
  assert raw[ba:bb]==encoded
  assert sha(encoded)==entry['extracted_sha256'],f'Fragment changed: {source}'
  pieces.append(encoded)
  segments.append({'category':'unchanged_declaration_fragment','path':entry['path'],'source_sha256':sha(raw),'legacy_misnamed_start_byte':a,'legacy_misnamed_end_byte_exclusive':b,'start_character':a,'end_character_exclusive':b,'start_byte_utf8':ba,'end_byte_utf8_exclusive':bb,'source_start_line':entry['start_line'],'source_end_line':entry['end_line'],'extracted_sha256':sha(encoded),'character_slice_matches_recorded_sha':True,'utf8_byte_slice_matches_recorded_sha':True})
 else:
  name=source.name;diagnostic=HERE/name
  if name=='PatternImageLibrary.swift':
   a=text.index('        let base = FileManager.default.urls(for: .applicationSupportDirectory');b=text.index('\n    }',a)
   expected=text[:a]+f'        return URL(fileURLWithPath: {json.dumps(str(HERE/"runtime/patterns"))}, isDirectory: true)'+text[b:]
  elif name=='SettingsStore.swift':
   a=text.index('        let base = directory ??');b=text.index('\n        try?',a)
   expected=text[:a]+f'        let base = directory ?? URL(fileURLWithPath: {json.dumps(str(HERE/"runtime"))}, isDirectory: true)'+text[b:]
  else:raise AssertionError(f'Unexpected nonfragment entry: {name}')
  assert expected.encode()==diagnostic.read_bytes()
  assert sha(diagnostic.read_bytes())==entry['diagnostic_sha256']
  diff=''.join(difflib.unified_diff(text.splitlines(True),expected.splitlines(True),fromfile=entry['path'],tofile='diagnostic/'+name))
  assert (HERE/(name+'.diff')).read_text()==diff
  storage.append({'category':'storage_path_only_diagnostic_copy','path':entry['path'],'source_sha256':sha(raw),'diagnostic_path':str(diagnostic.relative_to(ROOT)),'diagnostic_sha256':sha(diagnostic.read_bytes()),'diff_path':str((HERE/(name+'.diff')).relative_to(ROOT)),'diff_sha256':sha((HERE/(name+'.diff')).read_bytes()),'exact_expected_path_replacement_verified':True})
# The final fragment is wrapped as a minimal enum; previous fragments are concatenated unchanged.
reconstructed=b'import SwiftUI\nimport AppKit\nimport Combine\nimport BalloonCore\n'+b''.join(pieces[:-1])+b'enum World2BackendCandidate {\n'+pieces[-1]+b'\n}\n'
support=HERE/'ExtractedDeclarations.swift';assert support.read_bytes()==reconstructed,'Current aggregate reconstruction differs'
main=HERE/'main.swift';assert sha(main.read_bytes())==old['fixture_main_sha256'],'Current main differs from recorded build SHA'
assert sha((HERE/'build_fixture.py').read_bytes())==old['build_script_sha256'],'Current builder differs from recorded build SHA'
binary=ROOT/'.build-pattern-ui-fixture-v7/PatternComponentFixture.app/Contents/MacOS/PatternComponentFixture'
assert sha(binary.read_bytes())==old['binary_sha256'],'Binary differs from recorded build SHA'
output={'schema_version':1,'correction':'Legacy start_byte/end_byte_exclusive stored Python Unicode character offsets. UTF8 byte offsets below are computed from the verified original source; old manifest remains unchanged.','original_manifest_path':str(original.relative_to(ROOT)),'original_manifest_sha256':sha(old_bytes),'fragments':segments,'storage_diagnostic_copies':storage,'fixture_main':{'path':str(main.relative_to(ROOT)),'recorded_sha256':old['fixture_main_sha256'],'current_sha256':sha(main.read_bytes()),'matches_recorded_build_sha':True},'aggregate_support':{'path':str(support.relative_to(ROOT)),'current_sha256':sha(support.read_bytes()),'current_reconstructed_sha256':sha(reconstructed),'current_aggregate_matches_reconstruction':True,'sha_recorded_in_original_build_manifest':False,'provenance_limit':'Only the current aggregate SHA is supplied. Original build manifest recorded individual fragment hashes, not the aggregate file hash. Matching reconstruction does not retroactively prove the compiled aggregate file bytes.'},'binary':{'path':str(binary.relative_to(ROOT)),'recorded_sha256':old['binary_sha256'],'current_sha256':sha(binary.read_bytes()),'matches_recorded_build_sha':True},'verification_script_sha256':sha(Path(__file__).read_bytes()),'gui_acceptance':{'passed':False,'root_report':'Root started GUI PID9586 after a failed evidence check, then stopped owned PID with runtime/stop. exit0; no Cua/UI actions. This was not visual acceptance.'},'actions_during_correction':{'source_logic_changed':False,'compiled':False,'gui_started':False,'original_manifest_modified':False}}
# Creation is immutable; --verify only compares the existing correction record.
out=HERE/'corrected-input-provenance.json'
if out.exists():assert json.loads(out.read_text())==output,'Existing correction differs; preserve it and investigate'
elif args.verify:raise AssertionError('Correction record missing')
else:out.write_text(json.dumps(output,ensure_ascii=False,indent=2)+'\n')
assert original.read_bytes()==old_bytes
print(json.dumps({'verified':True,'fragments':len(segments),'storage_copies':len(storage),'original_manifest_unchanged':True,'main_matches_recorded_sha':True,'aggregate_sha_is_current_only':True,'gui_acceptance_passed':False,'correction_file':str(out)}))
