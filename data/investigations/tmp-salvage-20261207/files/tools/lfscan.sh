#!/bin/bash
# usage: lfscan.sh <label> <knobs> [families] [scen]  -> per-family: lobe order summary, max spike during the scenario
L=$1; K=$2; FAM=${3:-notes}; SC=${4:-injectn}
P=$TMPDIR/balloonspace-claude/build/release/sidepress-probe; O=$TMPDIR/balloonspace-claude/sidepress/lf-$L
rm -rf $O; mkdir -p $O
env BS_KNOBS="$K" BS_REQJ_FAMILIES=$FAM BS_REQJ_SCEN=$SC ${FRAMES:+BS_FRAMES=$O/frames} $P ~/Documents/Dev/BalloonSpace $O 0.6 0.4 3 0 reqj > $O.log 2>&1 || { echo FAIL; tail -3 $O.log; }
for f in $(echo $FAM | tr ',' ' '); do
python3 - $O/reqj-$f-$SC.csv $f <<'PY'
import csv,sys
rows=list(csv.DictReader(open(sys.argv[1]))); fam=sys.argv[2]
names=[n for n in ['p_LH','p_LS','p_BL','p_BR','p_RS','p_RH'] if n in rows[0]] or ['p_nearNoz','p_nearInj']
fill=[r for r in rows if r['phase'] in ('npuff','cpuff','rest','nholdpuff','choldpuff','puff','toStd')]
base=[float(r['spike_deg']) for r in rows if r['phase'] in ('settle',)]
late=[r for r in fill if float(r['fill'])>=0.2] or fill
sp=max(late,key=lambda r:float(r['spike_deg']))
n90=sum(1 for r in late if float(r['spike_deg'])>90); n60=sum(1 for r in late if float(r['spike_deg'])>60)
def ordspread(names):
    cross={}
    for r in fill:
        for n in names:
            if n not in cross and float(r[n])>=0.5: cross[n]=float(r['t'])
    order=' > '.join('%s %.2f'%(n[2:],cross[n]) for n in sorted(cross,key=cross.get))
    spread=max(max(float(r[n]) for n in names)-min(float(r[n]) for n in names) for r in fill)
    return order,spread
order,spread=ordspread(names)
lnames=['l_'+n[2:] for n in names if 'l_'+n[2:] in rows[0]]
if lnames:
    lo,ls=ordspread(lnames)
    print('  stretch order: %s | max stretch spread %.2f | end %s'%(lo,ls,' '.join('%.2f'%float(rows[-1][n]) for n in lnames)))
jag150=sum(1 for r in rows if float(r['jag'])>150); sp150=sum(1 for r in rows if float(r['spike_deg'])>150)
print('jag>150 frames %d, spike>150 frames (all fills) %d'%(jag150,sp150))
print('%-13s 0.5-order: %s | max lobe spread %.2f | spike(fill>=0.2) max %.0f deg (v %s, t %s, %s) frames>60:%d >90:%d of %d, settle %.0f, end %s'%(fam,order,spread,float(sp['spike_deg']),sp['spikeI'],sp['t'],sp['phase'],n60,n90,len(late),max(base) if base else -1, ' '.join('%.2f'%float(rows[-1][n]) for n in names)))
PY
done
