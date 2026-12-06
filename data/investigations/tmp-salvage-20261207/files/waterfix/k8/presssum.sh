#!/bin/bash
# presssum.sh <outdir>...: visible frames, frames with |spike| >= 4 px, peak px, frames with a >=4 px event in v70-74 / v155-159 / v185-189
for O in "$@"; do
  for f in notes-water notes-air rabbit-cookie-water rabbit-cookie-air; do
    awk -F, -v n="$(basename $O) $f" 'NR>1 && $10=="1" {fr[$1]=1; a=($6<0?-$6:$6); if(a>=4){big[$1]=1; if($5>=70&&$5<=74) c1[$1]=1; if($5>=155&&$5<=159) c2[$1]=1; if($5>=185&&$5<=189) c3[$1]=1}; if(a>pk) pk=a}
      END{printf "%-34s visible %3d >=4px %3d peak %4.1f | v70-74 %3d v155-159 %3d v185-189 %3d\n", n, length(fr), length(big), pk, length(c1), length(c2), length(c3)}' $O/$f.events.csv
  done
done
