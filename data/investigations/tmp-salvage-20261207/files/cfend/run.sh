#!/bin/bash
cd ~/Documents/Dev/BalloonSpace
S=scripts/dev/gates
bash $S/ident-g.sh cfend /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/mainprobe-frozen/p-3e703e53 /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/treble-edge/p-cfend > /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/ident.txt 2>&1 &
bash $S/matrix.sh wsweep /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/mainprobe-frozen/p-3e703e53 /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/ws-base "" > /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/ws-base.log 2>&1 &
bash $S/matrix.sh wsweep /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/treble-edge/p-cfend /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/ws-new "" > /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/ws-new.log 2>&1 &
wait
echo "wave1 $(date +%H:%M) $(tail -1 /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/ident.txt)" >> /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/progress
bash $S/matrix.sh rpop /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/mainprobe-frozen/p-3e703e53 /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/rp-base "" > /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/rp-base.log 2>&1 &
bash $S/matrix.sh rpop /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/treble-edge/p-cfend /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/rp-new "" > /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/rp-new.log 2>&1 &
for v in base:/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/mainprobe-frozen/p-3e703e53 new:/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/treble-edge/p-cfend; do l=${v%%:*}; p=${v#*:}
  ( env BS_WS_FAMILIES=round,heart,treble,notes BS_WS_MOTION=edge BS_WS_DIR=1 BS_WS_X=2.05 BS_WS_TRAVEL=0.005,0.01,0.02,0.05,0.1,0.2 BS_WS_HEIGHT=full BS_WS_GRAVITY=0,1 $p ~/Documents/Dev/BalloonSpace /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/o-slow-$l 0.6 0.4 3 0 wsweep > /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/slow-$l.csv 2> /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/slow-$l.err; rm -rf /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/o-slow-$l ) &
done
wait
echo "GATESDONE $(date +%H:%M)" >> /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/cfend/progress
