#!/bin/bash
set -euo pipefail
probe=$1
scorer=$2
repository=$3
output=$4
knobs=${5-}
for sample in bunny treble-left; do
    result="$output/$sample"
    mkdir -p "$result/ol" "$result/vsp"
    if [ "$sample" = bunny ]; then
        settings=(BS_RP_FAMILIES=bunny BS_RP_MOTION=coverstop BS_RP_D_cover=0.4 BS_RP_DIR=1 BS_RP_GRAVITY=1 BS_RP_STOP=0.35 BS_RP_HOLD=60 BS_RP_AFTER=80)
    else
        settings=(BS_RP_FAMILIES=treble BS_RP_MOTION=cover BS_RP_D_cover=0.4 BS_RP_DIR=-1 BS_RP_GRAVITY=0 BS_RP_LEAVE=0.003)
    fi
    nice -n 15 env "${settings[@]}" BS_KNOBS="$knobs" BS_RP_TRACE=1 BS_OUTLINES="$result/ol" "$probe" "$repository" "$result/work" 0.6 0.4 3 0 rpop > "$result/run.log" 2>&1
    nice -n 15 "$scorer" scan "$result/ol/"*.bsol --csv "$result/vsp" > "$result/scan.log"
    rg '^R,|^C,' "$result/run.log" | tail -2
    cat "$result/scan.log"
done
result="$output/feel"
mkdir -p "$result"
nice -n 15 env BS_KNOBS="$knobs" "$probe" "$repository" "$result/work" 0.6 0.4 3 0 feel > "$result/run.log" 2>&1
rg 'rebound heights|drag: lag|height compression' "$result/run.log"
