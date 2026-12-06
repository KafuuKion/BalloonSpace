#!/bin/bash
# sweep.sh <probe> <outdir> <"N list"> <settle-s> <"layouts"> <variant knob strings...>
# One run per (N, layout, variant), P parallel (env P, default 3); trace every 2 s; drag skipped.
# Extra env passed through (BS_SLEEPDIAG etc.).
B=$1; O=$2; NS=$3; S=$4; L=$5; shift 5
R=~/Documents/Dev/BalloonSpace/data/worktrees/pilesleep
mkdir -p $O
jobs=()
for n in $NS; do for l in $L; do for k in "$@"; do
  tag="N$n-L$l-$(echo "${k:-default}" | tr ',=' '_-')"
  jobs+=("$n|$l|$k|$tag")
done; done; done
run() {
  IFS='|' read -r n l k tag <<< "$1"
  if [[ -n "$k" && "$k" != "default" ]]; then export BS_KNOBS="$k"; fi
  BS_DRAG_LAYOUT=$l BS_DRAG_SETTLE=$S BS_DRAG_TRACE=1 BS_DRAG_SKIP=1 BS_DRAG_FLUTTER=1 "$B" "$R" "$O/$tag" 0.6 0.4 3 0 drag$n 2>&1 | grep -v '^{' > "$O/$tag.txt"
  echo "EXIT ${PIPESTATUS[0]}" >> "$O/$tag.txt"
  rm -rf "$O/$tag"
}
export -f run; export B O S R
printf '%s\n' "${jobs[@]}" | xargs -P ${P:-3} -I{} bash -c 'run "$@"' _ {}
echo SWEEPDONE > $O/DONE
