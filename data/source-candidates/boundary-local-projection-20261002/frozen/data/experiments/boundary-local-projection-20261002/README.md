# Boundary contour + finite local projection screening — rejected prototype

本实验未通过筛选，不建议接入 App。第二版在同机真实 bunny/donut/heart/bunny 32 帧链上明显降低了物理步成本，但 Notes 未完成严重挤压；后续保证接触几何的重构仍失败，并使四球链退化。最终源码是可编译、可回放、明确拒绝的实验版本 V9，不是生产解法。结论仅针对本实现和预算，不否定所有边界算法。

## Isolation and provenance

- Frozen base: `74262c55adc76cdf6784121e9a0f834c40e51fee`.
- Experimental branch: `codex/boundary-local-projection-20261002`.
- Worktree: `/tmp/balloon-boundary-local-20261002` (macOS canonical `/private/tmp/...`).
- Active checkout `~/Documents/Dev/BalloonSpace` was not edited. Managed-worktree API was unsupported in this execution environment; the authorized independent worktree was created with Git.
- Read repository/ancestor instruction locations: no `AGENTS.md` found. Read `CLAUDE.md`, development guide §§2.7/2.8/3.1, physics-v2-behavior-model, astra-v2-decision-2026-09-21, notes-large-force-validation-2026-09-21, Notes Linux handoff, N4/F4 readiness and original membrane/contact code. No catalog skill applied to this Swift solver task. No subagents created.
- `final-source-inputs.json` records 57 source/input SHA256 values, OS, branch/base and final executable SHA. `source-v1.json` … `source-v9.json` and `raw/prototype-v1.swift` … `raw/prototype-v9.swift` preserve intermediate sources; each execution manifest records the executable and prototype hashes actually run.
- Swift 6.3.3, macOS arm64, release build, two build jobs. App dispatch does not call this new code.

## Route, finite budget, and known model changes

The dynamic state is the complete original outer/hole boundary. Existing Kernel/mesh initialization supplies rings, reference geometry, knot rows, HandAnchor and area-weighted particle masses; interior particles are not evolved. Signed mean-value coordinates produce negative literal diagonal lumps on concave assets, so interior mass is distributed using normalized positive MVC weights. Total mass is preserved; original inertia is not preserved. Centroid displacement is 1.058/0.379/0.353/0.364 mm and boundary/original inertia is 1.570/1.522/1.815/1.293 for bunny/donut/heart/Notes (`mass-condensation.json`). This is an approximate behavior model, not an equivalent optimization of the original physics.

Local XPBD distance rows at boundary strides 1,2,4,8, one net-cavity area row and weak rigid-fit shape recovery replace interior Newton/Schur. Finite normal mass-weighted PGS is followed by tangential positional friction bounded by `mu * normalLambda` (mu 0.6) and a final normal projection. It uses no global exact Coulomb LCP. Deformation velocity damping preserves rigid translation/rotation before quadratic air drag. V4 onward also applies the product HandAnchor damping and target interpolation. V9 keeps knot stiffness but uses the normal boundary reference length; the imported deflated target was a suspected reference preload, not a proven sole cause.

All nonshared physical boundary edge pairs remain eligible, including self-contact and hole edges. The four endpoint-to-segment features form a contact manifold; exact duplicate rows are deduplicated. Candidate search uses conservative swept boxes, not lower coverage. Every body vertex remains eligible for ground contact. An active floor removes only an outward/downward local mobility component and represents an external floor reaction.

Final fixed budget: 4 substeps/frame, 6 material sweeps/substep, at most 4 certified geometric prefixes per requested move, at most 2 additional contact refreshes, two 12-sweep normal passes per refresh. This caps normal sweeps at 288 per requested move versus 312 in the earlier 12-extension formulation; budgets were not simply increased after failure. A prefix is used to follow a rotating point/edge contact whose endpoint can be legal while its straight chord crosses an edge. Interior-to-endpoint normal orientation is retained during the local move.

