"""Explicit exact restore of conserved R34 headless test cache; refuses any existing target."""
from pathlib import Path
import datetime,hashlib,json,os,shutil,stat,tarfile
H=Path(__file__).resolve().parent;ROOT=next(p for p in H.parents if (p/'Package.swift').is_file());m=json.loads((H/'CACHE-CONSERVATION.json').read_text());target=ROOT/'data/build-cache/swiftpm/tasks/native-layer-contact-r34-20261106';assert str(target)==m['originalRoot'];assert not target.exists(),'preserve an existing cache; use separate reviewed restoration if needed'
carrier=H/'raw/r34-cli-cache.tar.xz';assert hashlib.sha256(carrier.read_bytes()).hexdigest()==m['carrierSHA256'];assert shutil.disk_usage(ROOT).free>max(14*1024**3,m['ownOriginalLogicalRetired']+10*1024**3)
rows={r['member']:r for r in m['members']};target.mkdir()
with tarfile.open(carrier,'r:xz') as t:
 members=t.getmembers();assert len(members)==m['memberCount'] and {x.name for x in members}==set(rows)
 for item in members:
  row=rows[item.name];assert item.isfile() and not Path(item.name).is_absolute() and '..' not in Path(item.name).parts and item.size==row['bytes'] and item.mode==row['mode'];p=target/item.name;p.parent.mkdir(parents=True,exist_ok=True)
  with t.extractfile(item) as src,p.open('xb') as dst:shutil.copyfileobj(src,dst)
  os.chmod(p,row['mode']);os.utime(p,ns=(row['mtimeNS'],row['mtimeNS']));assert hashlib.sha256(p.read_bytes()).hexdigest()==row['sha256'] and p.stat().st_mtime_ns==row['mtimeNS'] and stat.S_IMODE(p.stat().st_mode)==row['mode']
print(json.dumps({'status':'RESTORED_EXACT_R34_CLI_CACHE','target':str(target),'members':len(rows),'CoreOrAppBuilt':False,'AppLaunched':False,'atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat()}))
