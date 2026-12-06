# Press-force default/range (user-approved 2026-12-06) — resume notes, 01:40
State: nothing changed in sources; checkout clean. Sweeps 1, 2 in s*.txt / round.txt etc.; TmpPressSweep3.swift.part written, NOT run.
Key finding: App meshes have a dense neck, so body.centroid (vertex mean) sits ~115 mm below Round's widest point.
"centroid + side - 5 mm" (Q's prodPressIndentsAboutTwoCentimetres and sweeps 1/2) is ~38 mm OUTSIDE the outline on the lower flank near the neck.
=> sweep 1/2 depths are for the neck flank; cursor-in "no dent" was a test artifact (cursor never reached the skin);
   crossings seen were in the neck tube (0.2-0.5 mm zigzags, walls pinching), not at the dent.
Next: run sweep 3 (press at the max-x outline vertex, cursor 5 mm inside), same append/--filter/git checkout pattern;
pick default (~2 cm on Round normal at the real side) and range (stable incl. boost 1.5x, no near-dent crossings);
then AppSettings default+clamp, SettingsTabs slider, PhysicsSettings default+doc, migration schemaVersion<10 (exact 5.0 -> new),
currentSchemaVersion 10, App test for the migration, rewrite prodPressIndents to press at the widest vertex and unwrap if it passes,
confirmed-current.md 2026-12-06 section, Q44 note, technical-architecture.md:132, known-issues review; targeted tests; HANDOFF; push.

## 04:30 update
Sweep 3 (widest outline vertex, s3-*.txt): Round normal press 100 N 4.4 mm, 200 N 8.9, 270 N 12.0 (2 cm would need ~450 N);
heart 17.3, donut 16.8, bunny 25.6, notes 52.5, RC 23.8, treble 29.0 mm at 270 N. Cursor in/out similar magnitudes. The dent itself stays smooth
(turn rise near the patch <= 8 deg on Round at 270 N, no crossings near the dent). "after" values are rigid rotation after release (projection metric), not damage.
Knot/neck crumples under strong held forces: rendered (png/, render_outline.py) at 270 N Round/Heart the knot tangles, fold heights 3.9-4.4 mm
persisting through the hold (notes 405 N 6.7 mm, swing 8.5 mm); round press 20 N and cursor out 100 N clean.
Mechanism (read, not proven): in the held branch (constrainedBody, App always grabs with the press) applySurfaceForce skips the
self-balance; the net force accelerates the body and the rigid command hold translates it back, so the light neck sees a pseudo-gravity
~F/(M+hand) (~80 g at 270 N). Fixing it is physics (user said not to redo physics for this feature) -> surface as a decision.
Sweep 4 (s4-*.txt, fold heights 20-100 N) running to find the clean ceiling under current physics.

## Done 04:56: merged 86797f4a (30 N / 0-50 N, schema 10), HANDOFF 2450d683. Open: user decision (a) keep 30 N vs (b) fix held-press knot inertia then ~270 N.