Acceptance uses original `BoundaryCCD` on actual linear geometry, a positive endpoint gap greater than 1e-7 m, continuous nonzero edge length and exact quadratic oriented ring-area positivity. Working contact skin is 2e-5 m. A failure restores the entire frame's positions, velocities and simulation time; final raw failures verify all three booleans. There is no accepted stalled frame, sleep lock, reset, untangle, retreat fallback or reduced collision coverage. Diagnostics preserve the failure origin/candidate/feature.

Key risk demonstrated: inexpensive global area and local metric constraints do not by themselves distribute strain naturally through tiny, lightly massed concave necks. Material/shape proposals and active contacts repeatedly ask for incompatible local paths; geometric certification correctly rejects them. Signed sagitta constraints were tried and worsened stopping points, then removed in V9. This does not establish that increasing stiffness or iterations would solve the interaction.

## Inputs actually executed

**Frozen collision chain.** `Tests/BalloonWorld2Tests/SparseBufferNilObserverBenchmarkTests.swift` supplies the real asset order bunny/donut/heart/bunny, horizontal initial left 0.4 m, 2 mm inter-body gaps, lowest point 5 mm, right rectangle `[nextLeft+0.006, nextLeft+0.256] × [0, top+0.04]`, first-body grab at the original full Kernel particle arithmetic mean, target motion 0.36 m/s for 12 frames and release at frame 12. Execute 32 frames, dt 1/60, four substeps, gravity zero, floor zero, body/window friction 0.6. Baseline invokes original `World.step` at frozen HEAD with nil observer, diagnostics none, islandParallelism 4, cohort assembly, sparse buffered base, energy-only trial and decision270 boundary drag. Neither contour nor collision geometry is substituted.

**New Notes protocol.** The historical Notes document specifies 50% squeezing, not a frozen complete 20% cycle. Therefore this is explicitly a NEW input, not a claim of replaying historical 20% coverage. Two full rectangular windows extend from y=-1 to 3 m; faces initially lie 2 mm outside each side of the original Notes bbox. Each intrudes `0.4 * originalWidth` linearly over 120 frames, leaving `0.2 * originalWidth + 4mm` aperture (~21.09% for original width 0.365911455668 m). Planned hold 120 frames, reverse 120 frames, then windows move 0.5 m outward in frame 360 and release lasts 240 frames. Gravity and floor are zero; friction is 0.6. Windows remain eligible boundaries during reversal/release.

- `notes`: bbox bottom 5 mm, an additional floor stress input.
- `notes-centered`: bbox center y=0.753 m, matching documented 1.506 m display height; floor still present.
- All executed Notes runs stop at their FIRST rejection. None reaches the 120-frame target, hold, reversal or release. Filenames containing `full` mean the requested 600-frame schedule, not completed coverage.
- User's later diagnostic threshold >300 ms and real lower-left three-ball + fourth ball thrown rapidly right-to-left scene are acknowledged. That new throw scene was NOT executed here. No measured attempted frame exceeds 300 ms, but incomplete prefixes cannot establish its absence in the new scene or App.

## Whole physics frame timing and failures

Timing surrounds the complete frame/World step call, including retries, all substeps, geometry checks and rollback. It excludes initialization, diagnostic metric calculation/JSON/disk synchronization and rendering. V9 trace-path in-memory copying is included; trace disk writes are excluded. Mean/p95/max below are accepted calls; rejected call duration is separately shown. `verified-evidence.json` additionally contains ALL attempted calls including rejection, nearest-rank p95, >300 ms counts, source hash checks, and exact trace/frame continuity. Reject frames are zero-based.

