from pathlib import Path
import sys,json,tarfile,subprocess,datetime,os,importlib.util
ROOT=Path('data/investigations/donut-native-gpu-20261015/v2').resolve()
REPORT=Path('data/investigations/storage-consolidation-20261014/report/donut-postrelease-storage/v2-review').resolve()
spec=importlib.util.spec_from_file_location('restore',ROOT/'source/restore_postrelease.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
old=REPORT/'body-restore-test'/ROOT.name
assert (old/'inputs/extracted').exists()
allmeta={}; keep={}; delta=[]
for p in [ROOT]+sorted(ROOT.rglob('*')):
 n=str(p.relative_to(ROOT));v=m.metadata(p);allmeta[n]=v
 parts=Path(n).parts
 if parts and parts[0]=='preservation':continue
 if '__pycache__' in parts:continue
 if parts and parts[0]=='build':
  if n not in ['build'] and not any(n==x or n.startswith(x+'/') for x in ['build/v2-kernel-host','build/v2-kernel-host.dSYM']):continue
 keep[n]=v
 if v['type']=='file' and (not (old/n).is_file() or m.digest(old/n)!=v['sha256']):delta.append(n)
(REPORT/'inventory-before.json').write_text(json.dumps(allmeta,sort_keys=True,indent=2)+'\n')
meta=ROOT/'preservation/POSTRELEASE-METADATA.json';meta.write_text(json.dumps(keep,sort_keys=True,indent=2)+'\n')
arc=ROOT/'preservation/donut-v2-postrelease-metadata-20261014.tar.xz'
with arc.open('xb') as out:
 proc=subprocess.Popen(['xz','-9','-T1','-c'],stdin=subprocess.PIPE,stdout=out)
 with tarfile.open(fileobj=proc.stdin,mode='w|') as t:
  t.add(meta,arcname='POSTRELEASE-METADATA.json',recursive=False)
  for n in delta:t.add(ROOT/n,arcname=ROOT.name+'/'+n,recursive=False)
 proc.stdin.close();assert proc.wait()==0
names=['BalloonSpace-Donut-native-v2-operation-model-failure-20261014.tar.xz','donut-v2-postrelease-metadata-20261014.tar.xz','BalloonSpace-Donut-native-v2-operation-failure-closeout-20261014.tar.xz']
seals={n:{'bytes':(ROOT/'preservation'/n).stat().st_size,'sha256':m.digest(ROOT/'preservation'/n)} for n in names}
(ROOT/'preservation/POSTRELEASE-ARCHIVES.json').write_text(json.dumps(seals,indent=2)+'\n')
summary={'utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'inventoryPaths':len(allmeta),'inventoryFiles':sum(v['type']=='file' for v in allmeta.values()),'inventoryFileBytes':sum(v.get('bytes',0) for v in allmeta.values()),'preservedCurrentPaths':len(keep),'preservedCurrentFiles':sum(v['type']=='file' for v in keep.values()),'supplementDeltaFiles':delta,'supplementDeltaBytes':sum(keep[n]['bytes'] for n in delta),'supplement':seals[names[1]],'metadataManifestSHA256':m.digest(meta),'bodyAndMetadataInventorySHA256':m.digest(REPORT/'inventory-before.json'),'cacheClassification':'SDK module cache is reproducible from exact kernel compiler command and toolchain receipt. Active primitive block is deterministically reproducible from bounded-block-analysis frame/primitive recipes and prepare_block.py source pins. Exact GPU executable/dSYM values are conserved and actually restored. No GPU/build/host-model workloads repeated.'}
(REPORT/'conservation-plan.json').write_text(json.dumps(summary,indent=2)+'\n');print(json.dumps({k:v for k,v in summary.items() if k!='supplementDeltaFiles'}))
