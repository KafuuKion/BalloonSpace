#!/usr/bin/env python3
"""Index actual final133 CLI receipts; separate source conservation from fixture signing."""
import collections, hashlib, json, time
from pathlib import Path

BASE = Path('~/Documents/Dev/BalloonSpace')
REPORT = Path(__file__).resolve().parent
def sha(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda:f.read(8*1024*1024), b''): h.update(block)
    return h.hexdigest()
repair = json.loads((REPORT/'recipe-repair.json').read_text())
assert repair['packets']==133 and len(repair['files'])==133
fixture_path = REPORT/'fixture-signature-classification.json'
fixture = json.loads(fixture_path.read_text())
assert fixture['fixture_apps']==fixture['standalone_MachO_strict_pass']==fixture['fixture_App_strict_bundle_fail'] and fixture['fixture_apps']>=12
fixture_labels = {r['packet'] for r in fixture['per_fixture']}
rows = []
totals = collections.Counter()
types = collections.Counter()
signature_counts = collections.Counter()
raw_statuses = collections.Counter()
min_free = []
for item in repair['files']:
    packet = BASE/item['packet']; label = packet.name
    receipt_path = REPORT/'receipts'/(label+'-corrected-v2.json')
    receipt = json.loads(receipt_path.read_text())
    assert receipt['status'] in {'PASS','FAIL'}
    assert all(c['exit_code']==0 for c in receipt['commands']), (label,'actual command failure')
    assert not receipt.get('error')
    assert receipt['archive_hash_matches_immutable_verification']
    assert receipt['stored_attributes_expected']==receipt['stored_attributes_verified']
    assert not receipt['pathset']['missing'] and not receipt['pathset']['extra']
    assert receipt['source_members_verified']==receipt['pathset']['expected_source_members']
    assert receipt['exact_mtime_ns_scope']
    if receipt['status']=='FAIL':
        assert label in fixture_labels
        assert receipt['mismatches'] and all(x['field']=='codesign_verification' for x in receipt['mismatches'])
    else: assert not receipt['mismatches']
    assert sha(packet/'README.md')==item['current_readme_sha256']
    assert sha(packet/'restore_ownership.py')==item['ownership_companion_sha256']
    for name,pin in receipt['control_sha256'].items():
        if name=='README.md' and label in fixture_labels:
            assert pin==item['executed_v2_readme_sha256']
        else: assert sha(packet/name)==pin, (label,name,'current control drift')
    proof = BASE/receipt['member_proof']['path']
    assert sha(proof)==receipt['member_proof']['sha256']
    # Read finite per-member checks; do not reproduce opaque attribute values.
    count=0
    with proof.open() as f:
        for line in f:
            member=json.loads(line);count+=1
            assert member['verified'] and not member['extra_xattr_names']
            assert all(a['match'] for a in member['xattrs'])
    assert count==receipt['source_members_verified']
    raw_statuses[receipt['status']]+=1
    totals['source_members']+=count
    totals['archive_members']+=receipt['archive_members_verified']
    totals['logical_bytes']+=receipt['source_logical_bytes']
    totals['stored_opaque_attributes']+=receipt['stored_attributes_verified']
    totals['archive_bytes']+=(packet/(label+'.tar.xz')).stat().st_size
    types.update(receipt['verified_source_type_counts'])
    min_free.extend([receipt['free_bytes_before'],receipt['free_bytes_after_restore']])
    for check in receipt['signature_checks']:
        if check.get('verify_exit_code')==0: signature_counts['strict_bundle_pass']+=1
        elif check.get('display_exit_code')!=0: signature_counts['unsigned_or_unrecognized']+=1
        else: signature_counts['historically_unsealed_fixture_strict_bundle_fail']+=1
    rows.append({'packet':item['packet'],'declared_payload_metadata_restore':'PASS','raw_validator_status':receipt['status'],
                 'actual_all_documented_command_exit_codes_zero':True,'receipt':str(receipt_path.relative_to(BASE)),
                 'receipt_sha256':sha(receipt_path),'archive_sha256':receipt['archive_sha256'],
                 'source_manifest_sha256':receipt['control_sha256']['source-manifest.json'],
                 'immutable_verification_sha256':receipt['control_sha256']['verification.json'],
                 'executed_readme_sha256':receipt['control_sha256']['README.md'],
                 'current_readme_sha256':item['current_readme_sha256'],
                 'ownership_companion_sha256':item['ownership_companion_sha256'],
                 'xattr_companion_sha256':receipt['control_sha256'].get('restore_xattrs.py'),
                 'source_members':count,'logical_bytes':receipt['source_logical_bytes'],
                 'stored_opaque_attributes':receipt['stored_attributes_verified'],
                 'member_proof':receipt['member_proof'],
                 'signature_limit':'historically unsealed fixture App; exact standalone MachO strictPASS, bundle strictFAIL' if label in fixture_labels else None})
