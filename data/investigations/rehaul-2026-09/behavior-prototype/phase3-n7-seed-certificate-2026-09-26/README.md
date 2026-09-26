# N7 seed infeasibility certificate, first checkpoint

2026-09-26, branch `codex/v2-n7-seed-certificate-2026-09-26`, based on main `f28524d`. This checkpoint implements the certificate output required by `docs/handoff/v2-product-integration-design-2026-09-24.md` §2.3 N7 and §3.4. It does not implement the F1-F4 product fallback or automatically defer a window pair.

## Contract and implementation

`World.seedProjection` retains the original index of each input constraint row, including rows skipped because their mass-metric norm is zero. On NNLS infeasibility it returns every positive Lawson-Hanson solution coefficient with its original row index. The coefficient is the weight in the solver's normalized augmented system, not an unnormalized physical force. If an impossible zero-norm row is detected before NNLS, the result has kind `zeroNorm`, that one row index and no weight. Solver failure continues to return `solverFailed` without a fabricated certificate.

`World.feasibleSeed` maps each certified row back to its `WorldSeedConstraint`, so the point/edge owners identify body-window, body-body, self-contact or ground rows. The certificate travels through `SeedOutcome` into `WorldFrozenSegment.seedCertificate`; the existing `failingEvent` remains the last detected event. `WorldSeedInfeasibilityCertificate.involvedBodies` gives the sorted bodies represented by support rows for eventual F4 accounting. `WorldSeedCertificateRow.bodyWindowPair` resolves an individual row's body/window IDs. The structures do not choose a window for the product's「无解让位」because the design does not specify how to combine multiple support-row weights belonging to one body-window pair; the orchestrator has asked the requirements owner to decide. A zero-norm certificate has no ranking weight, and N7 makes no automatic fallback choice.

The existing W16 squeezed-strip fixture is a useful integration witness: its last `failingEvent` is a self-contact row, while its NNLS support includes rows for both windows. The frozen certificate contains original rows 1 and 7 for the windows, and row 10 for self-contact, with normalized weights about 0.5, 0.5 and 0.707 respectively. Those numbers identify the certificate; they are not a product preference between the two windows.

## Short verification

Run from `behavior-prototype`: `bash phase3-n7-seed-certificate-2026-09-26/run-short.sh green`. It compiles only the local World test binary and runs W16, W25, N7a and N7b. Result: 4/4 passed, recorded in [`math/short-green.log`](math/short-green.log). N7a checks the analytic support `[0, 2]` and weights `1, 1` of two conflicting half-planes with unrelated rows, and an independently impossible zero-norm row with undefined weight. N7b checks owner mapping without choosing or aggregating a pair. W16 checks the certificate reaches the frozen failure and names both windows, although the last event is body self-contact. W25 covers the existing mass-metric projection and fixed-particle path.

Run `bash phase3-n7-seed-certificate-2026-09-26/run-short.sh red` to remove only the assignment of the certificate to the frozen failure record. It compiles, then W16 fails at its intended certificate assertion: 1/1 targeted red, recorded in [`math/short-red.log`](math/short-red.log). The generated mutant and binaries live under `N7_SCRATCH` or the system temporary directory, outside the repository. `git diff --check` passed. No long dynamic run or complete red suite was performed, per the current test deferral.

## Remaining work

After the requirements owner defines pair-weight aggregation, implement the §3.4「无解让位」selector and a red fixture that makes the selected pair differ from the last `failingEvent`; keep it behind the §3.4 settings conditions. N4/F1-F4 then consume `seedCertificate.involvedBodies`, with the documented `failingEvent` fallback for zero-norm and solver-failed paths. This checkpoint can be integrated before that product policy, but it is not full N7/I2c acceptance.

## Q79 follow-up checkpoint

The requirements owner chose to sum all positive NNLS row weights for each body-window pair. `WorldSeedInfeasibilityCertificate.dominantBodyWindowPair` now sorts original row indices before accumulation, sums the weights by pair, then breaks an exact total-weight tie by stable balloon ID and stable window ID supplied by the product caller. It returns World-local body and external indices for the selected pair. A zero-norm certificate returns no ranked pair; the future product consumer must use the last `failingEvent` fallback from §3.4. The body-body row with weight 1.5 in N7c does not compete with the body-window ranking.

`math/q79-short-green.log` records W16, W25, N7a, N7b and N7c passing 5/5. N7c makes one pair's 0.3+0.4 exceed another pair's 0.6, then checks stable balloon and window ID ties and the zero-norm result. `math/q79-short-red-aggregation.log` is the targeted mutation that replaces the sum with the maximum individual row; it must fail N7c's aggregation assertion. This follow-up remains a selector checkpoint: no automatic deferral, F1-F4 product fallback, long dynamic run, or complete red suite was performed. The preceding「Remaining work」paragraph is the first-checkpoint historical state.
