#!/bin/bash
# Compose before/after videos from reqj frames. Run from scratch-M.
set -e
FF=/opt/homebrew/bin/ffmpeg
OUT=$TMPDIR/balloonspace-claude/videos
mkdir -p labels parts "$OUT"
label() { magick -size 600x28 "xc:$2" -fill white -font /System/Library/Fonts/Supplemental/Arial.ttf -pointsize 17 -annotate +8+20 "$3" "labels/$1.png"; }
label before '#5a2a2a' 'BEFORE (current line, no gas load)'
label after '#1f4d2b' 'AFTER (held gas load on the free membrane)'
label b0 '#5a2a2a' 'BEFORE  neck softness 0'
label b100 '#5a2a2a' 'BEFORE  neck softness 100'
label a0 '#1f4d2b' 'AFTER  neck softness 0'
label a100 '#1f4d2b' 'AFTER  neck softness 100'
FAMS="round heart donut bunny notes rabbit-cookie treble"
enc="-c:v libx264 -pix_fmt yuv420p -crf 23 -preset veryfast"
: > parts/sq.txt; : > parts/soft.txt; : > parts/cyc.txt
for f in $FAMS; do
  $FF -v error -y -framerate 30 -i frames-before/$f-hsqz/%05d.png -framerate 30 -i frames-after/$f-hsqz/%05d.png \
      -loop 1 -i labels/before.png -loop 1 -i labels/after.png \
      -filter_complex "[2][0]vstack=shortest=1[b];[3][1]vstack=shortest=1[a];[b][a]hstack=shortest=1" $enc parts/sq-$f.mp4
  echo "file 'sq-$f.mp4'" >> parts/sq.txt
  $FF -v error -y -framerate 30 -i frames-before/$f-hsqz0/%05d.png -framerate 30 -i frames-before/$f-hsqz100/%05d.png \
      -framerate 30 -i frames-after/$f-hsqz0/%05d.png -framerate 30 -i frames-after/$f-hsqz100/%05d.png \
      -loop 1 -i labels/b0.png -loop 1 -i labels/b100.png -loop 1 -i labels/a0.png -loop 1 -i labels/a100.png \
      -filter_complex "[4][0]vstack=shortest=1[p];[5][1]vstack=shortest=1[q];[6][2]vstack=shortest=1[r];[7][3]vstack=shortest=1[s];[p][q]hstack=shortest=1[top];[r][s]hstack=shortest=1[bot];[top][bot]vstack=shortest=1" $enc parts/soft-$f.mp4
  echo "file 'soft-$f.mp4'" >> parts/soft.txt
  $FF -v error -y -framerate 60 -i frames-before/$f-cycle/%05d.png -framerate 60 -i frames-after/$f-cycle/%05d.png \
      -loop 1 -framerate 60 -i labels/before.png -loop 1 -framerate 60 -i labels/after.png \
      -filter_complex "[2][0]vstack=shortest=1[b];[3][1]vstack=shortest=1[a];[b][a]hstack=shortest=1,fps=30" $enc parts/cyc-$f.mp4
  echo "file 'cyc-$f.mp4'" >> parts/cyc.txt
done
$FF -v error -y -f concat -safe 0 -i parts/sq.txt -c copy "$OUT/reqjM-heldsqueeze-before-after.mp4"
$FF -v error -y -f concat -safe 0 -i parts/soft.txt -c copy "$OUT/reqjM-necksoftness-0-100-before-after.mp4"
$FF -v error -y -f concat -safe 0 -i parts/cyc.txt -c copy "$OUT/reqjM-neck-states-cycle-before-after-2x.mp4"
ls -la "$OUT"/reqjM-*
