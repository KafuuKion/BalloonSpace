#!/bin/bash
# batch.sh <probe> <label:knobs>...: vs.sh for each label in parallel; logs $N/gates/vs-<label>.log
N=$TMPDIR/balloonspace-claude/neckspike
P=$1; shift
for spec in "$@"; do
  L=${spec%%:*}; K=${spec#*:}
  $N/tools/vs.sh $P $N/gates/vs-$L "$K" > $N/gates/vs-$L.log 2>&1 &
done
wait
echo BATCHDONE $(date +%H:%M)
