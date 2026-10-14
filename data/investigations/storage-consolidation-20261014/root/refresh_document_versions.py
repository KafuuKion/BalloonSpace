#!/usr/bin/env python3
"""Refresh current-document identities; frozen source receipts keep their scope."""
from pathlib import Path
import json, hashlib, datetime
BASE=Path(__file__).resolve().parents[4]
REPORT=BASE/'data/investigations/storage-consolidation-20261014'
path=REPORT/'docs/document-versions.json'
prior=REPORT/'docs/document-versions-before-final-closeout-20261014.json'
if not prior.exists():prior.write_bytes(path.read_bytes())
d=json.loads(path.read_text())
for row in d['canonical_and_evidence_files']:
 f=BASE/row['path'];assert f.is_file() and not f.is_symlink(),f
 row.update(bytes=f.stat().st_size,sha256=hashlib.sha256(f.read_bytes()).hexdigest())
 if 'before-' in f.name or f.name.startswith('verification') or f.name.startswith('storage-check-after'):
  row['role']='Frozen dated provenance; its earlier verification status is not current final acceptance.'
extra=['data/README.md','data/archives/README.md','docs/development-guide.md','data/indexes/data-lifecycle.json','data/indexes/duplicates.json',
 'data/investigations/storage-consolidation-20261014/README.md',
 'data/investigations/storage-consolidation-20261014/docs/donut-native-parent-reservation-20261014.json',
 'data/investigations/storage-consolidation-20261014/report/standalone-restore-acceptance/README.md',
 'data/investigations/storage-consolidation-20261014/report/standalone-restore-acceptance/acceptance.json',
 'data/investigations/storage-consolidation-20261014/report/standalone-restore-acceptance/correction-packet-index.json',
 'data/investigations/donut-native-gpu-20261015/RESULTS.md','data/investigations/donut-native-gpu-20261015/README.md',
 'data/investigations/notes-core-native-20261014/RESULTS.md',
 'data/investigations/donut-native-gpu-20261015/v2/README.md',
 'data/investigations/donut-native-gpu-20261015/v2/RESULTS.md']
seen={r['path'] for r in d['canonical_and_evidence_files']}
for name in extra:
 if name in seen:continue
 f=BASE/name;assert f.is_file();d['canonical_and_evidence_files'].append(dict(path=name,bytes=f.stat().st_size,sha256=hashlib.sha256(f.read_bytes()).hexdigest(),role='Current canonical document or explicitly bounded native/restoration result.'))
# Repeated refreshes after final integration update the additional entries too.
for row in d['canonical_and_evidence_files']:
 f=BASE/row['path'];row.update(bytes=f.stat().st_size,sha256=hashlib.sha256(f.read_bytes()).hexdigest())
for row in d['cloud_source_files']:
 f=BASE/row['path'];assert hashlib.sha256(f.read_bytes()).hexdigest()==row['sha256'],row['path']
d.update(recorded_at_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(),
 verification_status='Current file identities refreshed; independent final document/hash review is recorded separately.',
 Git_write_policy_this_phase='Native/GitAI capture holds released; owner performs normal reversible storage/document path commits. No rewrite/expiry/push or product source changes.',
 final_independent_review='data/investigations/storage-consolidation-20261014/report/prevention-final-independent/document-identities-final.json',
 latest_native_core_delta='data/investigations/notes-core-native-20261014/RESULTS.md',
 latest_native_donut_delta='data/investigations/donut-native-gpu-20261015/v2/COMPLETED.json')
d['latest_release_scope_delta']['timing_classification']='Notes1000 nativeexactbaseline/candidateparityPASS;17.214/30.872/97.150ms meanper1/240substep stilloverbudget;cloud/native step400divergence notlocalized; noMacFPSorAppreleaseclaim.'
path.write_text(json.dumps(d,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({'current_and_frozen_records':len(d['canonical_and_evidence_files']),'cloud_sources_unchanged':len(d['cloud_source_files'])}))
