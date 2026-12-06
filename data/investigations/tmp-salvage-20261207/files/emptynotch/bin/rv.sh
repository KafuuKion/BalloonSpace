#!/bin/bash
# rv.sh <bsol> <frame> <v> <out.png> [span_px] [zoom]: render around vertex v
VS=$TMPDIR/balloonspace-claude/tools/visible-spike
B=$1; F=$2; V=$3; O=$4; SP=${5:-60}; Z=${6:-6}
read X Y < <($VS vpos "$B" "$F" "$V")
$VS render "$B" "$F" "$X" "$Y" "$SP" "$O" --zoom "$Z" >/dev/null && echo "$O ($X,$Y)"
