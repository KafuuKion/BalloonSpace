"""Explicit no-clobber restoration of historical R34 tmp receipt paths."""
from pathlib import Path
import argparse,hashlib,json,os,shutil,stat
H=Path(__file__).resolve().parent
p=argparse.ArgumentParser();p.add_argument('--label',choices=['baseline','candidate','diagnostic','all'],default='all');args=p.parse_args()
mapping=json.loads((H/'RAW-PATH-MIGRATION.json').read_text())['mappings']
selected=[r for r in mapping if args.label=='all' or Path(r['currentCanonicalRoot']).name==args.label]
assert selected
for row in selected:assert not Path(row['oldFrozenTmpRoot']).exists(),'existing tmp target protected'
for row in selected:
    target=Path(row['oldFrozenTmpRoot']);source=Path(row['currentCanonicalRoot']);target.mkdir()
    for item in row['files']:
        assert Path(item['name']).name==item['name'];a=source/item['name'];b=target/item['name']
        assert a.is_file() and not a.is_symlink() and hashlib.sha256(a.read_bytes()).hexdigest()==item['sha256']
        with a.open('rb') as src,b.open('xb') as dst:shutil.copyfileobj(src,dst)
        os.chmod(b,item['mode']);os.utime(b,ns=(item['mtimeNS'],item['mtimeNS']))
        st=b.stat();assert st.st_size==item['bytes'] and st.st_mtime_ns==item['mtimeNS'] and stat.S_IMODE(st.st_mode)==item['mode'] and hashlib.sha256(b.read_bytes()).hexdigest()==item['sha256']
print(json.dumps({'status':'RESTORED_FROZEN_TMP_PATHS_NO_CLOBBER','roots':[r['oldFrozenTmpRoot'] for r in selected],'WorldsStarted':0}))
