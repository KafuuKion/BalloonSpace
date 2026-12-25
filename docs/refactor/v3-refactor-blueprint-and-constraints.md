# BalloonSpace V3 Refactoring Design & Constraints Charter

**Branch:** `refactor/2d-solver`  
**Owner:** Autonomous execution + self-screening on macOS (`MacOSX26.sdk`, Swift 6.4.4, checked exclusivity)  
**North Star:** Highlight the **cuteness, plump round organic curves, warmth, and worry-free gentle play** of balloons. Physical simulation is a *means* to achieve tactile cuteness—not an end in itself—so overly heavy or low-value solver machinery may be simplified cleanly without compromising visual charm or physical soundness.

---

## 1. Hard Product & Physics Constraints (R01–R28 + Visual Self-Screening Rules)

Every deliverable (static PNGs and 60 fps `.mp4` dynamic videos) MUST be inspected and self-rejected for ANY violation BEFORE presenting to the user:

1. **No kinks, jagged ripples, or pinches**: No triangle inversion (`det <= 0`), no 1-edge R23 snap-through pimples, no hairline folding on smooth boundaries (`|theta|` guarded).
2. **Crisp, plump free-hanging knot/nozzle**: Knot never degenerates into an empty limp tube or scissors-crossed mesh (`moldWeight == 0` on nozzle/neck/shoulder — NEVER couple neck hoop stiffness to a global similarity metric).
3. **Body silhouette & hole preservation**: Sculpted shapes hold recognizable silhouette under compression/drag without locking aspect ratio; `donut` and `treble` inner holes remain smoothly rounded and open (`holeMinAreaRatio >= 0.30` of rest hole area) with saddle-curvature coupling (`0.24`), and **zero `donut`-specific UI/solver special cases**.
4. **Two-balloon smooth coupled contact (`1.5.113` fix)**: Tight contact gap (`<= 0.65 mm`, target `<= 0.50 mm`), **zero** inter-balloon crossing (`interCrossings == 0`), mirror-smooth contact flat with zero sawtooth under 3x zoom.
5. **Zero wall/floor penetration & zero tunneling**: All floor/window contacts satisfy `maxWallPenMM < 0.05 mm` and `selfCrossings == 0` with zero NaN/Inf.
6. **Natural bounce-back, softness range & zero jitter**: Instant top-window release produces lively, plump recovery and soft gravity bounce without upside-down lock or high-speed tremor. `softness = 0` freezes rigid shape; `softness = 100` stays soft/plump and smoothly bounded below `lambdaMax` area without tearing/bursting (**unbounded C2 exponential stiffening tail**, no hard stretch clamp).
7. **`notes` bidirectional local inflation wave**: Requires BOTH non-monotonic R23 curve AND 1D Hagen-Poiseuille pressure diffusion (`LH -> LS -> BL -> BR -> RH -> RS` for left nozzle fill, and `RS -> RH -> BR -> BL -> LS -> LH` for right cursor reverse fill), inflating smoothly lobe-by-lobe without end-chamber pinch blisters.
8. **Mac desktop UX & runtime preservation**: Preserve `CFBundleIdentifier` (`dev.kion.balloonspace` in `packaging/Info.plist` / `com.balloonspace.svg-next-candidate` in `packaging/SVGNext-Info.plist`, preserving macOS Accessibility TCC & UTType registrations), `WindowTracker` Dock Stack exclusion & pointer-occlusion split, `PowerGovernor`, and R01–R28 controls.
9. **Performance & safety gates**: Single-balloon CPU `< 0.5 ms/step`, 3-balloon coupled contact CPU `<= 4.0 ms/step`, GPU frame time `<= 6.0 ms` (especially `donut` R22 fix), `>= 59 fps`, Swift **checked exclusivity** (remove `-enforce-exclusivity=unchecked`), and clean modular coordinators (`<= 1,500` lines/file target where practical).

---

## 2. Historical & Empirical Pitfalls to Avoid

- **No `BalloonWorld2` / generic sparse Cholesky**: Already removed on `refactor/2d-solver`; use `ArrowBorderedCyclicLDL` $O(N \cdot b^2)$ per-loop factorization + matrix-free PCG.
- **No negative harmonic weights**: Unified Schema v2 (`balloonmesh/2.0`) solves exact cotangents + visible-boundary simplex NNLS (`0` negative weights across all 7 families, area-weighted `uvCentroid`).
- **No `r^3` positive-feedback runaway in `notes` 1D diffusion**: Blend `nodeVolumeFrac = 0.85 * restVolumeFrac + 0.15 * dynFrac` with an open-orifice/stem channel floor (`>= 0.011 m`) so neither left nozzle nor right cursor stalls or forms end blisters.
- **Exact Armijo consistency (`1e-16`)**: Hole pressure coupling (`effectiveArea = outerArea - gamma_h * totalHoleArea`) and frozen-per-Newton 1D rank-M gas surrogate (`nodeRefPos`, `nodeGradA`, `nodeRefDp`, `nodeBulkK`) + crossing-free check inside Armijo backtracking prevent `alpha` line-search divergence.
- **Crossing-safe wall recovery**: Never blindly project moving walls past vertices without preventing opposing cleft crossings (`selfPad >= 20 mm`, active-contact crossing check during BOTH Step-2 feasibility and Step-3 Armijo backtracking).
- **Exact macOS CommandLineTools build command** (no `/Applications/Xcode.app`; sandbox forbids `/var/folders/.../C/clang/ModuleCache`; `$TMPDIR` builds & artifacts per `AGENTS.md`):
  ```zsh
  SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk \
  CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/clang-module-cache" \
  swift build -c release --scratch-path "${TMPDIR:-/tmp}/balloonspace-release-tests" --disable-sandbox
  ```
