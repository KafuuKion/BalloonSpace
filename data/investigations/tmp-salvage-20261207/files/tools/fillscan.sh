#!/bin/bash
# usage: fillscan.sh <label> <knobs> [families]  -> per family x scenario (cycle injectn inject injecthold injectsave):
# max spike over every inflation-phase frame (any fill), frames > 60 deg, frames with jag > 150, max per-frame jump.
L=$1; K=$2; FAM=${3:-round,heart,donut,bunny,notes,rabbit-cookie,treble}
P=${PROBE:-$TMPDIR/balloonspace-claude/build/release/sidepress-probe}
for SC in cycle injectn inject injecthold injectsave; do
  O=$TMPDIR/balloonspace-claude/sidepress/fs-$L-$SC; rm -rf $O; mkdir -p $O
  ( env BS_KNOBS="$K" BS_REQJ_FAMILIES=$FAM BS_REQJ_SCEN=$SC $P ~/Documents/Dev/BalloonSpace $O 0.6 0.4 3 0 reqj > $O.log 2>&1 || echo "FAIL $SC" ) &
done
wait
python3 - "$L" "$FAM" <<'PY'
import csv,sys,os
L,FAM=sys.argv[1],sys.argv[2].split(',')
T=os.environ['TMPDIR']+'/balloonspace-claude/sidepress'
ph=('npuff','cpuff','rest','nholdpuff','choldpuff','puff','toStd','settle')
for f in FAM:
    out=[]
    for sc in ('cycle','injectn','inject','injecthold','injectsave'):
        p='%s/fs-%s-%s/reqj-%s-%s.csv'%(T,L,sc,f,sc)
        if not os.path.exists(p): out.append('%s -'%sc); continue
        rows=[r for r in csv.DictReader(open(p)) if r['phase'] in ph]
        if not rows: out.append('%s 0rows'%sc); continue
        sp=max(rows,key=lambda r:float(r['spike_deg']))
        n60=sum(1 for r in rows if float(r['spike_deg'])>60)
        j150=sum(1 for r in rows if float(r['jag'])>150)
        mj=max(float(r['jump_mm']) for r in rows)
        out.append('%s %3.0f@%s/%d/%d/%.0f'%(sc[:7],float(sp['spike_deg']),sp['phase'][:5],n60,j150,mj))
    print('%-8s %-6s %s'%(L,f[:6],'  '.join(out)))
print('   (max spike@phase / frames>60 / frames jag>150 / max jump mm)')
PY