| Run | Accepted / requested | mean / p95 / max ms | First rejected frame; duration ms | Exit |
| --- | ---: | ---: | --- | ---: |
| Original HEAD baseline chain | 32 / 32 | 28.135 / 60.768 / 66.026 | none | 0 |
| V1 chain | 31 / 32 | 2.770 / 3.309 / 3.357 | 31; 2.300, positive gap stalled | 2 |
| V2 chain | 32 / 32 | 2.834 / 3.089 / 3.128 | none | 0 |
| V9 final chain | 5 / 32 | 15.646 / 15.839 / 15.839 | 5; 2.376, geometric path budget | 2 |
| V1 Notes floor | 25 / 130 | 0.887 / 1.283 / 1.301 | 25; 0.587, positive gap stalled | 2 |
| V2 Notes floor | 45 / 600 | 0.875 / 1.166 / 1.195 | 45; 0.739, ground gap | 2 |
| V3 Notes floor | 83 / 600 | 2.523 / 4.461 / 4.904 | 83; 3.643, ground gap | 2 |
| V4 Notes floor | 113 / 600 | 5.197 / 25.001 / 38.398 | 113; 14.517, CCD budget | 2 |
| V5 Notes floor | 64 / 600 | 3.367 / 5.637 / 6.070 | 64; 5.471, CCD budget | 2 |
| V6 Notes floor | 45 / 600 | 2.507 / 2.966 / 3.055 | 45; 0.713, geometric path budget | 2 |
| V7 Notes floor | 33 / 600 | 4.483 / 5.066 / 5.591 | 33; 1.339, geometric path budget | 2 |
| V8 Notes floor | 37 / 600 | 4.905 / 5.759 / 5.795 | 37; 1.074, geometric path budget | 2 |
| V8 Notes centered | 32 / 600 | 7.335 / 8.439 / 8.494 | 32; 6.962, geometric path budget | 2 |
| V9 Notes floor | 51 / 600 | 4.386 / 6.591 / 7.262 | 51; 5.639, geometric path budget | 2 |
| V9 Notes centered | 65 / 600 | 4.617 / 5.811 / 6.052 | 65; 6.745, geometric path budget | 2 |

V2 versus original baseline is a useful same-machine cost comparison, not a behavior equivalence or App fps result. Process snapshots show no native BalloonSpace/swift-frontend competitor during those measurements. V9 has concurrent native BalloonSpace PID 47097 around 15–19% CPU and 76–82 MB RSS, load 4.3–4.8. This contaminates direct V9-to-baseline performance attribution; complete `ps`, `vm_stat`, `uptime` snapshots are in each execution JSON. No memory exhaustion occurred. Short samples/prefixes are not a 60 fps acceptance result.

## Structural failure observations

V1's one-nearest-feature contact missed the second endpoint on a flat window manifold. Four features fixed that first structural defect. V2/V3 then exposed ground rows missed by moving vertices or placed before newly added contact rows. Full floor coverage and ordering fixed those particular acceptance failures. Later failures were continuous-path conflicts, not hidden accepted penetration: refreshed nonlinear nearest points can make the candidate endpoint legal while the straight chord crosses a neck. The bounded prefix/relinearization method could not sustain this geometry.

V4 reached the farthest width (25.75% at frame 112), but had area ratio 0.6223 and maximum boundary-edge stretch 53.52 at that last frame: it was already behaviorally unacceptable before hitting the CCD budget. Its 25/38 ms p95/max also defeated the low-cost premise. V9 improved global area preservation but stopped much earlier. Final centered/floor failing features are `[1,3,4]` / `[3,1,2]`; chain fails `[165,17,18]`. Origin, failed candidate and accepted frame positions are preserved in raw NDJSON, not reconstructed from pictures.

The reported 8.43x Notes edge is specifically boundary edge 0→1 near the knot: 2.1263 mm reference length becomes 17.9157 mm at final centered frame 64. It is NOT an 8.43x overall shape enlargement. Global area preservation permits compensating local stretching/flattening, and noncrossing geometry does not enforce a smooth silhouette. Its turn deviation is ~85.23° (`turn-geometry.json`) and the plotted neck visibly folds. This ratio is supporting evidence, not an independent arbitrary acceptance cutoff. The decisive combination is local shape damage AND inability to continue from ~58% width to the requested ~20% target, followed by hold/release. Rejecting this implementation does not exclude a differently designed boundary model.

