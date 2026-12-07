#!/bin/bash
# neckspike step 5: candidate-on gates on the current probe (default side reused from the salvaged 2db9faf2 baseline,
# bit-identical by ident-g). One heavy job at a time.
R=~/Documents/Dev/BalloonSpace
G=$R/scripts/dev/gates
P=$TMPDIR/balloonspace-claude/main/frozen/p-dryfix2
K="bendlim=120,bendlimover=0,bendlimscope=2"
N=$TMPDIR/balloonspace-claude/main/neck5
export BS_GATE_TMP=$N
mkdir -p $N
cd $R
echo "START $(date +%H:%M) probe $P knobs $K"
echo "== feel $(date +%H:%M)"
PROBE=$P bash $G/feelknobs.sh "" "$K" > $N/feel.txt 2>&1; cat $N/feel.txt
echo "== vscore on $(date +%H:%M)"
bash $G/vscore.sh $P $N/vs-on "$K" > $N/vs-on.out 2>&1; tail -1 $N/vs-on.out
rm -rf $N/vs-on/ol
python3 $G/vcmp.py on:$N/vs-on/vsp > $N/vcmp-on.txt 2>&1; tail -1 $N/vcmp-on.txt
echo "== rpop on $(date +%H:%M)"
bash $G/matrix.sh rpop $P $N/rp-on "$K" > $N/rp-on.out 2>&1; tail -1 $N/rp-on.out
python3 $G/rpop-summ.py $N/rp-on > $N/rpop-on.summ.txt 2>&1; tail -1 $N/rpop-on.summ.txt
echo "== wsweep on $(date +%H:%M)"
bash $G/matrix.sh wsweep $P $N/ws-on "$K" > $N/ws-on.out 2>&1; tail -1 $N/ws-on.out
python3 $G/wsweep-summ.py $N/ws-on > $N/wsweep-on.summ.txt 2>&1; tail -3 $N/wsweep-on.summ.txt
echo "== seam on $(date +%H:%M)"
O=$N/seam/sg-on; rm -rf $O; mkdir -p $O
jobs=()
for scene in heart gdonut-press; do for g in 0.6 0.65 0.7 0.75 0.8; do for v in 0.3 0.4 0.5; do jobs+=("$scene $g $v"); done; done; done
run() { set -- $1; d=$O/$1-$2-$3; mkdir -p $d; BS_KNOBS="$K" $P $R $d $2 $3 3 0.42 $1 > $d.log 2>&1; rm -rf $d; }
i=0
for j in "${jobs[@]}"; do run "$j" & i=$((i+1)); if [ $((i % 3)) -eq 0 ]; then wait; fi; done
wait
python3 - "$O" on > $N/seam-on.txt <<'PY'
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
cat $N/seam-on.txt
echo "ALLDONE $(date +%H:%M)"
