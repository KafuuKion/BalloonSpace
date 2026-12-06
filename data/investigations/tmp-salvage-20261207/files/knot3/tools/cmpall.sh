#!/bin/bash
# cmpall.sh label:vspdir ... -> mechanism-A table and vcmp totals line
K=$TMPDIR/balloonspace-claude/knotneedle
python3 $K/tools/mechA.py "$@"
python3 $K/tools/vcmp.py "$@" | tail -1
