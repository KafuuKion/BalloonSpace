#!/bin/bash
cd ~/Documents/Dev/BalloonSpace
S=scripts/dev/gates
bash $S/ident-g.sh rcvease-off /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/mainprobe-frozen/p-b25b1d8a /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/p-rcv > /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/ident.txt 2>&1 &
bash $S/matrix.sh wsweep /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/p-rcv /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/ws-on "rcvease=1" > /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/ws-on.log 2>&1 &
bash $S/matrix.sh rpop /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/p-rcv /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/rp-on "rcvease=1" > /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/rp-on.log 2>&1 &
for k in off:"" on:rcvease=1; do l=${k%%:*}; kn=${k#*:}
  ( env BS_KNOBS="$kn" BS_WS_FAMILIES=round,heart,treble,notes BS_WS_MOTION=edge BS_WS_DIR=1 BS_WS_X=2.05 BS_WS_TRAVEL=0.005,0.01,0.02,0.05,0.1,0.2 BS_WS_HEIGHT=full BS_WS_GRAVITY=0,1 BS_OUTLINES=/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/ol-slow-$l /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/p-rcv ~/Documents/Dev/BalloonSpace /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/o-slow-$l 0.6 0.4 3 0 wsweep > /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/slow-$l.csv 2> /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/slow-$l.err; rm -rf /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/o-slow-$l ) &
done
wait
echo "DONE $(date +%H:%M) $(tail -1 /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/ident.txt)" >> /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/rcvease/progress
