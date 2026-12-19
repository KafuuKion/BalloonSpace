import csv
import math
from pathlib import Path
import re
import sys

sys.path.insert(0,'scripts/dev/visible-spike/mouth')
from bsol import read


def report(parent):
    print(parent.name)
    for case in ('bunny', 'treble-left'):
        base=parent/case
        with next((base/'vsp').glob('*.events.csv')).open() as f:
            rows=[r for r in csv.DictReader(f) if r['visible']=='1']
        attacked={r['frame'] for r in rows}
        release=[r for r in rows if r['phase'] in ('leave','after')]
        if case=='treble-left': release=[r for r in release if int(r['frame'])>=206]
        peak=max(release,key=lambda r:float(r['standoff_px']),default=None)
        events=len({r['frame'] for r in release})
        print(case,'total visible frames',len(attacked),'release visible frames',events,
              'visible peak @', (peak['standoff_px'],peak['area_px2'],peak['frame'],peak['v']) if peak else None)
        d=read(next((base/'ol').glob('*.bsol'))); frames=d['frames']; a,b=d['nozzle'][0],d['nozzle'][-1]
        since=71 if case=='bunny' else 206
        velocities=[]
        for prev,frame in zip(frames,frames[1:]):
            if frame['n']<since or frame['n']-prev['n']!=1:
                continue
            dt=frame['t']-prev['t']; x,y=frame['pts'],prev['pts']
            vals=[(abs(x[i][1]-y[i][1])/dt,i) for i in (a,b)]
            velocities.append((*max(vals),frame['n']))
        print(case,'root peak sampled vertical speed m/s, vertex, frame =',max(velocities))
        msgs=(base/'run.log').read_text().splitlines()
        crossings=[(int(m.group(2)),int(m.group(1))) for l in msgs if (m:=re.search(r' f(\d+) .* selfX (\d+)$',l)) and int(m.group(1))>=since]
        print(case,'release sampled crossings max, first peak frame, frames with crossings',max(x[0] for x in crossings),
              min(n for x,n in crossings if x==max(z[0] for z in crossings)),sum(x>0 for x,_ in crossings))
    for l in (parent/'feel'/'run.log').read_text().splitlines():
        if 'rebound heights' in l or 'height compression' in l:
            print(l)

for arg in sys.argv[1:]:
    report(Path(arg))