## Geometry, motion, energy, and recovery measurements

Replay reads every exact Float64 accepted path node, invokes original full-cover BoundaryCCD on every adjacent linear interval, exhaustively checks nonshared edge distances at every node, computes continuous edge minimum and quadratic oriented ring-area minimum, and checks ground. Independent trace integrity verifies exact header/start, inter-frame continuity and NDJSON final endpoint equality (`verified-evidence.json`).

| Replay | Frames / motion intervals | Minimum stored-node gap, µm | Minimum swept edge, mm | Continuous contact events |
| --- | ---: | ---: | ---: | ---: |
| V5 Notes floor | 64 / 1792 | 3.194 | 0.0200 | 0 |
| V9 chain | 5 / 140 | 20.000 | 0.1509 | 0 |
| V9 Notes centered | 65 / 1820 | 19.772 | 1.9963 | 0 |
| V9 Notes floor | 51 / 1468 | 19.212 | 1.9963 | 0 |

Minimum-gap numbers are at stored path nodes, **not a quantitative lower bound on all continuous times**; CCD supplies continuous noncontact certification. All replayed oriented ring areas are positive. Two deliberately mutated crossing fixtures (point 0 moved onto remote edge 45–46 in the second stored state) are correctly rejected by the auditor with exit 2. They are labeled negative controls, not observed solver failures. V1–V4 have in-step CCD and raw final states but no stored-motion replay evidence; V2 complete chain therefore has no independent all-motion replay audit.

| Last accepted Notes state | V9 centered, frame 64 | V9 floor, frame 50 |
| --- | ---: | ---: |
| Actual width / initial width | 0.57749 | 0.67082 |
| Area / reference area | 0.99426 | 0.99563 |
| Rigid-fit boundary RMS, mm | 38.154 | 28.050 |
| Boundary edge ratio over accepted run, min / max | 0.62082 / 8.42566 | 0.65265 / 5.34932 |
| Peak vertex speed over accepted run, m/s | 0.45353 | 0.70918 |
| Mass centroid, m | (0.57942, 0.68826) | (0.58317, 0.20075) |
| Linear momentum, kg m/s | (-4.7861e-5, -7.3710e-4) | (-1.5135e-5, -2.5664e-5) |
| Angular momentum about body centroid, kg m²/s | -4.9848e-6 | -8.2048e-6 |
| Kinetic energy, J | 1.1177e-4 | 7.2505e-6 |
| Material / cavity potential, J | 2.44753 / 0.000461 | 0.64192 / 0.000268 |
| Estimated mechanical energy, J | 2.44948 | 0.64294 |

Material/cavity potentials use the prototype's explicit compliance, and shape/mechanical energy is an estimate. Positional friction work is also an estimate, not a certified LF12 gas/medium/transport work ledger. Moving windows and active ground exchange momentum/energy, so these are raw readings, not conservation assertions. Large local strain potential exposes an unresolved release risk; release energy decay cannot be inferred from a low instantaneous kinetic energy.

V2 chain completes only 20 post-grab release frames (frame 12–31). Total kinetic energy drops from 0.00041753 to 0.00005529 J; total linear momentum goes from (0.00153355, 0.00056877) to (0.00057469, 0.00044781) kg m/s. Sum of angular momenta ABOUT EACH BODY CENTROID goes from -0.00011058 to -0.00004573 kg m²/s (not global angular momentum). Final body shape RMS is 0.374/2.328/3.252/3.429 mm. However, during this run one boundary edge compresses to 3.82% of its reference length and peak vertex speed reaches 1.966 m/s, with peak turn deviation 108.25°. Short chain completion alone is not a clean shape-behavior pass. No long settling result exists.

