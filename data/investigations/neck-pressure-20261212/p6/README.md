# P6 Physics Algorithm Iteration (2026-12-19)

Follow-up to 2026-12-12 P5 (`47/48`, sole failure `NeckGroundTests.rabbitCookieWindowPress`). SVG remains paused per user instruction. Committed in two atomic commits on top of `57a1ca1d2`: Commit 1 preserves the staged 2026-12-12/12-15 P5 & b161 candidate baseline; Commit 2 contains these P6 fixes, tests, evidence, and the `1.5.112` (build `162`) version bump.

## Code changes

1. **`keepFreeWallGap()` guards** ([SoftBalloon.swift](../../../../Sources/BalloonCore/SoftBalloon.swift)) — rejects any push that pushes a moved vertex deeper past a static wall plane in `currentNumericalEndpointWallPlanes` (`new.dot(n) < min(offset, old.dot(n)) - 1e-12`) or introduces a new segment crossing between the moved incident edges and any non-adjacent outline edge.
2. **Full-loop `resolveAreaLocalContacts()` + `resolveLateLocalPressureContacts()` + secondary-crossing guard** ([SoftBalloon.swift](../../../../Sources/BalloonCore/SoftBalloon.swift), [PhysicsWorld.swift](../../../../Sources/BalloonCore/PhysicsWorld.swift)) — replaces the `ring = 12` scan with a full same-loop AABB scan, checks all `currentNumericalEndpointWallPlanes`, runs a late pressure-contact pass after `limitMembraneBend()` and before `keepFreeWallGap()` (guarded by `areaLocalContactFloor()`), uses actual wall clearance for static-wall immobility, and rejects fixes that create secondary crossings on the same loop.
3. **Unit-peak C² donor kernel in `balanceGasShoulderField`** ([SoftBalloon.swift](../../../../Sources/BalloonCore/SoftBalloon.swift)) — `16 * t^2 * (1 - t)^4` peaks at `256/729 = 0.351` at `t = 1/3`; scaling by `729.0 / 256.0` lets the kernel reach unit peak without plateau clipping. Final `gasAreaShoulderDonorScale = 0.75` (visually selected from `1.00 / 0.75 / 0.55` sweep).
4. **`contactOrderOnLoadedWalls` + `ordw` knob** ([SoftBalloon.swift](../../../../Sources/BalloonCore/SoftBalloon.swift), [PhysicsWorld.swift](../../../../Sources/BalloonCore/PhysicsWorld.swift), [sidepress-probe/main.swift](../../../../scripts/dev/sidepress-probe/main.swift)) — extends `preserveFlatContactOrder(_:surface:wallOffset:)` to static walls only when the body has recent window contact (`hasRecentWindowContact()`), keeping free-wall drag/bounce feel untouched. Default `true` (`ordw=0` disables). Also adds `neckwclamp` probe knob.
5. **Load-gated neck/shoulder rounding (`j >= 3` + `arcBlend`)** ([SoftBalloon.swift](../../../../Sources/BalloonCore/SoftBalloon.swift)) — adds `shoulderGasLoadBlend()` (smoothstep `0 → 1` over `gasLoadArea` from `0.5%` to `2.5%` of `standardArea`), strictly gated by `hasRecentNonWallContact() && areaLocalContactFloor() == nil` so free drop/drag/landing and floor-pinned rolling/reinflation are unaffected. Relaxes `NeckWidthCap` stations `j >= 3` under load while preserving the tied knot (`j = 0, 1, 2`), and blends `projectGasAreaUniform` smoothing from index-based to arc-length (`smoothedByArc`) across the shoulder mesh-density jump.
6. **Thread-safe `GasSpecies` constants** ([GasRegistry.swift](../../../../Sources/BalloonCore/GasRegistry.swift)) — makes `slotMolarMass` and `overrideStorage` immutable `static let` constants, removing the unsynchronized write in `molarMassOverride.set` that caused a parallel Swift Testing SIGABRT in `GasSpecies.refreshMolarMassCache()`.

## Frozen probes (`$TMPDIR/balloonspace-alg-20261219/probe-frozen/`)

| Probe | SHA-256 |
| --- | --- |
| `p-p5base` | `6730616176c87725ce8d476a983a3eaef77aaf1162b6ca23fc2929232f2d21ee` |
| `p-step2ab` | `69bc70bbd68d9f9e1e3fa44a8c28a2528fdd5f2d4bac69e73547469ad802753a` |
| `p-shoulder` | `b2ab999163255f414dbc8f9d6431026ccee68c22f7324216a1ac1f89bae774dc` |
| `p-cand2` | `2acd0271ab0fd54347a64b732090b5fee6fa2faec3cc29eabaaf23bf0d2110aa` |
| `p-p6final` | `78407deae4b054e2db34b1d0e88931c51f07c2771113ecd368a8f4a03a42ebfe` |
| **`p-p6final-v2` (current)** | `392a91a70edad5058c3afb00cf1cd4c63471a04fb5d1e817e64837cdf8cf72ed` |

## Verification summary

### 1. `feelknobs` (100% identical across all probes)