- **Model & workflow policy**: Delegate bounded codebase audits/indexing to low-cost `flash` subagents; render PNG + 60 fps MP4 per phase and keep advancing continuously after passing self-screening without pausing for user review.

---

## 3. Four-Phase Architecture Plan (Option C)

| Phase | Scope & Deliverables | Verification Gate |
|---|---|---|
| **Phase 1** *(Committed `0f990097`)* | `BalloonMeshAssetV2` (`balloonmesh/2.0`), `SmoothAssetResampler`, `Triangulator.buildV2`, 7 `.balloonmesh2` resources, `v3-verify --phase1`, `UnifiedAssetV2Tests` | 7 families `NegW = 0`, `ReproErr <= 1.2e-7`, `AdjRatio <= 1.14`, `BalloonMeshKitTests` 28/28 pass, PNG+MP4 self-screened |
| **Phase 2** *(Current)* | Checked-exclusivity `BalloonSolverV3` (`MaterialModel`, `CyclicBandedPreconditioner`, `GasAndCenterline`, `ContactIPC`, `SolverV3Balloon`, `SolverV3World`), `v3-verify --phase2`, `SolverV3Tests` | Layer A `3-balloon <= 4 ms/step`, 7-family `hsqz100` (`selfX=0`, `wallPen<0.05mm`, `holeMin>=0.30`), bounce/contact (`<=0.65mm`, `cross=0`), `notes` bidirectional wave, extremes/R23 whip, 5 MP4 + PNG inspected, `BalloonSolverV3Tests` 100% pass |
| **Phase 3** | Fix `BalloonRenderer` R22 `donut` GPU bottleneck (`<= 6 ms`, `>= 59 fps`); wire `BalloonMeshAssetV2` + `BalloonSolverV3` into `BalloonSpace`; split `R141OwnedAppRuntime`/`AppDelegate` into focused coordinators; delete legacy 5-layer patches + `NC7*`/`Ordinary*`/`Selected*`/`LegacyPhysicsWorld` + remove `-enforce-exclusivity=unchecked` | Release build & full test suite pass, Layer B/C 60 fps verified (`CPU<=4ms`, `GPU<=6ms`, `>=59fps`), `CFBundleIdentifier` & `WindowTracker` Dock Stack contract preserved |
| **Phase 4** | Wet-cavity hydrostatics (`A_liquid` -> `y_w` -> `p_gas + rho*g*max(y_w - y, 0)`), SVG v2 single contract via `SmoothAssetResampler`/`Triangulator.buildV2`, full Release & `storage_check.py` gate | Water-balloon sag MP4 verified, SVG v2 roundtrip tested, all Release checks clean, `PROJECT_STATUS.md` & `HANDOFF-PROGRESS.md` finalized |

---

## 4. Confirmed 2026-12-25 Canonical Visual Reference Sheets (`2.0.0 build 168`)

Future agents MUST reference these updated canonical sheets (generated directly from committed `Resources/meshes-v2/*.balloonmesh2`) instead of superseded pre-refactor funnel-neck or oval-donut screenshots:

- **1:1 True-Scale 7-Family Standard Lineup**: [all7-standard-1to1-20261225.png](references/all7-standard-1to1-20261225.png)
- **7-Family × 3-State (`deflated` / `standard` / `max`) Sheet**: [all7-tristate-20261225.png](references/all7-tristate-20261225.png)
- **Locked Visual Decisions (2026-12-25 user confirmation)**:
  1. **Unified D3 Straight Neck (`40.5 mm`) + Crisp Shoulder (`r_fillet = 4.2 mm`) across all 7 families**: Matches real-photo `deflated` (`IMG_2586/2587`, `40.7 mm` straight neck + preserved tied knot pinch `j = 0..8`), eliminating neck shrinkage from `deflated -> standard` and pre-refactor soft funnel shoulders.
  2. **`round` `standard` body**: Restores old `main` circular sphere silhouette (`W = 304.5 mm`, `netA = 806 cm²`, zero vertical oval stretch) paired with the D3 `40.5 mm` straight neck.
  3. **`donut`**: True concentric perfect annulus (`R_out = 166.5 mm`, `R_in = 42.5 mm`, `netA = 820 cm²`, matching `round` visual area) + single-stage continuous compressed neck (`jBase == nAnchorJ`, zero two-tier terrace).
  4. **Balanced visual areas**: Enlarged `donut` (`820 cm²`) & `heart` (`827 cm²`) to match `round` (`806 cm²`); enlarged `rabbit-cookie` (`811 cm²`) to harmonize with `bunny` (`731 cm²`) and `notes` (`773 cm²`).
  5. **Material-governed stretch (no hard length/width/over-MAX caps)**: Tube elongation/widening and unlimited over-MAX gas expansion are governed strictly by `LatexMaterialV3.tensionAndSlope(lambda:)` without artificial hard walls or runaway blowup.
