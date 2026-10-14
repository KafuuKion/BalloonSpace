"""Restore the exact original handoff; refuses existing extraction destination."""
from pathlib import Path
import tarfile,hashlib,json
r=Path(__file__).resolve().parents[1];a=r/'inputs/BalloonSpace-Donut-full1920-next-native-gates-and-sampled-geometry-r1-20261014.tar.xz';dest=r/'inputs/extracted'
assert a.stat().st_size==8233464 and hashlib.sha256(a.read_bytes()).hexdigest()=='7477183b743917619d2c62ab7cb5aa1125396196b571d99afe13776ee08dc079'
assert not dest.exists(),'refuse existing extraction destination'
with tarfile.open(a) as t:
 members=t.getmembers();assert len(members)==295
 for m in members:
  p=Path(m.name);assert not p.is_absolute() and '..' not in p.parts and (m.isfile() or m.isdir())
 t.extractall(dest,filter='data')
p=dest/'donut-full1920-next-gates-r1';pins=json.loads((p/'HANDOFF-MEMBERS.json').read_text());assert len(pins)==294
for n,v in pins.items():
 b=(p/n).read_bytes();assert len(b)==v['bytes'] and hashlib.sha256(b).hexdigest()==v['sha256'],n
print('Restored and verified 295 members/294 payload pins')
