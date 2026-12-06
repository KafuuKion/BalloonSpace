#!/bin/bash
# usage: seamgrid.sh <label> <knobs>  -> side press (round+heart) and gdonut press over gap 0.6/0.65/0.7/0.75/0.8
# x speed 0.3/0.4/0.5: seam jag mean/max, overlap, per run; then averages per scene. Runs 6 at a time.
L=$1; K=$2
P=${PROBE:-$TMPDIR/balloonspace-claude/build/release/sidepress-probe}
O=/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/pilenap/sg/sg-$L; rm -rf $O; mkdir -p $O
jobs=()
for scene in heart gdonut-press; do for g in 0.6 0.65 0.7 0.75 0.8; do for v in 0.3 0.4 0.5; do jobs+=("$scene $g $v"); done; done; done
run() { set -- $1; d=$O/$1-$2-$3; mkdir -p $d; BS_KNOBS="$K" $P ~/Documents/Dev/BalloonSpace/data/worktrees/pilenap $d $2 $3 3 0.42 $1 > $d.log 2>&1; }
i=0
for j in "${jobs[@]}"; do run "$j" & i=$((i+1)); if [ $((i % ${SGP:-4})) -eq 0 ]; then wait; fi; done
wait
python3 - "$O" "$L" <<'PY'
import re,sys,os,glob,collections
O,L=sys.argv[1],sys.argv[2]
agg=collections.defaultdict(list)
for f in sorted(glob.glob(O+'/*.log')):
    t=open(f).read(); n=os.path.basename(f)[:-4]
    m=re.search(r'seam jag \(hold\) mean ([0-9.]+) mm, max ([0-9.]+) mm over (\d+)',t)
    o=re.search(r'peak overlap of the snapshot outer loops (\d+) pt2',t)
    jn=re.search(r'frames with a centroid jump > 10 pt: (\d+)',t); jm=re.search(r'max per-frame centroid jump ([0-9.]+) m',t)
    if not m: print(L,n,'NO SEAM LINE'); continue
    scene=n.split('-')[0]
    agg[scene].append((float(m.group(1)),float(m.group(2)),int(m.group(3)),int(o.group(1)) if o else -1,int(jn.group(1)) if jn else -1,float(jm.group(1))*1000 if jm else -1))
for s,v in agg.items():
    mm=sum(x[0]*x[2] for x in v)/max(sum(x[2] for x in v),1)
    print('%-6s %-7s runs %2d  sample-weighted mean %.2f  mean of means %.2f  mean of max %.2f  worst max %.2f  overlap>0 runs %d (max %d pt2)  runs with jump>10pt %d, worst jump %.0f mm  per-run means %s'%(
        L,s,len(v),mm,sum(x[0] for x in v)/len(v),sum(x[1] for x in v)/len(v),max(x[1] for x in v),sum(1 for x in v if x[3]>0),max(x[3] for x in v),sum(1 for x in v if x[4]>0),max(x[5] for x in v),
        ' '.join('%.1f'%x[0] for x in v)))
PY
