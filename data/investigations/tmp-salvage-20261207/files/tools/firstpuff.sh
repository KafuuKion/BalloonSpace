#!/bin/bash
# usage: firstpuff.sh <label> <knobs> [families] [scen]  -> first puff from empty (t 4.0-4.6 s): max spike beyond the
# authored outline of the same area, frames over 60 degrees, max per-frame vertex jump; plus the whole run's
# fill-phase spike max (fill >= 0.2) for side effects.
L=$1; K=$2; FAM=${3:-donut,bunny,notes,rabbit-cookie,treble}; SC=${4:-injectn}
P=$TMPDIR/balloonspace-claude/build/release/sidepress-probe; O=$TMPDIR/balloonspace-claude/sidepress/fp-$L
rm -rf $O; mkdir -p $O
env BS_KNOBS="$K" BS_REQJ_FAMILIES=$FAM BS_REQJ_SCEN=$SC $P ~/Documents/Dev/BalloonSpace $O 0.6 0.4 3 0 reqj > $O.log 2>&1 || { echo FAIL; tail -3 $O.log; }
python3 - $O $SC $FAM "$L" <<'PY'
import csv,sys,os
O,SC,FAM,L=sys.argv[1],sys.argv[2],sys.argv[3].split(','),sys.argv[4]
out=[]
for f in FAM:
    rows=list(csv.DictReader(open(os.path.join(O,'reqj-%s-%s.csv'%(f,SC)))))
    fp=[r for r in rows if r['phase'] in ('npuff','cpuff','toStd','puff') and 4.0<float(r['t'])<4.6]
    sp=max(float(r['spike_deg']) for r in fp); n=sum(1 for r in fp if float(r['spike_deg'])>60)
    mj=max(float(r['jump_mm']) for r in fp)
    late=[float(r['spike_deg']) for r in rows if r['phase'] in ('npuff','cpuff','rest','toStd','puff') and float(r['fill'])>=0.2]
    out.append('%s %3.0f/%d/%4.1f/%2.0f'%(f[:5],sp,n,mj,max(late) if late else -1))
print('%-10s'%L,'  '.join(out),'   (first-puff spike/frames>60/jump mm/later spike)')
PY
