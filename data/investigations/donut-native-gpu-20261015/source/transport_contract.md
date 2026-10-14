# Current immutable fixture Metal transport

`prepare_current.py` defaults off. Preparation requires `--version current-chart-fixture-metal/1`; every output must be a new directory below `prepared/`. The original packet is immutable. The preparer verifies the pinned HANDOFF-MEMBERS index, every indexed payload and all 109 SOURCE-MAP entries before decoding fixtures, and validates all eight fixture value bindings before creating transport tables. JSON fixture values never issue live owner authority. No World, App or compiler is invoked.

The source remains `f6edfb9ddf8c76a6910245776c3305987400364a7349777db287f45a163cb59d`. Required construction is `selected-hole-independent-chart/6-multipatch-count-capacity-CPU-grid8`; required original transport is `selected-hole-logical-draw-owner-transport/6-multipatch-count-capacity-chart-CPU`; material proof is `factorized-independent-chart-original-material/1`, canonical basis `normalized-parabola-exact/1`. The generated transport is separately versioned and is not the legacy affine-chart format or a product renderer receipt.

## Binary interface

All scalar words are little endian. Counts, hashes, ranges and source identities are in each frame's manifest. Empty tables are valid for zero-patch identity frames; host may pad an empty GPU allocation but must preserve its semantic zero count.

| File | Record | Meaning |
|---|---|---|
| vertices.bin | 48 bytes: float2 local, canonical, UV; uint patch, primitive; uint4 logicalParentsXYZ, atlasOrdinal | Three records per draw triangle. Ordinary patch/patch atlas are `0xffffffff`. Each patch world triangle has its own canonical corner data. |
| fields.bin | float4 | Actual captured lambda, shape, distance, zero, for all 1,418 logical vertices, including omitted draw vertices. |
| exactRows.bin | 80 bytes, uint20 | Four 128-bit magnitudes for ax, ay, constant, positive denominator, then sign mask bits0–2 and three zero words. Each magnitude has four low-first UInt32 limbs. |
| filters.bin | float4 lower, float4 upper | Outward enclosing normalized row coefficients. |
| values.bin | float4 high, float4 low | Each row integer coefficient divided by `2^width`; low is the rounded residual. |
| headers.bin | uint4 | canonical barycentric row base, original-UV row base, grid-cut row base, dense atlas pair base. |
| patches.bin | uint4 | global source start, source count, bin start, atlas record count. |
| pairs.bin | uint4 | global source ID, original atlas ordinal, parent record index, composed weight row base. |
| parents.bin | uint4 | Original logical parents xyz, zero. |
| bins.bin | uint2 | Offset/count into binIndices. 64 bins per patch. |
| binIndices.bin | uint | Patch-local atlas-record index, strictly increasing within each bin. |
| probes.bin | 16 bytes float2,uint2 | Canonical binary32 point, patch ordinal, zero; successful exact CPU oracle in probe-oracle.json. |

Supplemental physical.bin is243 float64 pairs; logicalUV.bin is1,418 float64 pairs; triangle/projection buffers and faces.json retain draw/physical/logical domain distinctions. views.json keeps the old three predefined cameras, upgrades every viewport explicitly to512×512, and recomputes Double origin/camera cancellation with the current physical-bbox origin before Float clip transforms. The large translation remains `(1048576,-1048576)`.

## Exact algebra and ownership

For ring position i with r vertices, canonical coordinates are `(i/(r-1),i²/(r-1)²)`. A rational row is `(ax*x+ay*y+c)/den`. Preparation independently checks each source row at its three canonical vertices. Original atlas barycentric rows are reconstructed from its exact original Double UV coordinates. Each atlas row is composed with source original-UV rows using rational arithmetic, normalized to integer coefficients, and checked at `(0,0),(1,0),(0,1)` against independently computed determinant weights.

A source header has three canonical barycentric rows, two original UV rows, eighteen rows `Uaxis-cut` (nine x then nine y), and one three-row composed record per patch atlas record. Full source×atlas preparation is explicit bounded Python preprocessing; it is distinct from the native factorized proof construction and its4096 query ledger. Current largest frame495 has13,450 pairs and41,500 rows. Coefficient tables have an8MiB per-frame cap, replacing the old128KiB assumption.

CPU oracle uses the factorized material proof directly: first closed canonical source, exact UV, domain endpoints and lower closed bin, then the first closed original atlas in that bin. GPU must preserve that order using exact signs of composed rows. Endpoint tests precede binary cut search; UV Float values are diagnostic values and never ownership authority. Only the chosen bin's at most32 records may be inspected. No global atlas fallback, UV clamp, epsilon ownership, old affine fallback or dropped patch is permitted.

Fresh independent arithmetic review found maximum normalized integer magnitude118 bits (source canonical13, originalUV68, atlas-in-UV117, composed118, grid-cut69). Packing refuses any coefficient above128 bits. For finite binary32 input with absolute components below128, scaling by2^149 gives magnitudes below2^156;128-bit coefficients produce products below2^284 and three-term sums below2^286, fitting nine UInt32 limbs. Shader must reject the stated input domain before exact evaluation. These are current fixture bounds, not inherited historical proof. Maximum current source50/grid occupancy23 gives conservative231 predicate signs and36,960 charged fallback word operations at160 per row. These are explicit GPU envelopes, not native CPU ledger claims.

## Evidence and negative controls

Preparation compares exact captured centroid sample owners, UV, weights and actual lambda/shape/distance to the Python factorized oracle. Binary32 seam/node/centroid probes are evaluated at the transported point independently from ideal rational chart coordinates. Rounded boundary points outside exact chart coverage are recorded separately as expected refusals and are not silently clamped or admitted. Every omitted logical vertex also receives its own synthetic impulse field evaluated at a positive-area supporting atlas centroid; expected contribution is exactly1/3.

Value-level controls reject changed/missing logical fields, stale frame/generation, foreign source, mixed geometry, mixed patch association and stale owner revision. Their outcome does not claim new live authority authentication. manifest and receipt pin inputs, generated outputs, explicit version, counts, observed widths and bounded algebra checks. GPU execution, actual App routing, artistic shading/normals, dynamic full-cycle rendering, performance acceptance and release readiness remain separate gates.

`validate_current.py` checks every covered patch sample using the exact factorized rational oracle at reported GPU canonical coordinates and checks every ordinary primitive's declared source ownership. Ordinary material errors are measured at every reported local sample using float64 evaluation of exact rational affine coefficients, with a separately named bounded exact rational subset (default512 ordinary samples per view). The report states this distinction and supplies no invented acceptance tolerance. It also checks every accepted GPU compute probe against its exact CPU result. `prepare_impulses.py` prepares169 additional per-logical-vertex controls over all omitted vertices; each query retains its exact centroid1/3 reference and recomputes the exact oracle at the actual transported binary32 point. Impulse GPU dispatch remains separate from the actual captured-field raster.