assert len(rows)==133
assert signature_counts['historically_unsealed_fixture_strict_bundle_fail']==fixture['fixture_apps']
assert signature_counts['strict_bundle_pass']==3, 'the three fully sealed archived Apps must strictly verify'
assert min(min_free)>10*1024**3
source_label='release-contract-full-adapted-source-snapshot-provenance-20261014'
source=json.loads((BASE/'data/archives'/source_label/'source-manifest.json').read_text())
source_links=[{'member_root':i['member_root'],'path':r['path'],'literal_target':r['target']} for i in source['items'] for r in i['manifest'] if r['type']=='link']
namespace={'schema':1,'source_packet':source_label,'literal_links_verified_without_following':len(source_links),
           'unique_literal_targets':sorted({r['literal_target'] for r in source_links}),
           'external_target_availability_claim':False,'per_link':source_links,
           'scope':'SourceManifest literal namespace/type/body/mode/UID/GID/nsmtime and all stored attrs; no flags/ACL/birth/dev/inode promise'}
(REPORT/'source-namespace-scope.json').write_text(json.dumps(namespace,indent=2)+'\n')
out={'schema':1,'completed_at':time.time(),'corrected_current_packets':133,'declared_payload_metadata_restore_pass':133,
     'actual_documented_standalone_commands_pass':133,'raw_validator_statuses':dict(raw_statuses),
     'raw_status_explanation':f"{raw_statuses['FAIL']} raw FAIL receipts are optional strict bundle checks of {fixture['fixture_apps']} historically unsealed diagnostic Apps; source conservation checks and all documented commands passed. Exact standalone MachO signature successes are separately pinned.",
     'totals':dict(totals),'source_types':dict(types),'signature_checks':dict(signature_counts),
     'fixture_signature_classification':str(fixture_path.relative_to(BASE)),'fixture_signature_classification_sha256':sha(fixture_path),
     'minimum_free_bytes_during_actual_runs':min(min_free),'minimum_required_free_bytes':10*1024**3,
     'original_phase_summary':'data/investigations/storage-consolidation-20261014/report/standalone-restore-acceptance/original-phase-summary.json',
     'corrected_v1_summary':'data/investigations/storage-consolidation-20261014/report/standalone-restore-acceptance/corrected-v1-summary.json',
     'recipe_repair_record_sha256':sha(REPORT/'recipe-repair.json'),
     'current_generator_sha256':sha(BASE/'data/investigations/storage-consolidation-20261014/root/archive_verified.py'),
     'current_ownership_template_sha256':sha(REPORT/'ownership-template.py'),
     'carrier_source_manifest_immutable_verification_mutation':False,'product_execution':False,'per_packet':rows,
     'limitations':['No release or visible product acceptance.', 'No ACL, undocumented source flags or birthtime/device/inode restoration claim.',
                    'Literal external symlink targets preserved; target availability not established.',
                    'Synthetic metadata-member header ownership is not source ownership; its raw body/mode are verified, source-user/destination-group ownership recorded.',
                    f"{fixture['fixture_apps']} historical diagnostic App envelopes remain unsealed; do not report all Apps strictPASS.",
                    'Separate seventeen historical versioned App fullmetadata/strictsignature receipts are owned by the coordinator, not counted here.']}
(REPORT/'acceptance.json').write_text(json.dumps(out,indent=2)+'\n')
print(json.dumps({k:v for k,v in out.items() if k not in {'per_packet','limitations'}}))
