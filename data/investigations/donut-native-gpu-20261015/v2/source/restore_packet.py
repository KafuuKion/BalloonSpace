from pathlib import Path
import json,hashlib,tarfile
r=Path(__file__).resolve().parents[1];a=r/'inputs/BalloonSpace-Donut-native-v2-followup-reviewed-plan-r1-20261014.tar.xz';d=r/'inputs/extracted';assert not d.exists(),'refuse existing extraction destination'
assert a.stat().st_size==2157216 and hashlib.sha256(a.read_bytes()).hexdigest()=='53871e1cf098c1dcec8ade063cb59f2684fa049888d9db335dad5de9c1ae2170'
with tarfile.open(a) as t:
 ms=t.getmembers();assert len(ms)==463
 for m in ms:assert not Path(m.name).is_absolute() and '..' not in Path(m.name).parts and (m.isfile() or m.isdir())
 t.extractall(d,filter='data')
p=d/'donut-native-v2-followup-packet-r1';pins=json.loads((p/'REVIEW-PAYLOADS.json').read_text());assert len(pins)==462
for n,v in pins.items():
 b=(p/n).read_bytes();assert len(b)==v['bytes'] and hashlib.sha256(b).hexdigest()==v['sha256'],n
print('Verified463members/462payloads')
