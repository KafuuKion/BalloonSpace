#!/bin/bash
set -eu
base=${TMPDIR:-/tmp}/bs-dec12-retreat
p1=${TMPDIR:-/tmp}/bs-dec12-shared/p1
p2=${1:?pass the frozen p2 probe path}
repo=${2:?pass the BalloonSpace checkout}
mkdir -p "$base"
out=$(mktemp -d "$base/p2-verify.XXXXXX")
printf '%s\n' "$out" > "$base/p2-current-run.txt"
printf 'receipt %s\n' "$out"
shasum -a 256 "$p1" "$p2" > "$out/probe-sha256.txt"

quick() {
    local shape=$1 depth=$2 motion=$3 speed=$4 knobs=$5 suffix=$6
    local tag="ordinary-$shape-$motion-$suffix"
    local code=0
    BS_KNOBS="$knobs" BS_WGONE_FAMILIES="$shape" BS_WGONE_DEPTH="$depth" BS_WGONE_MOVE="$speed" \
        BS_WGONE_SIDE=0 nice -n 15 "$p2" "$repo" "$out/$tag" 0.6 0.4 3 0 wgone \
        > "$out/$tag.log" 2>&1 || code=$?
    printf '%s\t%s\n' "$tag" "$code" >> "$out/exit.tsv"
    rg --no-filename ' (top|side): ' "$out/$tag.log" || true
}

cross() {
    local binary=$1 label=$2 shape=$3 motion=$4 gravity=$5 arc=$6
    local tag="cross-$motion-$label"
    local code=0
    BS_KNOBS= BS_RP_FAMILIES="$shape" BS_RP_MOTION="$motion" BS_RP_D_lid=0.02 BS_RP_D_squeeze2=0.02 \
        BS_RP_FRAC=0.25 BS_RP_STOP=0.25 BS_RP_GRAVITY="$gravity" BS_RP_DIR=1 \
        BS_RP_HOLD=60 BS_RP_AFTER=65 BS_RP_LEAVE="$arc" BS_RP_TRACE=1 \
        nice -n 15 "$binary" "$repo" "$out/$tag" 0.6 0.4 3 0 rpop \
        > "$out/$tag.log" 2>&1 || code=$?
    printf '%s\t%s\n' "$tag" "$code" >> "$out/exit.tsv"
    rg --no-filename '^[CR],(bunny|round),' "$out/$tag.log" || true
}

for shape in bunny round; do
    case "$shape" in
        bunny) depth=0.055 ;;
        round) depth=0.075 ;;
    esac
    quick "$shape" "$depth" fast 1.5 '' default
    quick "$shape" "$depth" gone '' '' default
    quick "$shape" "$depth" slow 0.10 '' default
    quick "$shape" "$depth" fast 1.5 wgone=1 legacy
 done

for version in p2 p1; do
    if test "$version" = p2; then binary="$p2"; else binary="$p1"; fi
    cross "$binary" "$version" bunny lid 1 0.08
    cross "$binary" "$version" round squeeze2stop 0 0.08
 done