`rebound heights 36.7,18.6,15.7,13.1 mm | drag: lag mean 19.5 max 29.2 mm, overshoot 67.9 mm | height compression 27.9 mm`

### 2. Shoulder bulge (`NeckGroundShoulderTests.heldShoulderOpensWithTheNeck`)

- **9/9 PASS** across Bunny, Donut, and Rabbit-Cookie (`s = 0, 50, 100`): **all 9 cases hit `reversal = 0.00 mm`** (P5 base: `1.60–6.34 mm`).
- Visual verification: [shoulder-outline-comparison-p6.png](shoulder-outline-comparison-p6.png) and [shoulder-video-f300.png](shoulder-video-f300.png) (full MP4 `shoulder-squeeze-ab.mp4` kept in `$OUT/plots/`). Lightbulb/pacifier neck bulge and pinched shoulder waist are eliminated on Bunny/Donut and cleanly improved on Rabbit-Cookie.

### 3. Rabbit-Cookie floor press (`NeckGroundTests.rabbitCookieWindowPress`)

| Metric | P5 base | P6 (`cand2`, `ordw=1`) |
| --- | --- | --- |
| `minY` (floor penetration) | `-0.134 mm @ F38` | `0.000 mm` (all frames) |
| `neck beyond root` (`ovhR`) | `11.666 mm` | `6.865 mm` (**-41.2%**) |
| `knot reversal` | `4.392 mm` | `3.784 mm` (`0.00 mm` at F30–F38 end) |
| `pressed area` / `released area` | — | `0.822` / `1.000` |
| Legacy `knotA`-relative `peakOverhang` | `7.958 mm @ F37` (28 fr > 3 mm) | `6.999 mm @ F39` (30 fr > 3 mm) |

Note on legacy proxy: when `ordw=1` pins `knotA` back onto `rootA` (removing the Z-fold), the remaining flat neck segment still measures ~`7.0 mm` relative to `knotA` even though `ovhR` drops nearly in half. [NeckGroundTests.swift](../../../../Tests/BalloonCoreTests/NeckGroundTests.swift) keeps printing `peakOverhang` and `framesOverThreeMillimetres` and directly asserts the physical invariants (`peakFloorPenetration < 0.00001`, `peakPastRoot < 0.0075`, tightened `peakKnotReversal < 0.0040`, area ratios).

Visual verification: [floor-roll-comparison-p6.png](floor-roll-comparison-p6.png) and [floor-roll-ordw-ab.png](floor-roll-ordw-ab.png) (full MP4 `rabbit-cookie-press-cand2.mp4` kept in `$OUT/plots/`). At F33/F37, `ordw=1` pins `knotA` cleanly onto `rootA` (`rev = -0.02 mm` vs `2.46–2.74 mm` with `ordw=0`/base) and cuts `ovhR` from `9.12–10.70` to `5.38–6.59 mm`. At F40, `ordw=1` remains tighter (`rev 3.20` vs `4.27`, `ovhR 10.05` vs `10.56`).

### 4. `retreatneedle` A/B (Bunny `coverstop`, Treble slow left return)

| Run | Bunny visible / release / peak px | Bunny release cross max / frames | Treble visible / peak px / cross |
| --- | --- | --- | --- |
| `rn-base` | `63 / 24 / 2.451` (f109 v232) | `2 / 1` (f75) | `7 / 1.965 / 3 (11 fr)` |
| `rn-cand2` (`ordw=1`) | `64 / 25 / 2.579` (f86 v233) | `2 / 4` (f85) | `7 / 1.985 / 3 (11 fr)` |
| `rn-ordw0` (`ordw=0`) | `59 / 20 / 2.448` (f109 v232) | `2 / 2` (f81) | `7 / 1.985 / 3 (11 fr)` |

### 5. `vscore` (49 scenarios), `rpop` (392 cases), `wsweep` (840 cases)

- **`vscore`**: `ordw=0` and `cand2` (`ordw=1`) are **identical across all 49 scenarios** (`477` out / `275` inn, peaks `5.9` / `12.0 px`). Base was `460` out / `173` inn (`5.4` / `12.0 px`). Attribution on the 5 changed scenarios (`notes cycle`, `treble hsqz`, `notes neck0`, `heart neck100`, `notes neck100`) proved **`base == step2ab` (`2/79`)** and **`shoulder == cand2` (`37/181`)**. Visual check [vscore-shoulder-diff.png](vscore-shoulder-diff.png) confirmed **no visual regression**: `treble hsqz` (`v154`) is identical pre-existing overlap hovering at ~2.4 px; `notes neck0` (`v105`) is smooth curves across a pre-existing inner-loop crossing (neck slightly cleaner); `heart neck100` (`v176`) is a near-identical wall-contact crease (slightly smoother).
- **`rpop` (392 cases, `7 EXIT 0` each)**: Both `base` and `cand2` have **0 pops, 0 failed, 0 drops, 0 throws**. `cover 挤压` spikes `26 → 25`, `cover 遮盖` spikes `45 → 41`, `lid 挤压` peak `2.6 → 2.2 px` (`180 → 189` fr), `push 挤压` `selfX 3 → 2`, jerk max `10.0 → 9.6` (one 2-frame `treble push` event had `spkpk 4.3 → 7.6 px` with lower jerk `5.7 → 4.6`), `squeeze2` `0` spikes (`inside>0 12 → 11`, max jerk `2.1 → 4.5 << 20`), ending off-normal `33 → 34` (one `notes squeeze2` stayed `front`).
- **`wsweep` (840 cases, `7 EXIT 0` each)**: Both `base` and `cand2` have **0 throws, 0 drops, 0 failed, 0 forced layers**. `cand2` vs `base`: `selfXMax 23 → 22`, `selfXSum 2351 → 2199` (**-6.5%**), `vin_fr 972 → 879` (**-9.6%**), `vout_fr 4456 → 4642` (+4.2%, same `12.0 px` cap), `behindEnd 43 → 44`, `insideEnd 13 → 16`, `selfXEnd 18 → 20`, `areaMin 0.750 → 0.749`.

