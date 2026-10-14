#!/usr/bin/env python3
"""Verify exact standalone MachO copies of known historically unsealed fixture apps.

Keep original strict bundle FAIL receipts intact. Never execute or resign any code.
"""
import hashlib, json, shutil, subprocess, time
from pathlib import Path

BASE = Path('~/Documents/Dev/BalloonSpace')
REPORT = Path(__file__).resolve().parent
TMP = Path('/tmp/BalloonSpace-standalone-restores-20261014').resolve()
LABELS = []
for receipt_path in (REPORT/'receipts').glob('*-corrected-v2.json'):
    receipt = json.loads(receipt_path.read_text())
    if receipt['status']=='FAIL' and receipt['mismatches'] and all(x['field']=='codesign_verification' for x in receipt['mismatches']): LABELS.append(receipt['label'])
def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda:f.read(8*1024*1024), b''): h.update(chunk)
    return h.hexdigest()

classification_path = REPORT/'fixture-signature-classification.json'
records = json.loads(classification_path.read_text())['per_fixture'] if classification_path.exists() else []
existing_labels = {row['packet'] for row in records}
for label in LABELS:
    if label in existing_labels: continue
    receipt_path = REPORT/'receipts'/(label+'-corrected-v2.json')
    receipt = json.loads(receipt_path.read_text())
    assert receipt['status'] == 'FAIL'
    assert receipt['mismatches'] and all(x['field']=='codesign_verification' for x in receipt['mismatches'])
    assert all(c['exit_code']==0 for c in receipt['commands'])
    packet = BASE/'data/archives'/label
    source_path = packet/'source-manifest.json'
    assert digest(source_path) == receipt['control_sha256']['source-manifest.json']
    source = json.loads(source_path.read_text())
    expected = {i['member_root']+('/'+r['path'] if r['path']!='.' else ''):r for i in source['items'] for r in i['manifest']}
    root = Path(receipt['restore_root']).resolve()
    assert root.is_relative_to(TMP) and not root.is_symlink()
    probes = root/'fixture-signature-probes'
    assert not probes.exists(); probes.mkdir()
    for n, sig in enumerate(receipt['signature_checks'], 1):
        assert sig['display_exit_code']==0 and sig['verify_exit_code']!=0
        display = sig['display_stderr']
        assert 'linker-signed' in display and 'flags=0x20002' in display
        assert 'Info.plist=not bound' in display and 'Sealed Resources=none' in display
        app = sig['path']
        assert not any(p.startswith(app+'/Contents/_CodeSignature/') for p in expected), 'source unexpectedly includes a sealed resource envelope'
        executable = Path(next(x.split('=',1)[1] for x in display.splitlines() if x.startswith('Executable=')))
        relative = executable.relative_to(root).as_posix()
        source_row = expected[relative]
        assert source_row['type']=='file' and digest(executable)==source_row['sha256']
        standalone = probes/(f'{n:02d}-'+executable.name)
        assert not standalone.exists(); shutil.copyfile(executable,standalone)
        assert digest(standalone)==source_row['sha256'] and standalone.stat().st_size==source_row['bytes']
        argv = ['/usr/bin/codesign','--verify','--strict','--verbose=2',str(standalone)]
        verification = subprocess.run(argv,capture_output=True,text=True)
        row = {'packet':label,'fixture_app':app,'original_strict_bundle_receipt':str(receipt_path.relative_to(BASE)),
               'original_strict_bundle_receipt_sha256':digest(receipt_path),'source_manifest_sha256':digest(source_path),
               'source_member':relative,'source_sha256':source_row['sha256'],'source_bytes':source_row['bytes'],
               'fresh_standalone_copy':str(standalone),'standalone_sha256':digest(standalone),
               'linker_flags':'0x20002 (adhoc,linker-signed)','Info_plist_bound':False,'sealed_resources_in_source':False,
               'verify_argv':argv,'verify_exit_code':verification.returncode,'verify_stdout':verification.stdout,'verify_stderr':verification.stderr,
               'scope':'exact standalone MachO body signature only; fixture App envelope remains historically unsealed and strict bundle verification FAIL'}
        records.append(row)
        assert verification.returncode==0, row

assert len(records)>=12
out = {'schema':1,'completed_at':time.time(),'fixture_apps':len(records),'standalone_MachO_strict_pass':len(records),
       'fixture_App_strict_bundle_fail':len(records),'no_source_carrier_manifest_modification':True,'no_resigning_or_resource_synthesis':True,
       'no_product_execution':True,'parent_scope_decision':'Declared payload/metadata restoration PASS; preexisting fixture App-envelope limitation explicit, no all-Apps strictPASS claim',
       'per_fixture':records}
(REPORT/'fixture-signature-classification.json').write_text(json.dumps(out,indent=2)+'\n')
print(json.dumps({k:v for k,v in out.items() if k!='per_fixture'}))
