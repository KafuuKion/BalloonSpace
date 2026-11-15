#!/usr/bin/env python3
"""Isolated semantic fixture, entirely under the execution environment tmpdir."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ENV = dict(os.environ, GIT_NO_REPLACE_OBJECTS='1', GIT_AUTHOR_NAME='Fixture',
           GIT_AUTHOR_EMAIL='fixture@invalid', GIT_COMMITTER_NAME='Fixture',
           GIT_COMMITTER_EMAIL='fixture@invalid', GIT_OPTIONAL_LOCKS='0')
root = Path(tempfile.mkdtemp(prefix='balloon-g-transaction-fixture-'))
source = root / 'source'
source.mkdir()

def git(*args, data=None):
    return subprocess.check_output(['git', '-c', 'core.hooksPath=/dev/null', '-C', str(source), *args], input=data, env=ENV)

git('init', '-b', 'main')
(source/'Sources').mkdir(); (source/'data').mkdir()
(source/'Sources/main.swift').write_text('print("keep code")\n')
(source/'data/retired.bin').write_bytes(b'approved-old-version'*123)
git('add', '.'); git('commit', '-m', 'First ordinary code commit')
first = git('rev-parse','HEAD').decode().strip()
forbidden = git('rev-parse','HEAD:data/retired.bin').decode().strip()
(source/'data/retired.bin').write_bytes(b'KEEP different version on identical path')
git('add','.'); git('commit','-m','Preserve new version and literal old hash '+first)
head = git('rev-parse','HEAD').decode().strip()
# Unreachable history and orphan tree/blob must survive, with approved leaves removed.
tree = git('rev-parse',first+'^{tree}').decode().strip()
unreachable = git('commit-tree',tree, data=b'Unreferenced original author history\n').decode().strip()
orphan = git('hash-object','-w','--stdin',data=b'unique orphan blob').decode().strip()
orphantree = git('mktree', data=f'100644 blob {orphan}\torphan.txt\n100644 blob {forbidden}\tremove.bin\n'.encode()).decode().strip()
git('update-ref','refs/codex/tree-fixture',orphantree)
# Already absent old-key alias matches the real repository's 1380 aliases.
absent = 'a'*40
git('update-ref','refs/replace/'+absent,first)
# A physically existing replacement retains observable effective history.
git('update-ref','refs/replace/'+first,head)
manifest = root / 'approved.json';manifest.write_text(json.dumps({'objects':[{'oid':forbidden,'path':'data/retired.bin'}]}))
output = root/'candidate'
completed = subprocess.run([sys.executable,str(HERE/'prepare_transaction.py'),'--source',str(source),
                           '--approved',str(manifest),'--expected-count','1','--output',str(output),'--build'],
                          stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
summary = dict(root=str(root),returncode=completed.returncode,stdout=completed.stdout)
if completed.returncode == 0:
    ready = json.loads((output/'READY.json').read_text())
    assert ready['all_other_blobs_conserved']==3,ready
    cm = json.loads((output/'commit-map.json').read_text())
    assert first in cm and head in cm and unreachable in cm
    result = output/'result.git'
    kept = subprocess.check_output(['git','--no-replace-objects','-C',str(result),'show',cm[head]+':data/retired.bin'])
    assert kept == b'KEEP different version on identical path'
    assert subprocess.check_output(['git','--no-replace-objects','-C',str(result),'cat-file','blob',orphan])==b'unique orphan blob'
    plan = subprocess.check_output([sys.executable,str(HERE/'plan_installation.py'),'--candidate',str(output),'--retired',str(source/'__deprecated/fixture-retired')])
    summary['plan'] = json.loads(plan)
    assert summary['plan']['mode']=='READ_ONLY_PLAN_NO_MOVES'
    summary['ready']=ready
(HERE/'smoke-result.json').write_text(json.dumps(summary,indent=2)+'\n')
print(json.dumps(summary,indent=2))
if completed.returncode:sys.exit(completed.returncode)