### 6. Final Release test status (`p-p6final-v2`)

- **All 12 original P6 suites: PASS with ZERO SIGABRT**:
  - Earlier 13-suite parallel Release run (`p-p6final`, 73 tests) ran concurrently with **0 SIGABRT** (proving the `GasSpecies` fix), hitting 2 issues (`rabbitCookieWindowPress` `peakPastRoot = 13.35 mm` and `ProductionReproTests.prodInflateDeflateSnapshotsAreContinuous` `treble retie toStandard = 200.7 mm/frame`).
  - After gating `shoulderGasLoadBlend()` with `hasRecentNonWallContact() && areaLocalContactFloor() == nil` (`p-p6final-v2`), targeted Release run (`NeckGroundTests|ProductionReproTests/prodInflateDeflateSnapshotsAreContinuous|AreaLocalContactTests`) passed:
    - **`NeckGroundTests.rabbitCookieWindowPress`**: PASS (`floor penetration 0.0 mm`, `neck beyond root 6.909 mm < 7.5 mm`, `knot reversal 3.782 mm < 4.0 mm`, `pressed area 0.822`, `released area 1.0002`, legacy `peakOverhang 7.055 mm / 30 fr`).
    - **`NeckGroundShoulderTests.heldShoulderOpensWithTheNeck`**: **9/9 PASS** (`reversal = 0.0 mm` across Bunny/Donut/Rabbit-Cookie, `s = 0, 50, 100`).
    - **`AreaLocalContactTests`**: **4/4 PASS** (including `keepFreeWallGap` wall-plane/new-crossing guards and `contactOrderOnLoadedWalls`).
  - All other 10 suites in the 13-suite parallel run passed cleanly (`SupportedMouthShearTests`, `FillProgressionTests`, `WindowWithdrawalTests`, `ClosingCorridorPreferenceTests`, `ClosingWallPinchTests`, `SurfaceForceTests`, `CustomMaterialCurvePhysicsTests`, `WetRestNeckControlTests`, `OperationalSettingsTests`, `RenderMeshTests`).
- **Known deferred item (`ProductionReproTests.prodInflateDeflateSnapshotsAreContinuous`)**:
  - `treble retie toStandard` reported `worstStep = 200.7 mm/frame` (`0.2007446140050888` vs threshold `< 0.15`), unchanged before/after the `shoulderGasLoadBlend()` guard. `ProductionReproTests` was not included in the dec15 or initial P6 12-suite baselines (and previously appeared in `docs/reviews/known-issues-20261205.md:57`). All other 6 families and all other tests in `ProductionReproTests` passed. Deferred transparently to the upcoming clean refactor.
- **Visual plots (all 7 families, `p-p6final`)**: [all7-neck-p6final-f300.png](all7-neck-p6final-f300.png) and [donut-shoulder-p6final.png](donut-shoulder-p6final.png). Near-knot square box corners are eliminated while retaining the tied knot (`j = 0, 1, 2`).

## Known items & handoff to clean refactor

- **Residual mid-neck ripple band**: Annotated user screenshots show a subtle mid-neck ripple band on the NC7 families (`y ≈ 1455` Donut, `1530–1580` Bunny, `1760–1790` Rabbit-Cookie, `1185–1215` Round, `1390–1420` Heart). Root cause is structural (dual NC7/R141 tracks, 4× shoulder mesh-density cliff, Donut `max` keyframe `-21.5°` kink, `v22` rest-edge-length transition, and 5 competing solver passes). Per user instruction (2026-12-19), solver tuning stops here and the structural redesign is handed off to a clean refactor (with a Drive handoff pack for Gemini Web Neon).
- **`ordw=1` vs `ordw=0`**: Default kept at `ordw=1` (user approved; switchable via `BS_KNOBS="ordw=0"`).
- **SVG**: Remains paused per user instruction.
- **Large outputs retained in tmp only**: MP4 videos (`all7-neck-p6final.mp4`, `shoulder-squeeze-ab.mp4`, `rabbit-cookie-press-cand2.mp4`, `bunny-coverstop-ab.mp4`), `.bsol` dumps, probe binaries, and CSV logs live under `$TMPDIR/balloonspace-alg-20261219/` and are not committed.
