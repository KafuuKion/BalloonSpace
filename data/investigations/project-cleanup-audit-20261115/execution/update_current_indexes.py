#!/usr/bin/env python3
"""Set paused current discovery; preserve the historical phase receipts."""
import datetime
import json
import os
from pathlib import Path
import shutil
import sys
from urllib.parse import unquote,urlsplit

ROOT=Path(__file__).resolve().parents[4]
TOP=ROOT/'data/investigations/project-cleanup-audit-20261115'
GUIDE='data/investigations/project-cleanup-audit-20261115/preservation/README.md'
sys.path.insert(0,str(ROOT/'scripts/dev'))
from storage_check import CURRENT_DOCUMENTS,markdown_targets
restored=[]
def restore_key(rel):
    p=ROOT/rel
    if p.exists():return True
    old=ROOT/'__deprecated/project-cleanup-20261115/E'/rel
    if old.is_file() and old.stat().st_size<=512*1024 and old.suffix in {'.json','.md','.txt','.py','.sh'}:
        p.parent.mkdir(parents=True,exist_ok=True)
        os.rename(old,p)
        restored.append({'path':str(rel),'bytes':p.stat().st_size,'reason':'small result or restoration entry linked from a current entrance/index'})
        return True
    return False

before=TOP/'execution/before-indexes'
before.mkdir(exist_ok=True)
ledger=ROOT/'data/indexes/data-lifecycle.json'
for name in ('data-lifecycle.json','duplicates.json'):
    src=ROOT/'data/indexes'/name
    if not (before/name).exists():shutil.copy2(src,before/name)

for document in CURRENT_DOCUMENTS:
    p=ROOT/document
    if not p.exists():continue
    for _,target in markdown_targets(p.read_text()):
        parsed=urlsplit(target)
        if parsed.scheme or parsed.netloc or not parsed.path or parsed.path.startswith('/'):continue
        t=Path(os.path.abspath(p.parent/unquote(parsed.path)))
        if t.is_relative_to(ROOT):restore_key(t.relative_to(ROOT))

d=json.loads(ledger.read_text());retired=[]
for kind in ('roots','packages'):
    kept=[]
    for r in d[kind]:
        if not (ROOT/r['path']).exists():retired.append(r);continue
        r['lifecycle']='retained_after_approved_paused_cleanup_20261115'
        r['latest_disposition']={'date':'2026-11-15','scope':'concise on-disk report/input plus conserved historical source bodies; old active reservations released by approved A-G cleanup','entry':GUIDE}
        if not restore_key(Path(r['recovery'])):r['recovery']=GUIDE
        refs=[]
        for ref in r['references']:
            if restore_key(Path(ref)):refs.append(ref)
        r['references']=list(dict.fromkeys(refs+[GUIDE]))
        kept.append(r)
    d[kind]=kept
d['retired_by_cleanup_20261115']=retired
d['generated_utc']=datetime.datetime.now(datetime.timezone.utc).isoformat()
d['indexes']['worktrees']='data/indexes/worktrees.json'
wt={'schema':1,'updated_utc':d['generated_utc'],'historical_phase_index':'data/investigations/storage-consolidation-20261014/worktree-lifecycle/lifecycle-plan.json','retirement_receipt':'data/investigations/project-cleanup-audit-20261115/execution/worktree-retirement/README.md','worktrees':[{'path':str(ROOT),'head':'3a8b386afbd4023933ee13fd1de07ddda8268a10','branch':'refs/heads/codex/paused-1.5.17','purpose':'sole active checkout, paused 1.5.17 production source','owner':'project maintainers','lifecycle':'retained_active_project_paused','source_identity':'348 production inputs match delivered 1.5.17; exact fingerprint and history mapping in source receipt','recovery':GUIDE,'references':['PROJECT_STATUS.md',GUIDE]}]}
(ROOT/'data/indexes/worktrees.json').write_text(json.dumps(wt,ensure_ascii=False,indent=2)+'\n')
ledger.write_text(json.dumps(d,ensure_ascii=False,indent=2)+'\n')
dup=ROOT/'data/indexes/duplicates.json';x=json.loads(dup.read_text());x['current_cleanup']={'entry':GUIDE,'identity':'SHA256 content pools; source path mappings and xz carriers under current cleanup preservation','prior_census':'historical evidence; old carriers retired by approved A-G cleanup'};dup.write_text(json.dumps(x,ensure_ascii=False,indent=2)+'\n')
(TOP/'execution/retained-current-navigation.json').write_text(json.dumps({'restored':restored,'logical_bytes':sum(r['bytes'] for r in restored),'reason':'keep current small navigation targets usable; no old large raw or environments restored'},ensure_ascii=False,indent=2)+'\n')
print(json.dumps({'retired_index_entries':len(retired),'navigation_targets_retained':len(restored),'navigation_bytes':sum(r['bytes'] for r in restored)}))