**Notes target/hold/reverse/release recovery, hold drift, release energy decay, long settling: NOT REACHED / UNMEASURED.** Final chain's heart and last bunny have not yet moved at its stopping point, so final V9 does not cover the complete four-body collision chain. Contour PNGs are scientific plots of real polygons, not App/Metal renderer QA. No App frame rate, UI interaction, 20/60/200-ball load, high-speed fourth-ball throw, full XCTest regression suite, nonzero gravity, rope/liquid/gas-network or cloud-code equivalence tested. No current production solver, active branch, cloud route or transport file was changed.

## Reproduction and deliverables

From this worktree, build final V9:

```bash
CLANG_MODULE_CACHE_PATH=/tmp/boundary-projection-clang \
SWIFTPM_MODULECACHE_OVERRIDE=/tmp/boundary-projection-spm \
swift build --disable-sandbox -c release --product boundaryprobe --jobs 2 \
  --scratch-path /tmp/boundary-projection-build
```

The final build succeeded (exit 0, `raw/build-v9.log`, 67.12 seconds), with existing CLAPACK deprecation warnings. Initial default SPM sandbox failed under this execution sandbox; the explicit disabled nested SPM sandbox build succeeded. Final binary SHA256: `71b5ddc7dd8a099c192022b6a1fbd48f9a3f264e6a822fda3cf5b97be4f491b4`. Final prototype SHA256: `6cdac9439a754cd2484b5bbde296401012901a5925f3c49b8fcf809312928669`.

Use a fresh tag, since runners refuse overwriting raw evidence:

```bash
BP_TRACE=1 python3 data/experiments/boundary-local-projection-20261002/run_probe.py notes-centered replay-centered 600
BP_TRACE=1 python3 data/experiments/boundary-local-projection-20261002/run_probe.py notes replay-floor 600
BP_TRACE=1 python3 data/experiments/boundary-local-projection-20261002/run_probe.py chain replay-chain 32
python3 data/experiments/boundary-local-projection-20261002/audit_probe.py replay-centered red
python3 data/experiments/boundary-local-projection-20261002/verify_evidence.py
```

The physics runs above are expected to reject (exit 2). The audit wrapper passes when the accepted prefix passes AND its deliberate crossing is rejected. Execute commands individually, rather than stopping on the expected first exit 2. `run_probe.py` captures process/load/memory snapshots; an environment disallowing `ps` may require authorized read-only process access. Frame timings can vary with contention.

To reproduce V2 comparison, copy `raw/prototype-v2.swift` to the experimental source in a separate disposable checkout, rebuild, then run `chain` and `baseline-chain` with fresh tags. V2 binary SHA at original execution was `07ac044c835eae91b1d84904c1af24986c72f70e0dd872ab3889bb669cc56956`. Do not interpret a newly built V9 binary as reproducing V2 timings.

Principal deliverables:

- `Sources/BalloonWorld2/BoundaryProjectionPrototype.swift`, `Sources/boundaryprobe/main.swift`, Package executable target.
- `raw/`: every attempted run's NDJSON, stdout/stderr, exact accepted-motion traces, nine source snapshots, successful and failed build logs, deliberate crossing controls.
- `*-execution.json`: exact argv, environment, times, exits, actual executable/source SHAs, system competition snapshots.
- `*-audit.json` / `*-audit-execution.json` / `*-red-execution.json`: full-geometry replay and negative controls.
- `summary.json`, `behavior-measurements.json`, `turn-geometry.json`, `mass-condensation.json`, `verified-evidence.json`, contour PNGs, final source/build manifests.

There is no permission blocker. The remaining blocker is algorithmic: bounded local contact and restoration do not yet produce an admissible natural neck trajectory under severe squeeze. This experiment is stopped rather than increasing budgets, weakening the positive-gap gate or silently accepting damaged/stalled output.
