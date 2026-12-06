# Thread AT (rcjump) resume notes
Worktree: ~/Documents/Dev/BalloonSpace/data/worktrees/rcjump (branch claude/2d-rcjump from 2db9faf2)
Tmp: $TMPDIR/balloonspace-claude/rcjump
Base probe frozen: frozen/p-2db9faf2 (19:43)
Task: forced-retreat recovery pop (recoveryRetreatEasesOut): recovered-frame jump + ease-out spikes.
## State
- 19:43 base frozen. Next: add BS_WS_STAGE dump in WindowSweep.swift, find which pass moves the outline in the recovered frame.
- 19:48 stage dump (probe knob BS_WS_STAGE=<label>:<k0>-<k1>, new in WindowSweep.swift; frozen/p-stage1, out stage/*.txt):
  recovered frame Treble g0 0.02 (k37) rec s0: 1.6限幅 holds prediction+membrane, then 3面积后 moves up to 117 mm (area 0.18->1.07),
  4边后 140 mm, 6兜底后 118 mm, 6.7墙隙 75 mm; frame ends at area 0.76, centroid 121 mm. Round g1 0.1 (k15) same pattern.
  => passes after the pre-wall bound move the outline. Rule tried: same bound again after the last position pass
  (PhysicsWorld.recoveryRetreatBoundsWholeSubstep, knob rcvend, with rcvease=1).
- 19:50 spike attribution (notes/jump.py on rcvease 18:58 data): of +43 outward frames with rcvease, +38 come AFTER the
  21-frame speed-limit window (Round/Heart rolling on the floor in front layer, knot v1/v197 pressed into a needle = the
  known default knot-needle spike); inward +13 are in the recovered frame + window (Notes g0 eased inflation notches).
- slow-set runs: slow/run.sh <probe> <tag> <knobs> -> slow/<tag>.csv, ol-<tag>, vsp-<tag>, scan-<tag>.txt
  summary: python3 notes/jump.py slow/<tag>.csv slow/ol-<tag> slow/vsp-<tag>
- 19:55-20:05 variants of knob rcvend (PhysicsWorld.recoveryRetreatSubstepBound, with rcvease=1), frozen p-end1/p-end2/p-end3:
  1 = vertex bound before walls + after last pass: jump 8-13 mm (vertex 15 mm), but inward-new notches 126->160 (crushed
      outline held ~15 frames), Notes g0 release pop 30-35 mm when the 0.35 s limit ends (pre-wall bound absorbs the wall reaction).
  2 = vertex bound after last pass only: same spikes (160), release pop 23-29 mm.
  3 = translation-only bound after last pass + display walls re-projected: running (slow/end3).
- census: python3 notes/census.py slow/vsp-<tag>...  base-off 378/113, base-on 421/126, end1 427/160, end2 426/160
- 20:16 knob rcvscale (PhysicsWorld.recoveryRetreatBoundScale) with rcvend=1 (p-end5): scale 2 -> vertex 30 mm/frame,
  centroid jump 14-59 mm, census 425/136, release pop gone (<=11 mm); scale 4 -> vertex 60, jump 17-103, census 422/126 (=base-on).
  end3 (translation only): census 409/106 (best) but jump 38-195 mm (re-inflation against the wall moves the area centroid
  by half the regained width; wall re-projection undoes the translation clamp).
- outward +40 over base-off in every eased variant = 'later' frames: Round/Heart resting/rolling on the floor in front layer
  with the knot needle (v1 / v197, floor contact), same vertex as their resting 'before' frames; not the ease itself.
- 20:23 mode 4 (rcvend=4, split bound: loop-mean part at cap x rcvscale, local rest at x rcvlocal (3)) building (build-6).
- 20:35 m2fd (end-only bound at 40 mm/frame) best: census 403/117 (base-off 380/113 incl. split, base-on 423/127),
  recovered-frame vertex 40 mm, no release pop. 40 non-recovered cases byte-identical CSV rows.
- 20:40 COMMIT ca51131a: PhysicsWorld.recoveryRetreatEasesOutAfterPasses (off; knob rcvend=1): bound after the last
  position pass at settings.maxFrameDisplacement/substeps; skips the pre-wall bound for recovery retreats. Probe BS_WS_STAGE,
  trace 'recovered'. New test CollapsedFrameEndTests.recoveredFrameDoesNotJumpWithBoundAfterPasses. Experiments diff:
  notes/experiments-modes1-4.diff. Frozen p-ca51131a.
- 20:41 running: ident-g (gates/ident-rcend-off.txt), slow final (slow/final*), tests (notes/tests-1.log, testbase scratch).
  Next: feelknobs (rcvend=1), matrix wsweep+rpop with rcvend=1 vs base summaries, vscore with rcvend=1 vs base.
- 20:43 ident-g p-2db9faf2 vs p-ca51131a (option off): ALL IDENTICAL (gates/ident-rcend-off.txt).
- 20:44 feel off and rcvend=1: 37.1/18.5/15.6/13.0 mm, lag 19.2 max 28.7, overshoot 67.9, compression 27.9 (gates/feel.txt).
- slow final (rcvend=1 on p-ca51131a) = m2fd: census 403/117; recovered-frame max vertex 40 mm; Treble area-centroid 102-111
  but vertex-mean 14.8 mm (notes/vmean.py); 40 non-recovered rows identical to base-off.
- 20:55 running (load ~100 from other work): wsweep matrix gates/ws-rcvend (compare with rcvease/ws-on, = off),
  vscore gates/vs-base + gates/vs-rcvend (vcmp), tests notes/tests-1.log. Todo: rpop matrix rcvend=1 vs rcvease/rp-on;
  slow set with wallpinch=2 +/- rcvend=1.
## FINAL (21:30) — thread AT done, report handed back
Commits on claude/2d-rcjump: ca51131a (option + probe BS_WS_STAGE + trace 'recovered' + test), f80deeb8 (doc numbers),
e63b5385 (comment). Option PhysicsWorld.recoveryRetreatEasesOutAfterPasses (off), probe knob rcvend=1.
Gates: ident-g ALL IDENTICAL (p-2db9faf2 vs p-ca51131a, off); feel off/on 37.1/18.5/15.6/13.0, lag 19.2; wsweep 840 and
rpop 392 with rcvend=1 identical to base (gates/ws-rcvend, gates/rp-rcvend vs rcvease/ws-on, rp-on); vscore identical
(gates/vs-base vs vs-rcvend, 1849/611); tests CollapsedFrameEnd|ClosingWallPinch|RetreatReturn 10/10 passed.
Slow edge set: notes/maxmove.txt, census via notes/census2.py (base-off 380/113, rcvease 423/127, final 403/117).
Other families (x3-off/x3-on): 3 recoveries, vertex 193-286 -> 40 mm. wallpinch=2: no recovery, option neutral;
side finding: wallpinch=2 raises knot-needle outward frames 284 -> 700 on the 48 slow cases (gravity cases).
Kept: frozen/p-2db9faf2 (base), p-ca51131a (final), p-end6 (all experiment modes: rcvend 1..4, rcvscale, rcvlocal;
code in notes/experiments-modes1-4.diff); slow/ol-{base-off,base-on,final,x3-off,x3-on}, all CSV/vsp/scan summaries.
Removed (reproducible): experiment outlines, vscore outline dumps, intermediate probes, build + testbase caches (~1.9 GB).
