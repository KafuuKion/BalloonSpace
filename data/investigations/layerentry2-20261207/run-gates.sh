#!/bin/bash
# run-gates.sh <newProbe> <step...>: layerentry steps 5-6 gates, one heavy job at a time.
# steps: feel vs-base vs-le1 vs-le2 vcmp rp-base rp-le1 rp-le2 rpsumm ws-base ws-le1 ws-le2 wssumm
# Base probe: $T/p-a3bfac88 (frozen, unchanged code). Output: $T/gates.
T=${TMPDIR%/}/balloonspace-claude/layerentry2
WT=~/Documents/Dev/BalloonSpace/data/worktrees/layerentry2
G=$WT/scripts/dev/gates
export BS_GATE_TMP=$T/gates
mkdir -p $BS_GATE_TMP
BASE=$T/p-a3bfac88
NEW=$1; shift
log() { echo "[$(date +%H:%M) load $(sysctl -n vm.loadavg | cut -d' ' -f2)] $*"; }
for s in "$@"; do
  log "start $s"
  case $s in
    feel)   PROBE=$NEW bash $G/feelknobs.sh "" "layerentry=1" "layerentry=2" > $BS_GATE_TMP/feel-new.txt 2>&1
            PROBE=$BASE bash $G/feelknobs.sh "" > $BS_GATE_TMP/feel-base.txt 2>&1
            cat $BS_GATE_TMP/feel-base.txt $BS_GATE_TMP/feel-new.txt ;;
    vs-base) bash $G/vscore.sh $BASE $BS_GATE_TMP/vs-base "" | tail -1; rm -rf $BS_GATE_TMP/vs-base/ol ;;
    vs-le1)  bash $G/vscore.sh $NEW $BS_GATE_TMP/vs-le1 "layerentry=1" | tail -1; rm -rf $BS_GATE_TMP/vs-le1/ol ;;
    vs-le2)  bash $G/vscore.sh $NEW $BS_GATE_TMP/vs-le2 "layerentry=2" | tail -1; rm -rf $BS_GATE_TMP/vs-le2/ol ;;
    vcmp)    python3 $G/vcmp.py base:$BS_GATE_TMP/vs-base/vsp le1:$BS_GATE_TMP/vs-le1/vsp > $BS_GATE_TMP/vcmp-le1.txt 2>&1
             python3 $G/vcmp.py base:$BS_GATE_TMP/vs-base/vsp le2:$BS_GATE_TMP/vs-le2/vsp > $BS_GATE_TMP/vcmp-le2.txt 2>&1
             grep -h EXIT $BS_GATE_TMP/vs-*/log*.txt | sort | uniq -c ;;
    rp-base) bash $G/matrix.sh rpop $BASE $BS_GATE_TMP/rp-base "" | tail -1 ;;
    rp-le1)  bash $G/matrix.sh rpop $NEW $BS_GATE_TMP/rp-le1 "layerentry=1" | tail -1 ;;
    rp-le2)  bash $G/matrix.sh rpop $NEW $BS_GATE_TMP/rp-le2 "layerentry=2" | tail -1 ;;
    rpsumm)  for v in base le1 le2; do python3 $G/rpop-summ.py $BS_GATE_TMP/rp-$v > $BS_GATE_TMP/rpsumm-$v.txt 2>&1; done
             grep -h EXIT $BS_GATE_TMP/rp-*/m-*.err | sort | uniq -c ;;
    ws-base) bash $G/matrix.sh wsweep $BASE $BS_GATE_TMP/ws-base "" | tail -1 ;;
    ws-le1)  bash $G/matrix.sh wsweep $NEW $BS_GATE_TMP/ws-le1 "layerentry=1" | tail -1 ;;
    ws-le2)  bash $G/matrix.sh wsweep $NEW $BS_GATE_TMP/ws-le2 "layerentry=2" | tail -1 ;;
    wssumm)  for v in base le1 le2; do python3 $G/wsweep-summ.py $BS_GATE_TMP/ws-$v > $BS_GATE_TMP/wssumm-$v.txt 2>&1; done
             grep -h EXIT $BS_GATE_TMP/ws-*/m-*.err | sort | uniq -c ;;
    *) log "unknown step $s"; exit 2 ;;
  esac
  log "done $s"
done
