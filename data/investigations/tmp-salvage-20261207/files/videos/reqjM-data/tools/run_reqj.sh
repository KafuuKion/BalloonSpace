#!/bin/bash
# usage: run_reqj.sh <probe> <outdir> <scenarios> [framesdir]
# runs every family as its own process (PAR at a time), outputs to <outdir>/<family>/
probe=$1; outdir=$2; scen=$3; frames=$4
repo=~/Documents/Dev/BalloonSpace/.claude/worktrees/agent-a7301ab048f09a218
fams=${FAMS:-"round heart donut bunny notes rabbit-cookie treble"}
mkdir -p "$outdir"
run1() {
  fam=$1
  mkdir -p "$outdir/$fam"
  if [ -n "$frames" ]; then
    BS_FRAMES="$frames" BS_REQJ_FAMILIES=$fam BS_REQJ_SCEN=$scen "$probe" "$repo" "$outdir/$fam" 0.6 0.4 3 0 reqj > "$outdir/$fam/log.txt" 2>&1
  else
    BS_REQJ_FAMILIES=$fam BS_REQJ_SCEN=$scen "$probe" "$repo" "$outdir/$fam" 0.6 0.4 3 0 reqj > "$outdir/$fam/log.txt" 2>&1
  fi
}
export -f run1; export probe outdir scen frames repo
printf "%s\n" $fams | xargs -P ${PAR:-4} -I{} bash -c 'run1 {}'
echo DONE
