#!/usr/bin/env bash
# final.sh: probe build (frozen/final-probe) in parallel with the WaterPuffReproTests run on the final code
W=/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T/balloonspace-claude/wetsettle
( cd ~/Documents/Dev/BalloonSpace/data/worktrees/wetsettle && SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build -c release --product sidepress-probe --scratch-path $W/build -j 3 > $W/logs/finalbuild.log 2>&1; e=$?; echo "exit=$e" >> $W/logs/finalbuild.log
  [ $e = 0 ] && cp $W/build/release/sidepress-probe $W/frozen/final-probe && echo FROZEN >> $W/logs/finalbuild.log ) &
$W/bin/run_filter.sh final-wpr 'WaterPuffReproTests' testbase &
wait
echo FINALDONE >> $W/logs/final.progress
