# Rejected streaming CCD candidate

The candidate streamed sort-and-sweep pairs to avoid allocating and sorting the full candidate list on hot CCD queries. It preserved the existing W48 broad-phase coverage, non-finite fallback, and equal-fraction event tie result: W48 passed 1/1, including 400 randomized coverage trials and 2,000 non-finite trials.

The C2G3 comparison used Swift 6 `-O -warnings-as-errors`, Accelerate with one vector-library thread, duration 1.5s, split depth 3, diagnostics off. The prior profile at the matching settings recorded committed CPU 14.898s and wall 16.47s (`phase3-p3g-connections-2026-09-26/math/integrated-c2g3-batched-profile-depth3.log/.time`). The streaming candidate recorded committed CPU 16.492112s and wall 18.20s, while still passing all 161 frames with zero splits, zero failed outer iterations, final knot gap 6.469e-18m, and frame excess 0.858mm. This single run did not demonstrate a speedup, so the implementation was rejected. The time utility returned status 1 after the test passed because `sysctl kern.clockrate` was denied; the reported real/user/sys times were printed.

Limit: only one candidate C2G3 run was made, so timing noise is not separated from callback overhead. No material, neck, contact, CCD, or convergence gate was weakened.
