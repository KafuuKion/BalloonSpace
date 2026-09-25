"""Round-neck v3 copy (RN3-2026-09-25, Q74) of round-neck-v2-2026-09-25/scripts/ssf_certifier_rn2.py at main f1252e9,
still without importing the generator. The v3 rules of frame 'cylneck' (ssf_generator_rn3.py header) are re-derived here:
  * u_c at |w| = beta_u a_c with beta_u 0.89 (the synthesized closing top); w_N(u) is read here from the normal outline
    with its own crossing search (not the generator's interpolation tables);
  * deflated_lateral 'closing_blend': sigma_lat on the rows below u_c, smoothstep sigma_lat -> sigma_n over u_c .. u_k;
  * ramp_law 'angle' (and 'shoulder'): the max closing table re-derived with Simpson's rule on 8001 points (generator:
    trapezoid on 4001) and its own bisection for phi_pk.
  New C12 gates (RN3): deflatedUniformNeckOK (walking each side from u_J down to the waist the deflated half-width never
  exceeds the smallest met so far by more than DEFLATED_UNIFORM_TOL, and the deflated tube rows are at W_D = sigma_lat a_c
  within it: the deflated neck does not widen towards the knot), closingShapeOK (the max closing from
  the root pair to the tube: one slope maximum, i.e. a concave foot and one convex shoulder, peak slope at most
  CLOSING_PEAK_MAX_DEG, and the height from the root pair to the level where the width reaches CLOSING_FULL_FRAC of the
  tube at most CLOSING_HEIGHT_MAX x the max tube half-width: the narrowing is a rounded end, not an early funnel).

Round-neck v2 copy (RN2-2026-09-25) of round-neck-2026-09-25/scripts/ssf_certifier_rn.py at main fd158f2, adjusted to
the Q72 neck (frame 'cylneck' of round-neck-v2-2026-09-25/scripts/ssf_generator_rn2.py), still without importing the
generator (the cylneck frame, the deflated and max maps and the rounded-closing ramp are re-implemented here):
  * junction() rule 'cylneck' (default): cylinder a_c (first vertex past the waist with |w| >= beta_c x the walked
    minimum and an outgoing edge within theta_c of the axis), closing top u_c (level of |w| = beta_u a_c, mean of the two
    sides), band end u_B (level of |w| = beta_B a1, a1 = beta_J a_c, mean of the sides), L_b = c_b a1, u_J = u_B + L_b,
    ramp [u_c - L_k, u_c] with L_k from the ramp law; constants in CYL_DEFAULTS (C8 frameConstantsAtDesignDefault
    requires the sidecar to declare the same values and frame 'cylneck').
  * C8 (cylneck): the deflated boundary equals the design map (cyl_map 'D') within C8_TOL a1; the neck-body target is the
    anisotropic rest (lateral sigma_lat = 1/1.15 of every neck vertex, axial sigma_ax = 0.98 between neck vertices)
    instead of the sigma_neck similarity; the sidecar's sigma_ax, sigma_lat must match the design.
  * C11 (cylneck): Delta = cyl_map('M') - A_body.
  * C12 (cylneck), neck rest = deflated key frame (Q72): the design bulge of the neck region is anisotropic,
    e_W* = LREF sigma_lat / s_M - 1 (widths, +279 %) and e_L* = LREF sigma_ax / s_M - 1 (length, +327 %) against the body
    scale s_M; neckUniformOK now requires |(1 + e)/(1 + e*) - 1| <= NECK_UNIFORM_REL at 25 / 50 / 75 % and for the neck
    region length (replacing the absolute +-0.15 around sigma_neck lambda_std - 1, which assumed the Q57 similarity);
    triangle classes gain 'closing' (u_c <= u < u_r, the knot-scale closing; reported, its boundary is gated by kinkOK and C6
    is on the knot block; the knot-triangle bound stays on 'tie'); noBumpOK is
    taken on the neck and band vertices (u_J - L_b <= u < ramp top; the ramp is the designed convex closing);
    kept gates: widths non-decreasing (waistOK), no bump (noBumpOK), no thin cone (neckTaperOK), flare, visibility, knot,
    C1 chord, turning, chainJump, body rows. New gates:
      kinkOK: every outer vertex from the closing top u_c up to the band end turns by at most KINK_MAX_DEG at max, and on
        the knot-scale block (u >= u_c) the max turning equals the normal turning within CLOSING_TURN_TOL_DEG (the knot
        and closing are a similarity; their corners are those of the normal key frame);
      lambdaMaxOK: no boundary edge stretches beyond lambda_max relative to the deflated key frame (length ratio) and no
        triangle beyond lambda_max (1 + TRI_LAMBDA_TOL) (sqrt of the area ratio; the same measures the report of the
        SSF-Q67 batch used; the interior points are mean-value combinations of the boundary, see the gate's comment).
  The RN-2026-09-25 rules ('fullneck', 'neck', 'rootwidth') are kept (frame_rule in design=...).

Header of the RN-2026-09-25 copy:
Round-neck batch copy (RN-2026-09-25) of candidate-tri-state-reference-ssf-2026-09-23/scripts/ssf_certifier.py at main
84be7d4, adjusted to the Q69 neck region (frame 'fullneck' of round-neck-2026-09-25/scripts/ssf_generator_rn.py), still
without importing the generator:
  * junction() rule 'fullneck' (default): vertices of the closing ramp (u >= u_r - L_k) always belong to the neck;
    above it the walk from the root pair stops at the first vertex whose outgoing edge makes >= theta_J with the nozzle
    axis; the shoulder band ends where the outline half-width first reaches beta_B x a1 (linear on the crossing edge),
    L_b = u_J - that level, clipped to [Lb_min_factor, Lb_max_factor] x a1. C7, C8, C9, C11 and C12 read L_b and L_k from
    junction() instead of Lb_factor x 2 a1. Design constants in FRAME_DEFAULTS (theta_J 25 deg, beta_B 4, clip 0.5 and
    6, Lk_factor 1); C8 frameConstantsAtDesignDefault also requires the declared frame rule 'fullneck'.
  * C12, new neck-region items (gates), on material sections of the normal state at the ramp top u_r - L_k, 25 / 50 /
    75 % of the neck region [u_J, u_r - L_k], the neck top u_J and the shoulder u_J - L_b:
      neckUniformOK: e_W at 25 / 50 / 75 % and e_L of the neck region (centreline ramp top -> u_J) within
        NECK_UNIFORM_TOL of the design bulge sigma_neck lambda_std - 1 (the whole neck region bulges alike, Q69);
      noBumpOK: no outer vertex of the neck region and the band (u_J - L_b <= u < u_r - 2 h_k; the knot closing corner
        is excluded) turns convex at max by more than CONVEX_TURN_MAX_DEG beyond its convex turning at normal (the
        bulge-plus-tube outline of the SSF-Q67 round gains a convex corner of about 20 deg there);
      widths non-decreasing at max from the ramp top to the shoulder (replaces the 269 upper-neck steps);
      neckTaperOK: at max the neck width at 25 % is at least NECK_TAPER_MIN of the width at u_J (no thin cone);
    the 269 upper-neck domain (root to twice the root width) lies inside the closing ramp for the new neck, so its
    visibility, width steps and flare are reported only; flareOK is taken on the new sections (root growth over the
    50 % growth).

Independent tri-state certifier (design doc section 3.5, C1-C7).

The certified object is the path the 2.x data Kernel actually replays:
  fill <= 0.5: lerp(deflated, normal, 2f); fill > 0.5: lerp(normal, max, 2f-1)
  (data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift:334-349),
  interior material points rebuilt from each keyframe boundary with the asset meanValueWeights
  (probe/AssetAdapter.swift:316-337).
This file does not import the generator. The only shared module is areatable_replica.py (a replica of the Swift
AreaTableBuilder). Generator-only checks (C5 target band, C7) read the generator's declared constants from its sidecar
JSON and recompute the geometric quantities here with their own code.

mode='generator': C1-C10 with the C5 target band.  mode='manual': C1, C3-C6 with C5 reduced to hole area > 0 and C6
reduced to nozzle identity, order and axis (second-round decision 7: the knot-block similarity is reported only).

Second round (design doc section 0, decisions 3 to 7), all targets recomputed here from the design constants:
  * C5 (generator): per-hole target rho_H_eff = max(rho_H, rho_tube(f)), f = hole area / outer-loop area of normal
    (decision 4); the slit test uses the area second moments of the hole polygon (shape) instead of the vertex PCA,
    which the tangential slip of the hole vertices changes without changing the shape (both are reported);
  * C7 / C8 neck frame (decision 5): junction at beta_J x h_k (h_k = largest |w| of the knot and lip points, the lip
    half-width of the synthesized neck), a1 = largest |w| of the neck set, L_b = Lb_factor x 2 a1; C8 targets: the
    knot and lip points sigma_n = 0.98, the neck-body vertices (neck set, u_J <= u <= u_r - L_k, L_k = Lk_factor x h_k,
    |w| <= a1) sigma_neck =
    lambda_std^(-1/2), the body (u < u_J - L_b) sigma_b = 1/lambda_std;
  * C9 (generator gate, reported in both modes; new): coarse deflated check ("small, not a large bulge"; named
    recognisability in round 2, but the second-round review E1 showed that its residual is affine-insensitive enough to
    pass a 1.6:1 anisotropic stretch of the deflated state, so recognisability rests on C8 plus visual inspection). (a) net excess
    (A_D/A_N)/sigma_b^2 <= 1.5: the deflated state may exceed the pure body shrink by at most half; (b) body residual:
    the deflated outer vertices outside the neck set, similarity-fitted (Umeyama) to normal, max residual in normal
    scale / sqrt(A_N) <= 0.35. Both thresholds were fixed from the round-1 numbers before any round-2 run: round-1
    seven assets (a) 1.08-1.25, (b) 0.17-0.26; round-1 new-cloud-nodecal 2.46 and 0.88, syn-thinring 1.67 and 0.47,
    red control syn-uarm 1.32 and 1.0. Also reported: deflated neck length / body length (axial, lip midpoint to the
    lowest neck-set vertex against the axial extent of the body vertices), with the normal value for comparison;
  * C10 (generator gate, new): max outer loop larger than normal (positive requirement "max bigger"; decision 4).

Second-round review (task TSR-SSF-R2-2026-09-23, review fixes):
  * C5 (generator) placement (N1): every max hole centroid must be the image of its normal centroid under the body
    similarity of the design, c + e^{s_m/2} (c_j - c) (c = normal material area centroid, computed here; s_m the declared
    flow length, as in C7), within HOLE_PLACEMENT_TOL x sqrt(normal hole area); the Umeyama similarity of the outer ring
    is reported as a second image;
  * C5 (generator) target band (N5): rho_H_eff = max(rho_H, rho_tube(f)) for every hole regardless of the sidecar's
    'tube' and 'sink' switches (script-level red-control and comparison entries); rho_H is a swept style constant (Q55),
    read from the sidecar and reported against the design default 0.72;
  * C8 deflated design map (N2): every boundary vertex of the deflated key frame must equal the decision-5 map F of the
    normal key frame (re-derived here in closed form, design_deflated), within C8_TOL x a1. This gates the axial scale
    of the neck body even when the neck-body core has fewer than two vertices or its two vertices sit on opposite sides.

C8 (generator only, added after the stage A review, finding C-1; not in the design 3.5 table): the generator's own
endpoint targets. The targets are computed here from the design constants (3.1) and the asset's lambda fields, not read
from the sidecar; the sidecar's declared values must match them.
  * max net-area ratio within 1e-3 (relative) of rho_A = (0.985 lambda_max / lambda_std)^2;
  * deflated nozzle: the six nozzle points are a sigma_n = 0.98 similarity of normal (15 pairwise distance ratios within
    1e-3 of sigma_n). The knot pair distance is the knot spring rest length (probe/AssetAdapter.swift:166-172);
  * deflated body: every boundary vertex with u < u_J - L_b (certifier's own neck frame on normal) is a
    sigma_b = 1/lambda_std similarity of normal (all pairwise distance ratios within 1e-3 of sigma_b).

SSF-Q67 batch (2026-09-25; Q57 ruling, Q67, Q68; SSF design addendum "按Q67的max颈部项"; local-fill design 2.13, gate LF0b):
  * M_SSF = max - maxNeckDisplacement (0 when the asset has no such field) is the source-flow max without the Q67 neck
    term. C5 (max hole items, placement), C7 (hole law), C8 (net-area term) and the body scale of C6 read M_SSF; C1, C3,
    C4, C6 (knot pairs) and C10 read the actual max.
  * Design constants, never read from the sidecar: lambda fraction LAMBDA_FRACTION_DESIGN (Q68), rho_A =
    (fraction lambda_max / lambda_std)^2, LREF = fraction lambda_max, S_B = sqrt(rho_A), sigma_n = 0.98, sigma_neck =
    lambda_std^(-1/2), neck frame beta_J = 1.3, Lb_factor = 1.5, Lk_factor = 1.0. C7 and C8 use them;
    frameConstantsAtDesignDefault (the sidecar declares the same six values) is part of C8 and C11.
  * C11 (generator): Delta re-derived here in closed form (design_deflated with sigma_b -> S_B, sigma_neck ->
    LREF sigma_neck, sigma_n -> S_B, minus the body-row similarity), against the asset's maxNeckDisplacement within
    C11_TOL a1 per vertex.
  * C12 (generator, gate LF0b): per-class triangle area stretch relative to the deflated key frame against LREF (body,
    ears and stems, band, neck body), knot block (max/normal = S_B, body-basis 269 normalization 1, knot triangles bounded,
    ramp between knot and neck), C1 chord ratio, upper-neck widths non-decreasing, no flare, turning increase and
    absolute bound, chainJump against the proportional (M_SSF) baseline, body rows (hole-free shapes: body-basis 269
    scale 1 within 1e-3 and a similarity of normal within 1e-3 a1; shapes with holes: report only), visibility e_L and
    e_W of the 269 upper neck; hole rings, neck_main readings, the net area over M_SSF and the edges and triangles whose
    stretch relative to deflated exceeds lambda_max reported only.
  * Review fixes (task SSF-Q67-2026-09-25): in generator mode C11 and C12 run whenever the design has the neck term or
    the asset carries maxNeckDisplacement, also without a sidecar; a missing sidecar fails C7 and C8 (and through
    frameConstantsAtDesignDefault C11) instead of dropping them (S1). The former body term |sM - sMS| g269 is 0 whenever
    C11 holds and is kept as a report (S4).
  certify(..., design=dict(lambda_fraction=0.985, neck_max=False)) certifies the decision-274 round-2 assets as before
  (no C11, C12).
"""
import json
import math

import numpy as np

from areatable_replica import build as build_area_tables

NFILL = 65
SIGMA_N = 0.98          # design 3.1: deflated knot block similarity ratio
LAMBDA_FRACTION_DESIGN = 0.995   # Q68 (decision 274 round 2: 0.985): rho_A = (fraction lambda_max / lambda_std)^2
RHO_A_FACTOR = LAMBDA_FRACTION_DESIGN
DESIGN_DEFAULT = dict(lambda_fraction=LAMBDA_FRACTION_DESIGN, neck_max=True)
C11_TOL = 1e-3          # x a1, per boundary vertex
# gate LF0b (local-fill design section 8, provisional values)
LF0B_CLASS_TOL = dict(body=0.03, earStem=0.03, band=0.05, neck=0.10)
# knotTriangleMax0985: the knot-triangle bound 1.40 of the design, set on the static measurements at fraction 0.985 (knot
# stretch S_B / sigma_n = 1.34); the knot block follows S_B, so the bound is rescaled by fraction / 0.985 (Q68: the
# tolerances computed at 0.985 are recomputed at the new fraction), 1.4142 at 0.995
LF0B = dict(knotSimilarityTol=1e-3, knot269Tol=0.005, knotTriangleMax0985=1.40, c1MinChordRatio=0.5, flareMax=2.0,
            turnIncreaseMaxDeg=30.0, turnAbsMaxDeg=110.0, chainJumpFactorMax=2.5, body269Tol=1e-3, visibilityMin=0.07,
            bodyResidualTolA1=1e-3)
C8_TOL = 1e-3
BETA_J_DEFAULT = 1.3    # second round: junction at 1.3 x knot-block half-width
C9_NET_EXCESS = 1.5
C9_BODY_RESIDUAL = 0.35
RHO_H_DESIGN = 0.72     # design 3.1 / Q55 default max hole-area ratio (style constant, swept)
HOLE_PLACEMENT_TOL = 1e-3
FRAME_DEFAULTS = dict(beta_J=1.3, Lb_factor=1.5, Lk_factor=1.0, theta_J=25.0, beta_B=4.0, Lb_min_factor=0.5,
                      Lb_max_factor=6.0)   # RN-2026-09-25 'fullneck' frame constants (beta_J, Lb_factor unused by it)
FRAME_RULE = 'fullneck'
NECK_UNIFORM_TOL = 0.15      # e_W and e_L of the neck region against sigma_neck lambda_std - 1
CONVEX_TURN_MAX_DEG = 5.0    # per-vertex increase of the convex turning, normal -> max, of the neck-region and band vertices
BUMP_KNOT_ZONE = 2.0         # x h_k above the root pair: the knot closing corner, excluded from the bump check
NECK_TAPER_MIN = 0.6         # max-state neck width at 25 % over the width at u_J (SSF-Q67 round 0.51, the thin cone)
# RN2-2026-09-25 frame 'cylneck' (Q72), the new default rule
CYL_DEFAULTS = dict(sigma_ax=0.98, sigma_lat=1 / 1.15, theta_c=3.0, beta_c=1.3, beta_u=0.95, beta_Jc=1.02, beta_Bc=6.5, c_b=7.25,
                    r_a=0.15, p_l=2.0, c_H=6.0, eta_R=0.5, band_rule='arc', m_f=1.5)
# the previous round's constants (red control RN2-R6 reads the previous asset in its own frame)
CYL_PREV = dict(CYL_DEFAULTS, c_b=4.5, c_H=5.0, band_rule='law', m_f=None)
# RN3-2026-09-25 (Q74): v3 rules and constants (the design; not read from the sidecar). CYL_V2 reads the v2 asset in its frame
CYL_V2 = dict(CYL_DEFAULTS, beta_u=0.95, blend_top='root', knot_block='taper', deflated_lateral='smoothstep', ramp_law='v2')
CYL_DEFAULTS = dict(CYL_DEFAULTS, c_H=4.0, beta_u=0.89, knot_block='taper', deflated_lateral='closing_blend', ramp_law='angle',
                    ramp_eta_pk=0.4, ramp_phi0=35.0,
                    ramp_alpha=1.5, ramp_beta=1.5, ramp_k0=0.1, ramp_turn=11.0, ramp_p=6.0,
                    blend_top='knot')
CYL_PREV = dict(CYL_PREV, knot_block='taper', deflated_lateral='smoothstep', ramp_law='v2')
# the v2 generator declares none of the v3 keys: CYL_V2 carries them as None (read as the v2 rules)
CYL_V2 = dict(CYL_V2, **{k: None for k in CYL_DEFAULTS if k not in CYL_V2}, knot_block=None, deflated_lateral=None, ramp_law=None,
              blend_top=None)
DEFLATED_UNIFORM_TOL = 1e-3   # |w_D| / W_D - 1 of the deflated neck boundary vertices (root pair to u_J)
CLOSING_PEAK_MAX_DEG = 65.0   # peak slope of the max closing (angle to the axis)
CLOSING_FULL_FRAC = 0.97      # closing height is read up to the level where the max width reaches this fraction of the tube
CLOSING_HEIGHT_MAX = 1.0      # ... at most this many max tube half-widths above the root pair (v2 about 1.5)
CLOSING_FLAT_DEG = 0.3        # slope changes below this per vertex are ignored when counting the slope maxima
FRAME_RULE = 'cylneck'
NECK_UNIFORM_REL = 0.03      # (1 + e)/(1 + e*) - 1 of the neck region widths and length (cylneck)
KINK_MAX_DEG = 12.0          # per-vertex turning at max from the closing top to the band end (cylneck)
CLOSING_TURN_TOL_DEG = 1.0   # knot-scale block: max turning = normal turning within this (cylneck)
TRI_LAMBDA_TOL = 0.0         # lambdaMaxOK: triangles (sqrt of the area ratio to deflated) up to lambda_max (1 + this); edges strict
                             # (RN2 fix round: strict, normal and max; the previous round allowed 2 % on the max only)
STRETCH_MIN = 1.0            # onlyStretchOK: every edge and every triangle's smaller principal stretch, deflated -> normal and
                             # normal -> max, at least this
NECK_TUBE_STRETCH_MIN = 0.98  # ... except triangles of the neck tube (centroid u >= u_J), Q72 allowance (normal about as long
                             # as deflated; the rounded closing shears its triangles, see README)
RENDER_EPS_REL = 1e-5        # renderFlipOK: replica of BalloonRenderMesh.build (level 2): fan sub-triangle cross product
                             # <= RENDER_EPS_REL x bbox area of the normal key frame counts as flipped


def cyl_ramp(frac, lmax, lstd, a_c, cd, n=8001):
    """rounded-closing ramp of the max map, re-derived here: returns eta, q (normal distance from u_c), b and H.
    b(eta) = S_B + (LREF sigma_lat - S_B) F, F = 6 e^2 - 8 e^3 + 3 e^4; slope tan(phi) = (LREF sigma_lat - S_B) F'/c_H;
    axial stretch a = S_B R + LREF sigma_ax cos(phi) (1 - R), R = S((eta_R - eta)/eta_R); q = H int de / a, H = c_H a_c.
    Simpson's rule on n points (the generator uses the trapezoid rule on 4001, so L_k agrees to about 1e-9 m)."""
    lref = frac * lmax
    SB = lref / lstd
    B, A = lref * cd['sigma_lat'], lref * cd['sigma_ax']
    e = np.linspace(0.0, 1.0, n)
    Fp = 12.0 * e * (1.0 - e) ** 2
    R = smooth((cd['eta_R'] - e) / cd['eta_R'])
    a = SB * R + A * (1.0 - R) / np.sqrt(1.0 + ((B - SB) * Fp / cd['c_H']) ** 2)
    f = 1.0 / a
    H = cd['c_H'] * a_c
    # cumulative Simpson on pairs of intervals, trapezoid for the odd remainder points
    q = np.zeros(n)
    h = e[1] - e[0]
    q[1:] = np.cumsum(0.5 * h * (f[1:] + f[:-1]))
    idx = np.arange(2, n, 2)
    simp = np.cumsum(h / 3.0 * (f[idx - 2] + 4 * f[idx - 1] + f[idx]))
    q[idx] = simp
    q[idx[:-1] + 1] = simp[:-1] + 0.5 * h * (f[idx[:-1]] + f[idx[:-1] + 1])
    b = SB + (B - SB) * (6 * e ** 2 - 8 * e ** 3 + 3 * e ** 4)
    return dict(eta=e, q=H * q, b=b, H=H, Lk=float(H * q[-1]))


def cyl_ramp_v3(frac, lmax, lstd, Xr, Xc, a_c, cd, n=8001):
    """ramp law 'shoulder' re-derived here (Simpson's rule): F' ~ (k0 + e^alpha)(1 - e)^beta normalised, phi =
    atan((Xc - Xr) F'/H), a = S_B R + A (1 - R), A = smooth minimum (power p) of LREF sigma_ax cos(phi) and K H / |phi'|,
    q = H int de / a; returns eta, q, X, phi, H, Lk"""
    lref = frac * lmax
    SB = lref / lstd
    e = np.linspace(0.0, 1.0, n)
    H = cd['c_H'] * a_c
    if cd['ramp_law'] == 'angle':
        e0, ph0 = cd['ramp_eta_pk'], math.radians(cd['ramp_phi0'])
        lo, hi = ph0, math.radians(89.0)
        for _ in range(80):
            pk = 0.5 * (lo + hi)
            ph = np.where(e <= e0, ph0 + (pk - ph0) * smooth(e / e0), pk * (1.0 - smooth((e - e0) / (1.0 - e0))))
            lo, hi = (pk, hi) if H * _cum_simpson(np.tan(ph), e)[-1] < Xc - Xr else (lo, pk)
        pk = 0.5 * (lo + hi)
        phi = np.where(e <= e0, ph0 + (pk - ph0) * smooth(e / e0), pk * (1.0 - smooth((e - e0) / (1.0 - e0))))
        Fi = _cum_simpson(np.tan(phi), e)
        Fi = Fi / Fi[-1]
    else:
        Fp = (cd['ramp_k0'] + e ** cd['ramp_alpha']) * (1.0 - e) ** cd['ramp_beta']
        Fi = _cum_simpson(Fp, e)
        Fp, Fi = Fp / Fi[-1], Fi / Fi[-1]
        phi = np.arctan((Xc - Xr) * Fp / H)
    dphi = np.abs(np.gradient(phi, e))
    A1 = lref * cd['sigma_ax'] * np.cos(phi)
    K = math.radians(cd['ramp_turn']) * 1e3
    A2 = np.where(dphi > 1e-12, K * H / np.maximum(dphi, 1e-300), np.inf)
    A = (A1 ** -cd['ramp_p'] + A2 ** -cd['ramp_p']) ** (-1.0 / cd['ramp_p'])
    R = smooth((cd['eta_R'] - e) / cd['eta_R'])
    a = SB * R + A * (1.0 - R)
    q = H * _cum_simpson(1.0 / a, e)
    return dict(eta=e, q=q, X=Xr + (Xc - Xr) * Fi, phi=phi, H=H, Lk=float(q[-1]), law='shoulder')


def side_width(P, O, ax, pp, start, step, n, lev):
    """half-width of the normal outline side walked from vertex start by step at the level lev (first crossing)"""
    j = start
    for _ in range(n // 3):
        k = (j + step) % n
        uj, uk = float((P[j] - O) @ ax), float((P[k] - O) @ ax)
        if (uj - lev) * (uk - lev) <= 0 and uj != uk:
            t = (lev - uj) / (uk - uj)
            return abs(float(((1 - t) * P[j] + t * P[k] - O) @ pp))
        j = k
    return None


def junction_cyl(asset, cd, frac=LAMBDA_FRACTION_DESIGN):
    """frame 'cylneck' on the normal key frame (independent of the generator code; see the file header)"""
    P = asset.N
    n = [L for L in asset.loops if L['kind'] == 'outer'][0]['count']
    lip = asset.noz['lips']
    O = (P[lip[0]] + P[lip[1]]) / 2
    u = (P[:n] - O) @ asset.ax
    w = (P[:n] - O) @ asset.pp
    aw = np.abs(w)
    r0, r1 = asset.root
    kl = list(asset.noz['knot']) + list(asset.noz['lips'])
    h_k = float(np.max(aw[kl]))
    u_r = float(max(u[r0], u[r1]))

    def edge_deg(i, j):
        e = P[j] - P[i]
        return math.degrees(math.atan2(abs(float(e @ asset.pp)), abs(float(e @ asset.ax))))

    def crossing(j, step, target):
        for _ in range(n // 3):
            k = (j + step) % n
            if aw[k] >= target:
                t = (target - aw[j]) / (aw[k] - aw[j]) if aw[j] < target else 0.0
                return float(u[j] + t * (u[k] - u[j]))
            j = k
        return None
    sides = []
    for start, step in ((r0, -1), (r1, 1)):
        j, lo, jlo = start, aw[start], start
        hit = None
        for _ in range(n // 3):
            j = (j + step) % n
            if aw[j] < lo:
                lo, jlo = aw[j], j
            if aw[j] >= cd['beta_c'] * lo and edge_deg(j, (j + step) % n) < cd['theta_c']:
                hit = j
                break
        if hit is None:
            return None
        sides.append((hit, jlo, step))
    a_c = float(np.mean([aw[j] for j, _, _ in sides]))
    a1b = cd['beta_Jc'] * a_c
    lev_c = [crossing(jlo, st, cd['beta_u'] * a_c) for _, jlo, st in sides]
    lev_b = [crossing(j, st, cd['beta_Bc'] * a1b) for j, _, st in sides]
    if None in lev_c or None in lev_b:
        return None
    u_c, u_B = float(np.mean(lev_c)), float(np.mean(lev_b))
    Lb = cd['c_b'] * a1b
    uJ = u_B + Lb
    lstd = sorted({c['lambdaStd'] for c in asset.d['chambers']})[0]
    cd = dict(cd)
    kb = cd.get('knot_block', 'taper')
    if kb == 'root':
        u_c = float(min(u[r0], u[r1]))
    # RN3: w_N(u) by the crossing search from each root vertex, from the root side towards the band (the root vertex
    # with the higher level: the walk starts one vertex towards the knot so that the level u_c is crossed)

    def wN(levels):
        out = []
        for lev in np.atleast_1d(levels):
            ws = [side_width(P, O, asset.ax, asset.pp, (r + (1 if st < 0 else -1)) % n, st, n, float(lev))
                  for r, st in ((r0, -1), (r1, 1))]
            out.append(np.nan if None in ws else 0.5 * (ws[0] + ws[1]))
        return np.array(out)
    W_D = cd['sigma_lat'] * a_c
    if cd.get('ramp_law', 'v2') in ('shoulder', 'angle'):
        SBc = frac * asset.d['lambdaMax'] / lstd
        ramp = cyl_ramp_v3(frac, asset.d['lambdaMax'], lstd, SBc * float(wN(u_c)[0]), frac * asset.d['lambdaMax'] * W_D, a_c, cd)
    else:
        ramp = cyl_ramp(frac, asset.d['lambdaMax'], lstd, a_c, cd)
    Lk = ramp['Lk']
    neck = list(asset.noz['vertices'])
    for start, step in ((r0, -1), (r1, 1)):
        j = start
        for _ in range(n // 3):
            j = (j + step) % n
            if u[j] < uJ:
                break
            if j not in neck:
                neck.append(j)
    a1 = float(np.max(aw[neck]))
    jn = dict(O=O, uJ=uJ, uJ_walk=uJ, a1=a1, a2=2 * a1, hwr=float(0.5 * np.linalg.norm(P[r0] - P[r1])), neck=neck, h_k=h_k,
              u_k=float(np.min(u[kl])), u_r=u_r, Lb=Lb, Lb_geom=Lb, Lk=Lk, rule='cylneck', u_c=u_c, a_c=a_c, a1_band=a1b,
              u_B=u_B, ramp_top=u_c - Lk, ramp=ramp, cd=cd, beta_B=cd['beta_Bc'], band=None, wN=wN, W_D=W_D)
    if cd.get('band_rule', 'law') == 'arc':
        jn['band'] = cyl_band(asset, jn, u, w, n, frac)
        if jn['band'] is None:
            return None
    return jn


def _cum_simpson(f, x):
    """cumulative integral of samples f on the uniform grid x (Simpson on pairs, trapezoid on the odd points)"""
    h = x[1] - x[0]
    out = np.zeros(len(x))
    out[1:] = np.cumsum(0.5 * h * (f[1:] + f[:-1]))
    idx = np.arange(2, len(x), 2)
    simp = np.cumsum(h / 3.0 * (f[idx - 2] + 4 * f[idx - 1] + f[idx]))
    out[idx] = simp
    out[idx[:-1] + 1] = simp[:-1] + 0.5 * h * (f[idx[:-1]] + f[idx[:-1] + 1])
    return out


def cyl_band(asset, jn, u, w, n, frac):
    """band rule 'arc' re-derived here (generator ARC_BAND_DOC; not imported): per side the normal band polyline from the
    u_J point to the u_B point (linear on the crossing edges), the max flare curve with tangent angle theta_B S(z^m_f)
    (theta_B from the crossing edge at u_B), arc Sigma = (S_B |w_B| - LREF sigma_lat |w_J|) / int sin, the edge ratio
    r(s) = S_B + (r_0 - S_B)(1 - S(s/L))^q with q from sigma(L) = Sigma (Gauss-Legendre for the q equation, Simpson for the
    curve), both sides' axial runs scaled to their mean end H1. Returns per-side vertex data, or None when infeasible."""
    cd = jn['cd']
    P = asset.N
    lstd = sorted({c['lambdaStd'] for c in asset.d['chambers']})[0]
    lref = frac * asset.d['lambdaMax']
    SB = lref / lstd
    r0 = lref * cd['sigma_ax']
    m = cd['m_f']
    uJ, uB = jn['uJ'], jn['u_B']
    gx, gw = np.polynomial.legendre.leggauss(400)
    gx = 0.5 * (gx + 1.0)
    gw = 0.5 * gw
    sides = []
    for start, step in ((asset.root[0], -1), (asset.root[1], 1)):
        seq = [start]
        j = start
        for _ in range(n // 2):
            j = (j + step) % n
            seq.append(j)
            if u[j] < uB:
                break
        else:
            return None
        kJ = next(k for k in range(1, len(seq)) if u[seq[k]] < uJ)
        kB = len(seq) - 1

        def at(k, lev):
            a, b = seq[k - 1], seq[k]
            return P[a] + (lev - u[a]) / (u[b] - u[a]) * (P[b] - P[a])
        PJ, PB = at(kJ, uJ), at(kB, uB)
        ids = [seq[k] for k in range(kJ, kB)]
        pl = np.vstack([PJ] + [P[i] for i in ids] + [PB])
        sa = np.r_[0.0, np.cumsum(np.hypot(*np.diff(pl, axis=0).T))]
        L = float(sa[-1])
        e = P[seq[kB]] - P[seq[kB - 1]]
        sg = 1.0 if float((PB - jn['O']) @ asset.pp) > 0 else -1.0
        thB = math.atan2(sg * float(e @ asset.pp), -float(e @ asset.ax))
        wJ, wB = abs(float((PJ - jn['O']) @ asset.pp)), abs(float((PB - jn['O']) @ asset.pp))
        z = np.linspace(0.0, 1.0, 20001)
        th = thB * smooth(z ** m)
        Is, Ic = _cum_simpson(np.sin(th), z), _cum_simpson(np.cos(th), z)
        XJ, XB = lref * cd['sigma_lat'] * wJ, SB * wB
        Sig = (XB - XJ) / Is[-1]
        Jt = (Sig / L - SB) / (r0 - SB)
        if not (XB > XJ and 0.0 < Jt < 1.0):
            return None
        lo, hi = -10.0, 10.0
        for _ in range(100):
            mid = 0.5 * (lo + hi)
            v = float(np.sum(gw * (1.0 - smooth(gx)) ** math.exp(mid)))
            lo, hi = (mid, hi) if v > Jt else (lo, mid)
        q = math.exp(0.5 * (lo + hi))
        x = np.linspace(0.0, 1.0, 20001)
        Fi = _cum_simpson((1.0 - smooth(x)) ** q, x)
        zz = L * (SB * x + (r0 - SB) * Fi) / Sig
        zv = np.interp(sa[1:-1] / L, x, zz)
        sides.append(dict(ids=ids, sign=sg, X=XJ + Sig * np.interp(zv, z, Is), H=Sig * np.interp(zv, z, Ic), H1=float(Sig * Ic[-1]),
                          L=L, Sigma=Sig, q=q, J=Jt, thetaB=thB, wJ=wJ, wB=wB))
    H1 = float(np.mean([sd['H1'] for sd in sides]))
    for sd in sides:
        sd['H'] = sd['H'] * H1 / sd['H1']
    return dict(sides=sides, H1=H1, SB=SB, lref=lref)


def cyl_map(asset, jn, which, frac=LAMBDA_FRACTION_DESIGN, X=None):
    """deflated ('D') or max ('M') map of frame 'cylneck' applied to the normal boundary (or to X): F = O + h(u) a +
    s(u) w p, h(0) = 0; rows: knot-scale block u >= u_c (sigma_n / S_B), ramp (D: axial sigma_ax, lateral sigma_n ->
    sigma_lat smoothstep in the normal distance; M: the rounded closing, height H eta, lateral b(eta)), neck (sigma_ax,
    sigma_lat), band (axial sigma_b + (sigma_ax - sigma_b) S((xi - 1 + r_a)/r_a), lateral sigma_b (sigma_lat/sigma_b)^(S(xi)^p_l)),
    body sigma_b; M = LREF x D above the ramp"""
    cd = jn['cd']
    lstd = sorted({c['lambdaStd'] for c in asset.d['chambers']})[0]
    lref = frac * asset.d['lambdaMax']
    SB, sb = lref / lstd, 1.0 / lstd
    sax, slat, sn = cd['sigma_ax'], cd['sigma_lat'], SIGMA_N
    Xn = asset.N[:asset.nb] if X is None else X
    R = Xn - jn['O']
    u, w = R @ asset.ax, R @ asset.pp
    uc, Lk, uJ, Lb, ra, pl = jn['u_c'], jn['Lk'], jn['uJ'], jn['Lb'], cd['r_a'], cd['p_l']
    top = uc - Lk
    k = sn if which == 'D' else SB
    lam = 1.0 if which == 'D' else lref
    h = np.zeros_like(u)
    s = np.zeros_like(u)
    m0 = u >= uc
    h[m0], s[m0] = k * u[m0], k
    m1 = (u < uc) & (u >= top)
    cb = cd.get('deflated_lateral', 'smoothstep') == 'closing_blend'
    if which == 'D':
        h[m1] = sn * uc - sax * (uc - u[m1])
        s[m1] = slat if cb else sn + (slat - sn) * smooth((uc - u[m1]) / Lk)
        if cb:
            ub_ = jn['u_r'] if cd.get('blend_top', 'root') == 'root' else jn['u_k']
            m0c = m0 & (u < ub_)
            s[m0c] = slat + (sn - slat) * smooth((u[m0c] - uc) / (ub_ - uc))
        h_top = sn * uc - sax * Lk
    else:
        rp = jn['ramp']
        et = np.interp(uc - u[m1], rp['q'], rp['eta'])
        h[m1] = SB * uc - rp['H'] * et
        s[m1] = np.interp(et, rp['eta'], rp['X']) / jn['wN'](u[m1]) if rp.get('law') == 'shoulder' else np.interp(et, rp['eta'], rp['b'])
        h_top = SB * uc - rp['H']
    m2 = u < top
    uu = u[m2]
    # axial: int_uu^top h'_D
    neck_len = top - np.maximum(uu, uJ)
    ub = np.clip(uu, uJ - Lb, uJ)
    z = np.clip(((ub - (uJ - Lb)) / Lb - 1 + ra) / ra, 0.0, 1.0)
    band = sb * (uJ - ub) + (sax - sb) * Lb * ra * (0.5 - (z ** 3 - z ** 4 / 2))
    body = sb * np.maximum((uJ - Lb) - uu, 0.0)
    h[m2] = h_top - lam * (sax * neck_len + band + body)
    xi = np.clip((uu - (uJ - Lb)) / Lb, 0.0, 1.0)
    s[m2] = lam * np.where(uu >= uJ, slat, sb * (slat / sb) ** (smooth(xi) ** pl))
    bd = jn.get('band')
    if bd is not None:
        # band rule 'arc': h at u_J from the neck rows, body rows below the flare end, band vertices along the arc
        hJ = h_top - lam * sax * (top - uJ)
        hB = hJ - bd['H1'] / (lref / lam)
        sc = sb if which == 'D' else SB
        uB = jn['u_B']
        mb = u <= uB + 1e-12
        h[mb] = hB - sc * (uB - u[mb])
        s[mb] = sc
        mid = (u > uB + 1e-12) & (u < uJ)
        h[mid] = np.nan
        s[mid] = np.nan
    F = jn['O'] + h[:, None] * asset.ax + (s * w)[:, None] * asset.pp
    if bd is not None and X is None:
        for sd in bd['sides']:
            for k, i in enumerate(sd['ids']):
                F[i] = jn['O'] + (hJ - sd['H'][k] / (lref / lam)) * asset.ax + sd['sign'] * sd['X'][k] / (lref / lam) * asset.pp
    return F


def rho_tube(f, rho_A):
    """Decision 4, independent of the generator: equal-area annulus, centre-line kept, thickness takes the growth."""
    if f <= 0:
        return 0.0
    t = math.sqrt(f)
    r = ((1.0 + t) - rho_A * (1.0 - t)) / (2.0 * t)
    return max(r, 0.0) ** 2


def poly_centroid(Q):
    """area centroid of polygon Q (either orientation)."""
    x, y = Q[:, 0], Q[:, 1]
    xn, yn = np.roll(x, -1), np.roll(y, -1)
    cr = x * yn - xn * y
    return np.array([((x + xn) * cr).sum(), ((y + yn) * cr).sum()]) / (3.0 * cr.sum())


def _int_smooth(x, lo, D):
    """int_{-inf}^{x} S((y - lo)/D) dy, S the cubic smoothstep (0 below lo)."""
    z = np.clip((x - lo) / D, 0.0, 1.0)
    return D * (z ** 3 - z ** 4 / 2) + np.maximum(x - (lo + D), 0.0)


def design_deflated(asset, jn, Lb, Lk, sigma_b, sigma_n, sigma_neck):
    """Decision-5 deflated map of design section 3.3 with the second-round neck frame, applied to the normal boundary,
    re-derived in closed form (not the generator's NeckFrameMap code). Frame: O lip midpoint, a nozzle axis, p the
    lateral axis, u_J / a1 / h_k / u_r from junction(). With S_band(u) = S((u - u_J + L_b)/L_b) (= t(u)) and
    S_ramp(u) = S((u - u_r + L_k)/L_k), and the ramp above u_J (the flank rule refuses generation otherwise, so t = 1 on it):
        h'(u) = sigma_b + (sigma_neck - sigma_b) S_band(u) + (sigma_n - sigma_neck) S_ramp(u),  h(0) = 0;
        sigma_z(u) = sigma_neck + (sigma_n - sigma_neck) S_ramp(u);
        g_u(r) = sigma_z r + (sigma_b - sigma_z) J(r),  J(r) = int_0^r S((q - a1)/(a2 - a1)) dq,  a2 = 2 a1;
        G(u, w) = sgn(w) [(1 - t) sigma_b |w| + t g_u(|w|)];   F = O + h(u) a + G(u, w) p.
    Returns the mapped boundary (nb, 2), or None when the ramp is not above u_J."""
    lo_r = jn['u_r'] - Lk
    if not jn['uJ'] < lo_r:
        return None
    P = asset.N[:asset.nb]
    R = P - jn['O']
    u = R @ asset.ax
    w = R @ asset.pp
    lo_b = jn['uJ'] - Lb
    h = (sigma_b * u + (sigma_neck - sigma_b) * (_int_smooth(u, lo_b, Lb) - _int_smooth(0.0, lo_b, Lb))
         + (sigma_n - sigma_neck) * (_int_smooth(u, lo_r, Lk) - _int_smooth(0.0, lo_r, Lk)))
    t = smooth((u - lo_b) / Lb)
    sz = sigma_neck + (sigma_n - sigma_neck) * smooth((u - lo_r) / Lk)
    a1 = jn['a1']
    r = np.abs(w)
    if jn.get('rule') == 'fullneck':
        # RN-2026-09-25 lateral law: weight tau = S((u - u_J + 2 L_b)/L_b) (1 on neck and band rows), multiplicative
        # scale s(r) = exp(ln sz + (ln sigma_b - ln sz) S(ln(max(r, a1)/a1) / ln beta_B))
        tau = smooth((u - (jn['uJ'] - 2 * Lb)) / Lb)
        zz = np.log(np.maximum(r, a1) / a1) / math.log(jn['beta_B'])
        g = r * np.exp(np.log(sz) + (math.log(sigma_b) - np.log(sz)) * smooth(zz))
        G = np.sign(w) * ((1 - tau) * sigma_b * r + tau * g)
    else:
        g = sz * r + (sigma_b - sz) * _int_smooth(r, a1, a1)
        G = np.sign(w) * ((1 - t) * sigma_b * r + t * g)
    return jn['O'] + h[:, None] * asset.ax + G[:, None] * asset.pp


def area_moment_std(Q):
    """sqrt of the eigenvalues (ascending) of the area second-moment tensor of polygon Q about its centroid
    (a shape quantity, independent of how the vertices are distributed along the edges)."""
    x, y = Q[:, 0], Q[:, 1]
    xn, yn = np.roll(x, -1), np.roll(y, -1)
    cr = x * yn - xn * y
    A2 = cr.sum()
    cx = ((x + xn) * cr).sum() / (3 * A2)
    cy = ((y + yn) * cr).sum() / (3 * A2)
    Ixx = ((x * x + x * xn + xn * xn) * cr).sum() / 12.0
    Iyy = ((y * y + y * yn + yn * yn) * cr).sum() / 12.0
    Ixy = ((x * yn + 2 * x * y + 2 * xn * yn + xn * y) * cr).sum() / 24.0
    a = A2 / 2
    C = np.array([[Ixx / a - cx * cx, Ixy / a - cx * cy], [Ixy / a - cx * cy, Iyy / a - cy * cy]])
    return np.sqrt(np.clip(np.linalg.eigvalsh(C), 0, None))


def umeyama(P, Q):
    """similarity (s, R, t) minimising |s R P + t - Q|."""
    cp, cq = P.mean(0), Q.mean(0)
    a, b = P - cp, Q - cq
    U, S, Vt = np.linalg.svd(a.T @ b)
    D = np.diag([1, np.sign(np.linalg.det(Vt.T @ U.T))])
    R = Vt.T @ D @ U.T
    s = np.trace(np.diag(S) @ D) / np.sum(a * a)
    return s, R, cq - s * (R @ cp)


def shape_residual(H0, H1, iters=30):
    """Hole shape of H1 against a similar copy of H0, relative to sqrt(area(H1)): vertex-to-vertex Umeyama residual
    (includes tangential slip of the vertices) and vertex-to-curve residual after ICP against the polygon H0."""
    def closest(X, Q):
        A_, B_ = Q, np.roll(Q, -1, 0)
        AB = B_ - A_
        t = np.einsum('nek,ek->ne', X[:, None, :] - A_[None], AB) / np.maximum(np.einsum('ek,ek->e', AB, AB), 1e-300)
        C = A_[None] + np.clip(t, 0, 1)[..., None] * AB[None]
        d = np.linalg.norm(X[:, None, :] - C, axis=2)
        i = np.argmin(d, axis=1)
        return C[np.arange(len(X)), i], d[np.arange(len(X)), i]
    size = math.sqrt(abs(shoelace(H1)))
    s_, R_, t_ = umeyama(H0, H1)
    vr = np.linalg.norm((s_ * (R_ @ H0.T)).T + t_ - H1, axis=1)
    for _ in range(iters):
        Cq, _ = closest(H1, (s_ * (R_ @ H0.T)).T + t_)
        s_, R_, t_ = umeyama((R_.T @ (Cq - t_).T).T / s_, H1)
    _, d = closest(H1, (s_ * (R_ @ H0.T)).T + t_)
    return dict(vertexRms=float(np.sqrt(np.mean(vr ** 2)) / size), curveRms=float(np.sqrt(np.mean(d ** 2)) / size),
                curveMax=float(d.max() / size), curveMax_mm=float(d.max() * 1e3), scale=float(s_))


def pair_ratio_dev(B0, B1, ids, target):
    """max |d1/d0 / target - 1| over all pairs of ids (distances in B0 and B1)."""
    ids = list(ids)
    I, J = np.triu_indices(len(ids), 1)
    a = np.asarray(ids)
    d0 = np.linalg.norm(B0[a[I]] - B0[a[J]], axis=1)
    d1 = np.linalg.norm(B1[a[I]] - B1[a[J]], axis=1)
    keep = d0 > 1e-9
    if not keep.any():
        return None
    return float(np.max(np.abs(d1[keep] / d0[keep] / target - 1)))


def cross2(u, v):
    return u[..., 0] * v[..., 1] - u[..., 1] * v[..., 0]


def shoelace(Q):
    x, y = Q[:, 0], Q[:, 1]
    return 0.5 * np.sum(x * np.roll(y, -1) - np.roll(x, -1) * y)


def smooth(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


class Asset:
    def __init__(self, source):
        if isinstance(source, str):
            with open(source) as f:
                d = json.load(f)
        else:
            d = source
        self.d = d
        self.nb = d['vertexCount']
        kf = d['keyframes']
        self.D = np.array([[p['x'], p['y']] for p in kf['deflated']], float)
        self.N = np.array([[p['x'], p['y']] for p in kf['standard']], float)
        self.M = np.array([[p['x'], p['y']] for p in kf['max']], float)
        # SSF-Q67: the Q67 neck term and the source-flow max without it (M_SSF)
        self.hasNeckField = 'maxNeckDisplacement' in d
        self.Dx = (np.array([[p['x'], p['y']] for p in d['maxNeckDisplacement']], float) if self.hasNeckField
                   else np.zeros_like(self.M))
        self.MS = self.M - self.Dx
        self.loops = d['loops']
        W = d['interior']['meanValueWeights']
        self.Wm = np.zeros((len(W), self.nb))
        for i, m in enumerate(W):
            self.Wm[i, m['indices']] = m['weights']
        self.T = np.array(d['interior']['triangles'], int)
        self.noz = d['nozzle']
        nzt = [t for t in d['throats'] if t['isNozzle']]
        self.root = (nzt[0]['vertexIDs'][0], nzt[0]['vertexIDs'][-1]) if nzt else None
        ax = np.array([self.noz['axis']['x'], self.noz['axis']['y']], float)
        self.ax = ax / np.linalg.norm(ax)
        self.pp = np.array([-self.ax[1], self.ax[0]])
        E = []
        ring = []
        for li, L in enumerate(self.loops):
            s, c = L['start'], L['count']
            for i in range(c):
                E.append((s + i, s + (i + 1) % c))
                ring.append((li, i, c))
        self.E = np.array(E, int)
        self.ring = np.array(ring, int)

    def mat(self, B):
        return np.vstack([B, self.Wm @ B])

    def loop_ids(self, L):
        return np.arange(L['start'], L['start'] + L['count'])

    def net(self, B):
        v = 0.0
        for L in self.loops:
            a = abs(shoelace(B[self.loop_ids(L)]))
            v += a if L['kind'] == 'outer' else -a
        return v


# ------------------------------------------------------------------ C1 / C2
def chord_triangle_min(X0, X1, T, sign):
    """Kernel.swift:2811-2830 referenceSegmentStaysPositive, vectorised. Returns (min value of 2*oriented area on
    t in [0,1], argmin t) per triangle."""
    e1 = X0[T[:, 1]] - X0[T[:, 0]]
    e2 = X0[T[:, 2]] - X0[T[:, 0]]
    d0 = X1[T[:, 0]] - X0[T[:, 0]]
    de1 = X1[T[:, 1]] - X0[T[:, 1]] - d0
    de2 = X1[T[:, 2]] - X0[T[:, 2]] - d0
    a = sign * cross2(e1, e2)
    b = sign * (cross2(de1, e2) + cross2(e1, de2))
    c = sign * cross2(de1, de2)
    m = np.minimum(a, a + b + c)
    tm = np.where(a <= a + b + c, 0.0, 1.0)
    with np.errstate(divide='ignore', invalid='ignore'):
        v = np.where(c > 0, -b / (2 * np.where(c > 0, c, 1)), -1.0)
    inside = (v > 0) & (v < 1)
    mv = a + b * v + c * v * v
    better = inside & (mv < m)
    m = np.where(better, mv, m)
    tm = np.where(better, v, tm)
    return m, tm


def affine(X0, X1, T):
    a, b, c = X0[T[:, 0]], X0[T[:, 1]], X0[T[:, 2]]
    E0 = np.stack([b - a, c - a], -1)
    a1, b1, c1 = X1[T[:, 0]], X1[T[:, 1]], X1[T[:, 2]]
    E1 = np.stack([b1 - a1, c1 - a1], -1)
    return E1 @ np.linalg.inv(E0)


def tri_area(X, T):
    return 0.5 * cross2(X[T[:, 1]] - X[T[:, 0]], X[T[:, 2]] - X[T[:, 0]])


# ------------------------------------------------------------------ C3
def ccd_contacts(P0, P1, E, nb):
    """Exact vertex-edge contact times on the linear chord P(t) = P0 + t (P1 - P0), t in [0,1].
    For every boundary edge (a,b) and every boundary vertex p not in {a,b}: cross(e(t), w(t)) = 0 is quadratic in t;
    each real root in [0,1] whose projection parameter lies in [0,1] is a contact."""
    d = P1 - P0
    hits = []
    V = np.arange(nb)
    for (a, b) in E:
        m = (V != a) & (V != b)
        idx = V[m]
        q0, qd = P0[a], d[a]
        e0 = P0[b] - q0
        ed = d[b] - qd
        w0 = P0[idx] - q0
        wd = d[idx] - qd
        c0 = e0[0] * w0[:, 1] - e0[1] * w0[:, 0]
        c1 = e0[0] * wd[:, 1] - e0[1] * wd[:, 0] + ed[0] * w0[:, 1] - ed[1] * w0[:, 0]
        c2 = ed[0] * wd[:, 1] - ed[1] * wd[:, 0]
        scale = np.abs(c0) + np.abs(c1) + np.abs(c2) + 1e-300
        quad = np.abs(c2) > 1e-13 * scale
        disc = c1 * c1 - 4 * c2 * c0
        ok = quad & (disc >= 0)
        sq = np.sqrt(np.where(ok, disc, 0.0))
        qq = -0.5 * (c1 + np.where(c1 >= 0, 1.0, -1.0) * sq)
        with np.errstate(divide='ignore', invalid='ignore'):
            r1 = np.where(ok, qq / np.where(quad, c2, 1.0), np.nan)
            r2 = np.where(ok & (np.abs(qq) > 0), c0 / np.where(np.abs(qq) > 0, qq, 1.0), np.nan)
            lin = (~quad) & (np.abs(c1) > 1e-13 * scale)
            r3 = np.where(lin, -c0 / np.where(lin, c1, 1.0), np.nan)
            r4 = np.where((~quad) & (~lin) & (np.abs(c0) <= 1e-13 * scale), 0.0, np.nan)  # identically collinear
        for r in (r1, r2, r3, r4):
            sel = np.isfinite(r) & (r >= 0) & (r <= 1)
            for k in np.nonzero(sel)[0]:
                t = r[k]
                e = e0 + t * ed
                w = w0[k] + t * wd[k]
                ee = e @ e
                u = (e @ w) / ee if ee > 0 else 0.0   # zero-length edge: the vertex touches the edge point itself
                if 0 <= u <= 1:
                    hits.append(dict(t=float(t), vertex=int(idx[k]), edge=[int(a), int(b)], u=float(u)))
    # de-duplicate roots found by two formulas
    seen = set()
    out = []
    for h in hits:
        key = (h['vertex'], h['edge'][0], round(h['t'], 12))
        if key not in seen:
            seen.add(key)
            out.append(h)
    return out


def seg_seg_dist(A, B, C, D):
    def ps(p, a, b):
        ab = b - a
        t = np.clip(np.einsum('ij,ij->i', p - a, ab) / np.maximum(np.einsum('ij,ij->i', ab, ab), 1e-300), 0, 1)
        return np.linalg.norm(p - (a + t[:, None] * ab), axis=1)
    d1 = cross2(D - C, A - C)
    d2 = cross2(D - C, B - C)
    d3 = cross2(B - A, C - A)
    d4 = cross2(B - A, D - A)
    crossing = (d1 * d2 < 0) & (d3 * d4 < 0)
    g = np.minimum.reduce([ps(A, C, D), ps(B, C, D), ps(C, A, B), ps(D, A, B)])
    return np.where(crossing, 0.0, g)


class GapPairs:
    def __init__(self, asset):
        E = asset.E
        R = asset.ring
        n = len(E)
        I, J = np.triu_indices(n, 1)
        share = (E[I, 0] == E[J, 0]) | (E[I, 0] == E[J, 1]) | (E[I, 1] == E[J, 0]) | (E[I, 1] == E[J, 1])
        same = R[I, 0] == R[J, 0]
        sep = np.minimum((R[I, 1] - R[J, 1]) % R[I, 2], (R[J, 1] - R[I, 1]) % R[I, 2])
        self.nonadj = (I[~share], J[~share])
        far = ~share & (~same | (sep >= 5))
        self.far = (I[far], J[far])
        self.E = E

    def gaps(self, B, which):
        I, J = which
        E = self.E
        return seg_seg_dist(B[E[I, 0]], B[E[I, 1]], B[E[J, 0]], B[E[J, 1]])


def replay(D, N, M, f):
    if f <= 0.5:
        t = f / 0.5
        return D + (N - D) * t
    t = (f - 0.5) / 0.5
    return N + (M - N) * t


def poly_area_quadratic(P0, P1):
    """signed shoelace area of P0 + t (P1-P0) = A0 + A1 t + A2 t^2."""
    d = P1 - P0
    P0n, dn = np.roll(P0, -1, 0), np.roll(d, -1, 0)
    A0 = 0.5 * np.sum(cross2(P0, P0n))
    A1 = 0.5 * np.sum(cross2(P0, dn) + cross2(d, P0n))
    A2 = 0.5 * np.sum(cross2(d, dn))
    return A0, A1, A2


def quad_min(A0, A1, A2, end0=None, end1=None):
    """Minimum of A0 + A1 t + A2 t^2 on [0,1]; the endpoint values are taken exactly from end0/end1 when given
    (shoelace of the key frames), so that a hole collapsed to a point in a key frame gives exactly 0."""
    cands = [A0 if end0 is None else end0, A0 + A1 + A2 if end1 is None else end1]
    if A2 > 0:
        v = -A1 / (2 * A2)
        if 0 < v < 1:
            cands.append(A0 + A1 * v + A2 * v * v)
    return min(cands)


def pca_std(Q):
    C = Q - Q.mean(0)
    return np.sqrt(np.linalg.eigvalsh(np.cov(C.T)))


def ring_gap(B, ids, minsep=5):
    Q = B[ids]
    n = len(ids)
    A = Q
    Bn = np.roll(Q, -1, 0)
    I, J = np.triu_indices(n, 1)
    sep = np.minimum((I - J) % n, (J - I) % n)
    m = sep >= minsep
    I, J = I[m], J[m]
    return float(seg_seg_dist(A[I], Bn[I], A[J], Bn[J]).min())


# ------------------------------------------------------------------ neck frame (independent re-implementation for C7)
def junction(asset, beta_J, rule=FRAME_RULE, flank_rule=True, fd=None):
    """Neck junction on the normal key frame. rule='fullneck' (RN-2026-09-25, default; see the file header), rule='neck'
    (SSF-Q67 design): threshold beta_J x h_k, h_k the largest |w| of the knot and lip points, then the flank rule (u_J
    raised to the highest boundary vertex outside the neck set with |w| > a2 above it); rule='rootwidth' (round 1):
    threshold beta_J x root half-width, no flank rule. Returns the frame including L_b and L_k."""
    if rule == 'cylneck':
        return junction_cyl(asset, dict(CYL_DEFAULTS, **(fd or {})))
    fd = dict(FRAME_DEFAULTS, **(fd or {}))
    P = asset.N
    n = [L for L in asset.loops if L['kind'] == 'outer'][0]['count']
    lip = asset.noz['lips']
    O = (P[lip[0]] + P[lip[1]]) / 2
    u = (P[:n] - O) @ asset.ax
    w = (P[:n] - O) @ asset.pp
    r0, r1 = asset.root
    hwr = 0.5 * np.linalg.norm(P[r0] - P[r1])
    kl = list(asset.noz['knot']) + list(asset.noz['lips'])
    h_k = float(np.max(np.abs(w[kl])))
    u_r = float(max(u[r0], u[r1]))
    Lk = fd['Lk_factor'] * h_k
    ref = hwr if rule == 'rootwidth' else h_k
    uJ = []
    walked = []
    stopv = []
    for start, step in ((r0, -1), (r1, 1)):
        j = start
        ok = False
        for _ in range(n // 4):
            j = (j + step) % n
            if rule == 'fullneck':
                e = P[(j + step) % n] - P[j]
                ang = math.degrees(math.atan2(abs(float(e @ asset.pp)), abs(float(e @ asset.ax))))
                hit = u[j] < u_r - Lk and ang >= fd['theta_J']
            else:
                hit = abs(w[j]) >= beta_J * ref
            if hit:
                uJ.append(u[j])
                stopv.append((j, step))
                ok = True
                break
            walked.append(j)
        if not ok:
            return None
    neck = list(asset.noz['vertices']) + walked
    a1 = float(np.max(np.abs(w[neck])))
    uJw = float(max(uJ))
    uJf = uJw
    if rule in ('neck', 'fullneck') and flank_rule:
        Pa = P[:asset.nb]
        ua = (Pa - O) @ asset.ax
        wa = np.abs((Pa - O) @ asset.pp)
        ns = set(neck)
        fl = [float(ua[i]) for i in range(asset.nb) if i not in ns and wa[i] > 2 * a1 and ua[i] > uJw]
        if fl:
            uJf = max(fl)
    Lb_geom = None
    if rule == 'fullneck':
        target = fd['beta_B'] * a1
        levels = []
        for j, step in stopv:
            lev = None
            for _ in range(n // 4):
                k = (j + step) % n
                if abs(w[k]) >= target:
                    wa_, wb_ = abs(w[j]), abs(w[k])
                    f = (target - wa_) / (wb_ - wa_) if wa_ < target else 0.0
                    lev = float(u[j] + f * (u[k] - u[j]))
                    break
                j = k
            if lev is None:
                return None
            levels.append(lev)
        Lb_geom = uJw - min(levels)
        Lb = float(np.clip(Lb_geom, fd['Lb_min_factor'] * a1, fd['Lb_max_factor'] * a1))
    else:
        Lb = fd['Lb_factor'] * 2 * (hwr if rule == 'rootwidth' else a1)
    return dict(O=O, uJ=uJf, uJ_walk=uJw, a1=a1, a2=2 * a1, hwr=float(hwr), neck=neck, h_k=h_k,
                u_k=float(np.min(u[kl])), u_r=u_r, Lb=Lb, Lb_geom=Lb_geom, Lk=Lk, rule=rule, beta_B=fd['beta_B'])


# ------------------------------------------------------------------ SSF-Q67: C11 (Delta in closed form) and C12 (LF0b)
def point_in_polygon(pt, Q):
    """even-odd rule"""
    inside = False
    n = len(Q)
    for i in range(n):
        a, b = Q[i], Q[(i + 1) % n]
        if (a[1] > pt[1]) != (b[1] > pt[1]):
            x = a[0] + (pt[1] - a[1]) * (b[0] - a[0]) / (b[1] - a[1])
            if pt[0] < x:
                inside = not inside
    return inside


def upper_neck_domain(A):
    """269 upper neck root -> shoulder on the normal key frame (candidate-face-only-neck-2026-09-23 domain口径): inward
    axis -nozzle.axis, two arcs from the root pair away from the nozzle, shoulder = first axial level at which the width
    reaches twice the root width (1e-4 m scan, then 60 bisections), sections at 25 / 50 / 75 % as fixed material points
    (edge, weight) of the normal state."""
    n = [L for L in A.loops if L['kind'] == 'outer'][0]['count']
    P = A.N
    r0, r1 = A.root
    inward = -A.ax
    rm = (P[r0] + P[r1]) / 2
    wroot = float(np.linalg.norm(P[r0] - P[r1]))
    left = [r0] + [(r0 - k) % n for k in range(1, n // 4)]
    right = [r1] + [(r1 + k) % n for k in range(1, n // 4)]

    def point(arc, s):
        ss = [float((P[v] - rm) @ inward) for v in arc]
        for k in range(len(arc) - 1):
            a0, a1_ = ss[k], ss[k + 1]
            if (a0 - s) * (a1_ - s) <= 0 and a1_ != a0:
                return (arc[k], arc[k + 1], (a1_ - s) / (a1_ - a0))
        return None

    def width_at(s):
        pl, pr = point(left, s), point(right, s)
        if pl is None or pr is None:
            return None
        ql = pl[2] * P[pl[0]] + (1 - pl[2]) * P[pl[1]]
        qr = pr[2] * P[pr[0]] + (1 - pr[2]) * P[pr[1]]
        return float(np.linalg.norm(ql - qr))

    lo, hi = 1e-6, None
    s = 1e-4
    while s < 0.2:
        w = width_at(s)
        if w is not None and w >= 2 * wroot:
            hi = s
            break
        lo = s
        s += 1e-4
    if hi is None:
        return None
    for _ in range(60):
        mid = 0.5 * (lo + hi)
        w = width_at(mid)
        if w is not None and w >= 2 * wroot:
            hi = mid
        else:
            lo = mid
    secs = [('root', ((r0, r0, 1.0), (r1, r1, 1.0)))]
    for q, name in ((0.25, 'q25'), (0.5, 'q50'), (0.75, 'q75'), (1.0, 'shoulder')):
        secs.append((name, (point(left, q * hi), point(right, q * hi))))
    if any(a is None or b is None for _, (a, b) in secs):
        return None
    return dict(shoulder=hi, rootWidth=wroot, sections=secs)


def upper_neck(X, dom):
    mids, widths = [], {}
    for name, (l, r) in dom['sections']:
        ql = l[2] * X[l[0]] + (1 - l[2]) * X[l[1]]
        qr = r[2] * X[r[0]] + (1 - r[2]) * X[r[1]]
        mids.append((ql + qr) / 2)
        widths[name] = float(np.linalg.norm(ql - qr))
    return float(sum(np.linalg.norm(mids[k + 1] - mids[k]) for k in range(len(mids) - 1))), widths


def neck_main(A, X):
    """1.x scripts/dev/neck_main.swift: stations j = (lipA - j, lipB + j), midline polyline from the lip midpoint"""
    n = [L for L in A.loops if L['kind'] == 'outer'][0]['count']
    la, lb = A.noz['lips']
    prev = (X[la] + X[lb]) / 2
    run = 0.0
    C, W = {}, {}
    for j in range(1, 9):
        a, b = (la - j) % n, (lb + j) % n
        m = (X[a] + X[b]) / 2
        run += float(np.linalg.norm(m - prev))
        prev = m
        C[j] = run
        W[j] = float(np.linalg.norm(X[a] - X[b]))
    return C, W


def turning(A, X):
    """exterior turning angle (rad) at every outer-loop vertex"""
    L = [L for L in A.loops if L['kind'] == 'outer'][0]
    B = X[L['start']:L['start'] + L['count']]
    a = B - np.roll(B, 1, axis=0)
    b = np.roll(B, -1, axis=0) - B
    return np.arctan2(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0], (a * b).sum(1))


def chain_jump(A, X):
    """largest ratio of the deflated-relative stretch of consecutive outer edges on the 12 edges from each knot vertex
    away from the nozzle (collar, tie ramp, neck body, band)"""
    n = [L for L in A.loops if L['kind'] == 'outer'][0]['count']
    worst = 1.0
    for start, step in ((A.noz['knot'][0], -1), (A.noz['knot'][1], 1)):
        prev = None
        v = start
        for _ in range(12):
            w = (v + step) % n
            lam = float(np.linalg.norm(X[w] - X[v]) / np.linalg.norm(A.D[w] - A.D[v]))
            if prev is not None:
                worst = max(worst, lam / prev if lam > prev else prev / lam)
            prev = lam
            v = w
    return worst


def region_sections(A, jn):
    """material sections of the normal state (RN-2026-09-25): name -> ((i, j, t) left, (i, j, t) right) on the two side
    arcs from the root pair; levels ramp top u_r - L_k, 25 / 50 / 75 % of [u_J, u_r - L_k], u_J, u_J - L_b"""
    n = [L for L in A.loops if L['kind'] == 'outer'][0]['count']
    P = A.N
    u = (P[:n] - jn['O']) @ A.ax
    r0, r1 = A.root
    arcs = ([r0] + [(r0 - k) % n for k in range(1, n // 2 - 3)], [r1] + [(r1 + k) % n for k in range(1, n // 2 - 3)])
    top, ramp = jn['uJ'], jn.get('ramp_top', jn['u_r'] - jn['Lk'])
    if jn.get('cd', {}).get('ramp_law') in ('shoulder', 'angle'):
        # RN3: the shoulder law's row stretch rises steeply to LREF sigma_ax at the ramp top, so a section interpolated on the
        # edge that straddles the ramp top misreads the max length; the neck region starts at the first outline vertex level
        # above the ramp top (mean of the two sides)
        lv = []
        for arc in arcs:
            lv.append(float(max(u[v] for v in arc if u[v] < ramp)))
        ramp = float(np.mean(lv))
    levels = [('root', None), ('ramp', ramp), ('q25', ramp + 0.25 * (top - ramp)), ('q50', ramp + 0.5 * (top - ramp)),
              ('q75', ramp + 0.75 * (top - ramp)), ('top', top), ('shoulder', top - jn['Lb'])]
    out = []
    for name, lev in levels:
        if lev is None:
            out.append((name, ((r0, r0, 0.0), (r1, r1, 0.0))))
            continue
        sec = []
        for arc in arcs:
            c = None
            for k in range(len(arc) - 1):
                i, j = arc[k], arc[k + 1]
                if (u[i] - lev) * (u[j] - lev) <= 0 and u[i] != u[j]:
                    c = (i, j, (lev - u[i]) / (u[j] - u[i]))
                    break
            sec.append(c)
        if None in sec:
            return None
        out.append((name, tuple(sec)))
    return out


def region_read(A, X, secs):
    """centreline from the knot pair midpoint through the section midpoints; widths"""
    k0, k1 = A.noz['knot']
    prev = (X[k0] + X[k1]) / 2
    run, L, W = 0.0, {}, {}
    for name, (l, r) in secs:
        ql = (1 - l[2]) * X[l[0]] + l[2] * X[l[1]]
        qr = (1 - r[2]) * X[r[0]] + r[2] * X[r[1]]
        m = (ql + qr) / 2
        run += float(np.linalg.norm(m - prev))
        prev = m
        L[name] = run
        W[name] = float(np.linalg.norm(ql - qr))
    return L, W


def render_flips(A, level=2):
    """replica of Sources/BalloonCore/BalloonRenderMesh.build (level 2, reference = normal key frame and the stored
    interior points): each triangle with boundary edges gets the Catmull-Rom points of those edges, the fan start with
    the fewest sub-triangles whose cross product is <= RENDER_EPS_REL x bbox area, the linear fallback of those points,
    and the residual count. Returns (residual count, list of (triangle, vertex ids, residual))."""
    d = A.d
    n = d['vertexCount']
    S_ = np.array([[p['x'], p['y']] for p in d['keyframes']['standard']])
    Ip = np.array([[p['x'], p['y']] for p in d['interior']['interiorPoints']]) if d['interior']['interiorPoints'] else np.zeros((0, 2))
    ni = len(Ip)
    ref = np.vstack([S_, Ip])
    eps = max(np.ptp(S_[:, 0]), 1e-6) * max(np.ptp(S_[:, 1]), 1e-6) * RENDER_EPS_REL
    T_ = [list(map(int, t)) for t in d['interior']['triangles']]
    tri_of = {}
    for k, t in enumerate(T_):
        for e in range(3):
            tri_of[(t[e], t[(e + 1) % 3])] = k
    per = 1 if level == 1 else 3
    ins, pts, pos = [], {}, {}

    def cr(p0, p1, p2, p3, t):
        return 0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3)
    for L in (d['loops'] or [dict(kind='outer', start=0, count=n)]):
        st, c = L['start'], L['count']
        for k in range(c):
            i, j = st + k, st + (k + 1) % c
            if (i, j) not in tri_of:
                continue
            p0, p3 = st + (k - 1) % c, st + (k + 2) % c
            ids = []
            for q in range(1, per + 1):
                t = q / (per + 1)
                idx = n + ni + len(ins)
                ids.append(idx)
                ins.append([p0, i, j, p3, t, False])
                pos[idx] = cr(ref[p0], ref[i], ref[j], ref[p3], t)
            pts[(i, j)] = ids

    def P_(idx):
        return ref[idx] if idx < n + ni else pos[idx]

    def poly(tri, s0):
        out = []
        for o in range(3):
            e = (s0 + o) % 3
            out.append(tri[e])
            out += pts.get((tri[e], tri[(e + 1) % 3]), [])
        return out

    def bad_list(pl):
        b = []
        for q in range(1, len(pl) - 1):
            a, bb, cc = P_(pl[0]), P_(pl[q]), P_(pl[q + 1])
            if (bb - a)[0] * (cc - a)[1] - (bb - a)[1] * (cc - a)[0] <= eps:
                b.append(q)
        return b
    resid, where = 0, []
    for k, tri in enumerate(T_):
        sub = [e for e in range(3) if (tri[e], tri[(e + 1) % 3]) in pts]
        if not sub:
            continue
        pref = (sub[-1] + 2) % 3 if len(sub) == 1 else 0
        best, nb_ = pref, len(bad_list(poly(tri, pref)))
        if nb_ > 0:
            for cand in (0, 1, 2):
                if cand != pref:
                    v = len(bad_list(poly(tri, cand)))
                    if v < nb_:
                        best, nb_ = cand, v
                    if nb_ == 0:
                        break
        pl = poly(tri, best)
        if nb_ > 0:
            for q in bad_list(pl):
                for idx in (pl[q], pl[q + 1]):
                    if idx >= n + ni and not ins[idx - n - ni][5]:
                        ip = ins[idx - n - ni]
                        ip[5] = True
                        pos[idx] = ref[ip[1]] + (ref[ip[2]] - ref[ip[1]]) * ip[4]
            nb_ = len(bad_list(pl))
        if nb_ > 0:
            where.append((k, tri, nb_))
            resid += nb_
    return resid, where


def stretch_checks(A, jn, XD, XN, XM, T, cls):
    """RN2 fix round gates: lambdaMaxOK (normal and max against deflated, edges and triangles, strict) and onlyStretchOK
    (deflated -> normal -> max, edges and the smaller principal stretch of every triangle >= STRETCH_MIN; neck-tube
    triangles, centroid u >= u_J, >= NECK_TUBE_STRETCH_MIN). Triangle stretch = sqrt of the area ratio for lambda_max (as
    the previous rounds), principal stretches reported."""
    lmax = A.d['lambdaMax']
    er = dict(ND=[], MD=[], MN=[])
    for L in A.loops:
        ids = A.loop_ids(L)
        nx = np.roll(ids, -1)
        lD = np.linalg.norm(A.D[nx] - A.D[ids], axis=1)
        lN = np.linalg.norm(A.N[nx] - A.N[ids], axis=1)
        lM = np.linalg.norm(A.M[nx] - A.M[ids], axis=1)
        er['ND'] += (lN / lD).tolist()
        er['MD'] += (lM / lD).tolist()
        er['MN'] += (lM / lN).tolist()
    er = {k: np.array(v) for k, v in er.items()}
    aD, aN, aM = tri_area(XD, T), tri_area(XN, T), tri_area(XM, T)
    tN, tM = np.sqrt(np.abs(aN / aD)), np.sqrt(np.abs(aM / aD))
    sv = {}
    for lab, X0, X1 in (('DN', XD, XN), ('NM', XN, XM), ('DM', XD, XM)):
        sv[lab] = np.linalg.svd(affine(X0, X1, T), compute_uv=False)
    cen = (XN[T[:, 0]] + XN[T[:, 1]] + XN[T[:, 2]]) / 3
    tube = ((cen - jn['O']) @ A.ax) >= jn['uJ']
    thr = np.where(tube, NECK_TUBE_STRETCH_MIN, STRETCH_MIN)
    lam = dict(edgeND_max=float(er['ND'].max()), edgeMD_max=float(er['MD'].max()), triN_max=float(tN.max()), triM_max=float(tM.max()),
               edgesOverN=int((er['ND'] > lmax * (1 + 1e-12)).sum()), edgesOverM=int((er['MD'] > lmax * (1 + 1e-12)).sum()),
               trianglesOverN=int((tN > lmax * (1 + TRI_LAMBDA_TOL)).sum()), trianglesOverM=int((tM > lmax * (1 + TRI_LAMBDA_TOL)).sum()),
               principalMaxDN=float(sv['DN'][:, 0].max()), principalMaxDM=float(sv['DM'][:, 0].max()),
               principalOverLambdaMaxDM=int((sv['DM'][:, 0] > lmax).sum()), lambdaMax=lmax, triangleTol=TRI_LAMBDA_TOL)
    lam['passed'] = bool(lam['edgesOverN'] == 0 and lam['edgesOverM'] == 0 and lam['trianglesOverN'] == 0 and lam['trianglesOverM'] == 0)
    byc = {}
    for c in sorted(set(cls.tolist())):
        mk = cls == c
        byc[c] = dict(DN=float(sv['DN'][mk, 1].min()), NM=float(sv['NM'][mk, 1].min()), DM=float(sv['DM'][mk, 1].min()))
    st = dict(edgeND_min=float(er['ND'].min()), edgeMN_min=float(er['MN'].min()),
              edgesBelowND=int((er['ND'] < STRETCH_MIN - 1e-12).sum()), edgesBelowMN=int((er['MN'] < STRETCH_MIN - 1e-12).sum()),
              triDN_min=float(sv['DN'][:, 1].min()), triNM_min=float(sv['NM'][:, 1].min()), triDM_min=float(sv['DM'][:, 1].min()),
              triDN_minOutsideTube=float(sv['DN'][~tube, 1].min()), triNM_minOutsideTube=float(sv['NM'][~tube, 1].min()),
              trianglesBelowDN=int((sv['DN'][:, 1] < thr - 1e-12).sum()), trianglesBelowNM=int((sv['NM'][:, 1] < thr - 1e-12).sum()),
              trianglesBelowOneDN=int((sv['DN'][:, 1] < 1.0).sum()), trianglesBelowOneNM=int((sv['NM'][:, 1] < 1.0).sum()),
              tubeTriangles=int(tube.sum()), minByClass=byc, stretchMin=STRETCH_MIN, neckTubeStretchMin=NECK_TUBE_STRETCH_MIN)
    st['passed'] = bool(st['edgesBelowND'] == 0 and st['edgesBelowMN'] == 0 and st['trianglesBelowDN'] == 0 and st['trianglesBelowNM'] == 0)
    resid, where = render_flips(A)
    noz = set(A.noz['vertices'])
    other = [(k, t, r) for k, t, r in where if not set(t) <= noz]
    rf = dict(residualFlips=resid, flippedTriangles=len(where), nonKnotFlippedTriangles=len(other),
              flipped=[dict(triangle=k, vertices=t, residual=r) for k, t, r in where],
              rule='replica of BalloonRenderMesh.build level 2; triangles of the six nozzle vertices (knot ears, present in the product assets) allowed')
    rf['passed'] = bool(len(other) == 0)
    return lam, st, rf


def neck_checks(A, jn, ck, frac, An, XN, T):
    """C11 and C12 of the SSF-Q67 design (see the file header). Returns (c11, c12)."""
    nb = A.nb
    lstd = sorted({c['lambdaStd'] for c in A.d['chambers']})[0]
    lref = frac * A.d['lambdaMax']
    SB = lref / lstd
    sig_neck = lstd ** -0.5
    c11 = dict(hasField=A.hasNeckField, lambdaRef=lref, S_B=SB, sigmaNeckMax=lref * sig_neck, tolA1=C11_TOL)
    c12 = dict(lambdaRef=lref, S_B=SB, classTol=LF0B_CLASS_TOL, limits=LF0B)
    if jn is None:
        c11['passed'] = False
        c12['passed'] = False
        return c11, c12
    Lb = jn['Lb']
    Lk = jn['Lk']
    O, ax, pp = jn['O'], A.ax, A.pp
    cyl = jn.get('rule') == 'cylneck'
    if cyl:
        FM = cyl_map(A, jn, 'M', frac)
        cd = jn['cd']
        c11.update(neckScalesMax=[lref * cd['sigma_ax'], lref * cd['sigma_lat']])
        ub = jn['uJ'] - Lb
        hb = float((cyl_map(A, jn, 'M', frac, X=(O + ub * ax)[None, :])[0] - O) @ ax)
        C = hb - SB * ub
    else:
        FM = design_deflated(A, jn, Lb, Lk, SB, SB, lref * sig_neck)
    if FM is None:
        c11['passed'] = False
        c12['passed'] = False
        return c11, c12
    lo_b, lo_r = jn['uJ'] - Lb, jn['u_r'] - Lk
    if not cyl:
        C = -(lref * sig_neck - SB) * _int_smooth(0.0, lo_b, Lb) - (SB - lref * sig_neck) * _int_smooth(0.0, lo_r, Lk)
    R = A.N[:nb] - O
    u, w = R @ ax, R @ pp
    body = O + (SB * u + C)[:, None] * ax + (SB * w)[:, None] * pp
    if cyl:
        body[u <= lo_b] = FM[u <= lo_b]   # Delta is 0 on the body rows by definition (FM - body is 0 there up to round-off)
    Dc = FM - body
    dev = np.linalg.norm(A.Dx[:nb] - Dc, axis=1)
    mag = np.linalg.norm(Dc, axis=1)
    c11.update(maxDevRelA1=float(dev.max() / jn['a1']), maxDevAt=int(np.argmax(dev)), maxDev_mm=float(dev.max() * 1e3),
               deltaMaxNorm_mm=float(mag.max() * 1e3), deltaNonzeroVertices=int(np.count_nonzero(mag > 1e-12)),
               bodyAffineC=float(C))
    c11['passed'] = bool(A.hasNeckField and dev.max() / jn['a1'] <= C11_TOL)

    # ---- C12 = LF0b
    XD, XM = A.mat(A.D), A.mat(A.M)
    aD, aM = tri_area(XD, T), tri_area(XM, T)
    cen = (XN[T[:, 0]] + XN[T[:, 1]] + XN[T[:, 2]]) / 3
    cu, cw = (cen - O) @ ax, np.abs((cen - O) @ pp)
    throats = [A.N[t['vertexIDs']] for t in A.d['throats'] if not t['isNozzle']]
    a2, uJ, u_r = jn['a2'], jn['uJ'], jn['u_r']
    cls = []
    ramp_top = jn.get('ramp_top', u_r - Lk)
    u_cl = jn.get('u_c', u_r)
    for k in range(len(T)):
        if cu[k] >= u_r:
            c = 'tie'
        elif cu[k] >= u_cl and cw[k] <= a2:
            c = 'closing'
        elif cu[k] > ramp_top and cw[k] <= a2:
            c = 'ramp'
        elif cu[k] >= uJ and cw[k] <= a2:
            c = 'neck'
        elif cu[k] > uJ - Lb and cw[k] <= a2:
            c = 'band'
        elif any(point_in_polygon(cen[k], Q) for Q in throats):
            c = 'earStem'
        else:
            c = 'body'
        cls.append(c)
    cls = np.array(cls)
    classes = {}
    for c in ('body', 'earStem', 'band', 'neck', 'ramp', 'closing', 'tie'):
        m = cls == c
        if not m.any():
            continue
        r = aM[m] / aD[m]
        per = np.sqrt(np.where(r > 0, r, np.nan))
        wgt = math.sqrt(aM[m].sum() / aD[m].sum())
        classes[c] = dict(n=int(m.sum()), weighted=wgt, min=float(np.nanmin(per)) if np.isfinite(per).any() else None,
                          max=float(np.nanmax(per)) if np.isfinite(per).any() else None, devFromLREF=wgt / lref - 1)
    class_ok = all(abs(classes[c]['devFromLREF']) <= tol for c, tol in LF0B_CLASS_TOL.items() if c in classes)
    c12['triangleClasses'] = classes
    c12['classOK'] = bool(class_ok)
    # knot block
    kl = list(A.noz['knot']) + list(A.noz['lips'])
    pairs = [(i, j) for a_, i in enumerate(kl) for j in kl[a_ + 1:]]
    ratios = np.array([np.linalg.norm(A.M[i] - A.M[j]) / np.linalg.norm(A.N[i] - A.N[j]) for i, j in pairs])
    g269 = math.sqrt(An / A.net(A.MS))
    knot_sim = float(np.max(np.abs(ratios / SB - 1)))
    knot269 = float(np.max(np.abs(ratios * g269 - 1)))
    tie_max = classes['tie']['max'] if 'tie' in classes else None
    ramp_ok = True
    if 'ramp' in classes and 'tie' in classes and 'neck' in classes:
        lo, hi = sorted((classes['tie']['weighted'], classes['neck']['weighted']))
        ramp_ok = lo <= classes['ramp']['weighted'] <= hi
    c12.update(knotPairRatios=ratios.tolist(), knotSimilarityDev=knot_sim, knot269BodyBasisDev=knot269,
               knotTriangleMaxStretch=tie_max, rampBetweenKnotAndNeck=bool(ramp_ok))
    tie_bound = LF0B['knotTriangleMax0985'] * frac / 0.985
    c12['knotTriangleMaxBound'] = tie_bound
    knot_ok = knot_sim <= LF0B['knotSimilarityTol'] and knot269 <= LF0B['knot269Tol'] and tie_max is not None \
        and tie_max <= tie_bound and ramp_ok
    # C1 chord ratio
    c1r = ck['C1']['NM']['minChordAreaRatio']
    c12['c1MinChordAreaRatioNM'] = c1r
    # body similarity scale (outer vertices of the body rows u < u_J - L_b, normal -> max)
    oL = [L for L in A.loops if L['kind'] == 'outer'][0]
    oids = A.loop_ids(oL)
    uo = (A.N[oids] - O) @ ax
    bodyv = oids[uo < uJ - Lb]
    sM, RM, tM = umeyama(A.N[bodyv], A.M[bodyv])
    sMS = umeyama(A.N[bodyv], A.MS[bodyv])[0]
    # review S4: M and M_SSF agree on the body rows whenever C11 holds, so |sM - sMS| g269 (body269DevFromSSF) is
    # reported only. The gate compares with a target the certifier derives itself: without holes the source flow is a
    # pure similarity on the body, so the body-basis 269 scale is 1 and the body rows are a similarity of normal; with
    # holes the source-flow body is not similar (treble 0.998, donut 0.981) and the certifier has no closed form, report only
    resM = np.linalg.norm((sM * (RM @ A.N[bodyv].T)).T + tM - A.M[bodyv], axis=1)
    has_holes = any(L['kind'] == 'hole' for L in A.loops)
    body_dev1 = abs(sM * g269 - 1)
    body_res = float(resM.max() / jn['a1'])
    c12.update(bodyScale=sM, bodyScaleSSF=sMS, bodyScale269=sM * g269, body269DevFromSSF=abs(sM * g269 - sMS * g269),
               body269DevFromOne=body_dev1, bodySimilarityResidualRelA1=body_res, body269Gated=not has_holes)
    body_ok = True if has_holes else (body_dev1 <= LF0B['body269Tol'] and body_res <= LF0B['bodyResidualTolA1'])
    # upper neck (269 domain): report only for the Q69 neck (its domain lies inside the closing ramp)
    dom = upper_neck_domain(A)
    if dom is not None:
        LN, WN = upper_neck(A.N, dom)
        LM, WM = upper_neck(A.M, dom)
        LS, WS = upper_neck(A.MS, dom)
        names = [nm for nm, _ in dom['sections']]
        eL = LM / LN / sM - 1
        eW = {nm: WM[nm] / WN[nm] / sM - 1 for nm in names}
        steps = [WM[names[k + 1]] / WM[names[k]] for k in range(len(names) - 1)]
        c12['upperNeck269'] = dict(shoulder_mm=dom['shoulder'] * 1e3, length_mm_N_M_MSSF=[LN * 1e3, LM * 1e3, LS * 1e3],
                                   widths_mm_N={k: v * 1e3 for k, v in WN.items()}, widths_mm_M={k: v * 1e3 for k, v in WM.items()},
                                   eL=eL, eW=eW, widthStepRatios=steps)
    else:
        c12['upperNeck269'] = None
    # RN-2026-09-25 neck region (gates): uniform bulge, widths non-decreasing, no convex bump, no thin cone, flare
    secs = region_sections(A, jn)
    vis_ok = waist_ok = flare_ok = uni_ok = bump_ok = taper_ok = False
    e_star = lstd * sig_neck - 1
    uni_rel = None
    if secs is not None:
        LNr, WNr = region_read(A, A.N, secs)
        LMr, WMr = region_read(A, A.M, secs)
        LDr, WDr = region_read(A, A.D, secs)
        names = [nm for nm, _ in secs]
        eWr = {nm: WMr[nm] / WNr[nm] / sM - 1 for nm in names}
        eLr = (LMr['top'] - LMr['ramp']) / (LNr['top'] - LNr['ramp']) / sM - 1
        uni = [eWr['q25'], eWr['q50'], eWr['q75'], eLr]
        if cyl:
            # Q72: neck rest = deflated key frame, anisotropic design bulge (widths LREF sigma_lat, length LREF sigma_ax)
            eW_star, eL_star = lref * jn['cd']['sigma_lat'] / sM - 1, lref * jn['cd']['sigma_ax'] / sM - 1
            uni_rel = [(1 + x) / (1 + eW_star) - 1 for x in uni[:3]] + [(1 + eLr) / (1 + eL_star) - 1]
            uni_ok = all(abs(x) <= NECK_UNIFORM_REL for x in uni_rel)
            e_star = dict(widths=eW_star, length=eL_star)
        else:
            uni_ok = all(abs(x - e_star) <= NECK_UNIFORM_TOL for x in uni)
        chain = ['ramp', 'q25', 'q50', 'q75', 'top', 'shoulder']
        steps = [WMr[chain[k + 1]] / WMr[chain[k]] for k in range(len(chain) - 1)]
        # cylneck: the cylinder widths are equal by design, so a step may be 1 - 1e-15 (round-off); tolerance 1e-6
        waist_ok = min(steps) >= (1.0 - 1e-6 if cyl else 1.0)
        taper = WMr['q25'] / WMr['top']
        taper_ok = taper >= NECK_TAPER_MIN
        g_root, g_q50 = WMr['root'] / WNr['root'] - 1, WMr['q50'] / WNr['q50'] - 1
        flare = g_root / g_q50 if g_q50 > 0 else float('inf')
        flare_ok = flare <= LF0B['flareMax']
        vis_ok = eLr >= LF0B['visibilityMin'] and eWr['q50'] >= LF0B['visibilityMin']
        c12['neckRegion'] = dict(designBulge=e_star, tol=(NECK_UNIFORM_REL if cyl else NECK_UNIFORM_TOL), relToDesign=uni_rel, eW=eWr, eL=eLr,
                                 length_mm=dict(D={k: v * 1e3 for k, v in LDr.items()}, N={k: v * 1e3 for k, v in LNr.items()},
                                                M={k: v * 1e3 for k, v in LMr.items()}),
                                 width_mm=dict(D={k: v * 1e3 for k, v in WDr.items()}, N={k: v * 1e3 for k, v in WNr.items()},
                                               M={k: v * 1e3 for k, v in WMr.items()}),
                                 widthStepRatiosM=steps, taperM=taper, taperMin=NECK_TAPER_MIN, rootGrowthOverQ50Growth=flare)
        # convex turning of the neck-region and band outer vertices at max (loop orientation from the normal area)
        oL_ = [L for L in A.loops if L['kind'] == 'outer'][0]
        Bn = A.N[oL_['start']:oL_['start'] + oL_['count']]
        orient = np.sign(0.5 * np.sum(Bn[:, 0] * np.roll(Bn[:, 1], -1) - np.roll(Bn[:, 0], -1) * Bn[:, 1]))
        uo_ = (Bn - jn['O']) @ A.ax
        # the closing corner of the knot (tube bottom, within BUMP_KNOT_ZONE h_k of the root pair) is convex by design
        bump_top = jn['ramp_top'] if cyl else jn['u_r'] - BUMP_KNOT_ZONE * jn['h_k']
        sel = np.nonzero((uo_ >= jn['uJ'] - jn['Lb']) & (uo_ < bump_top))[0]
        thM_ = turning(A, A.M)
        thN_ = turning(A, A.N)
        conv = np.degrees(thM_[sel] * orient)
        convN = np.degrees(thN_[sel] * orient)
        c12['neckRegion'].update(bumpVertices=[int(v) for v in sel], convexTurnMaxDegM=float(conv.max()) if len(sel) else 0.0,
                                 convexTurnMaxDegN=float(convN.max()) if len(sel) else 0.0,
                                 convexTurnMaxDegLimit=CONVEX_TURN_MAX_DEG)
        inc_conv = conv - np.maximum(convN, 0.0)
        c12['neckRegion']['convexTurnIncreaseMaxDeg'] = float(inc_conv.max()) if len(sel) else 0.0
        bump_ok = len(sel) > 0 and inc_conv.max() <= CONVEX_TURN_MAX_DEG
    else:
        c12['neckRegion'] = None
    kink_ok = True
    if cyl:
        oLk = [L for L in A.loops if L['kind'] == 'outer'][0]
        Bk = A.N[oLk['start']:oLk['start'] + oLk['count']]
        uk_ = (Bk - O) @ ax
        thMk, thNk = np.degrees(turning(A, A.M)), np.degrees(turning(A, A.N))
        zone = np.nonzero((uk_ >= jn['uJ'] - Lb) & (uk_ < jn['u_c']))[0]
        # knot-scale block vertices whose two neighbours are knot-scale too (the vertex next to the ramp shares an edge with it)
        nk_ = len(uk_)
        knotz = np.array([i for i in range(nk_) if uk_[i] >= jn['u_c'] and uk_[(i - 1) % nk_] >= jn['u_c'] and uk_[(i + 1) % nk_] >= jn['u_c']], int)
        kmax = float(np.max(np.abs(thMk[zone]))) if len(zone) else 0.0
        kat = int(zone[int(np.argmax(np.abs(thMk[zone])))]) if len(zone) else None
        kdev = float(np.max(np.abs(thMk[knotz] - thNk[knotz]))) if len(knotz) else 0.0
        kink_ok = bool(len(zone) > 0 and kmax <= KINK_MAX_DEG and kdev <= CLOSING_TURN_TOL_DEG)
        c12['kink'] = dict(zone='u_J - L_b <= u < u_c (band, neck, ramp)', vertices=int(len(zone)), maxTurnDegM=kmax, at=kat,
                           limitDeg=KINK_MAX_DEG, knotScaleBlockVertices=int(len(knotz)), knotScaleTurnChangeMaxDeg=kdev,
                           knotScaleTolDeg=CLOSING_TURN_TOL_DEG,
                           maxTurnDegN=float(np.max(np.abs(thNk[zone]))) if len(zone) else 0.0)
    v3_ok = True
    if cyl and jn['cd'].get('deflated_lateral') == 'closing_blend':
        c12['deflatedUniformNeck'], c12['closingShape'] = v3_checks(A, jn)
        v3_ok = c12['deflatedUniformNeck']['passed'] and c12['closingShape']['passed']
        c12['deflatedUniformNeckOK'] = bool(c12['deflatedUniformNeck']['passed'])
        c12['closingShapeOK'] = bool(c12['closingShape']['passed'])
    c12.update(waistOK=bool(waist_ok), flareOK=bool(flare_ok), visibilityOK=bool(vis_ok), neckUniformOK=bool(uni_ok),
               noBumpOK=bool(bump_ok), neckTaperOK=bool(taper_ok))
    # turning of the neck vertices (neck set and the band / ramp / neck rows, knot and lip points excluded)
    thN, thM = turning(A, A.N), turning(A, A.M)
    tie4 = set(kl)
    ow = np.abs((A.N[oids] - O) @ pp)
    nv = sorted((set(jn['neck']) | {int(v) for v, uu, ww in zip(oids, uo, ow) if uu > uJ - Lb and ww <= a2}) - tie4)
    nv = [v - oL['start'] for v in nv if oL['start'] <= v < oL['start'] + oL['count']]
    inc = float(np.degrees(np.max(np.abs(thM[nv]) - np.abs(thN[nv]))))
    absmax = float(np.degrees(np.max(np.abs(thM[nv]))))
    c12.update(neckTurningVertices=len(nv), turnIncreaseMaxDeg=inc, turnAbsMaxDeg=absmax,
               turnAbsMaxDegNormal=float(np.degrees(np.max(np.abs(thN[nv])))),
               turnChangeMaxDeg=float(np.degrees(np.max(np.abs(thM[nv] - thN[nv])))))
    turn_ok = inc <= LF0B['turnIncreaseMaxDeg'] and absmax <= LF0B['turnAbsMaxDeg']
    cjM, cjS = chain_jump(A, A.M), chain_jump(A, A.MS)
    c12.update(chainJump=cjM, chainJumpProportional=cjS, chainJumpRatio=cjM / cjS)
    cj_ok = cjM <= LF0B['chainJumpFactorMax'] * cjS
    # reports: neck_main, hole rings, area
    CN, WNm = neck_main(A, A.N)
    CM, WMm = neck_main(A, A.M)
    c12['neckMain'] = dict(eL=CM[8] / CN[8] / sM - 1, eW={j: WMm[j] / WNm[j] / sM - 1 for j in (2, 3, 4, 5, 6, 8)})
    holes = []
    for L in A.loops:
        if L['kind'] != 'hole':
            continue
        ids = A.loop_ids(L)
        nx = np.roll(ids, -1)
        lD = np.linalg.norm(A.D[nx] - A.D[ids], axis=1).sum()
        lS = np.linalg.norm(A.N[nx] - A.N[ids], axis=1).sum()
        lM = np.linalg.norm(A.M[nx] - A.M[ids], axis=1).sum()
        holes.append(dict(start=L['start'], edgeStretchStd=lS / lD, edgeStretchMax=lM / lD, overLREF=lM / lD / lref))
    c12['holeRings'] = holes
    # review S5 (report only): edge and triangle stretch relative to deflated against lambda_max
    lmax = A.d['lambdaMax']
    # (no argmax index: many edges sit at LREF to round-off, the index of the largest would be round-off noise)
    over_e, emax = [], 0.0
    for L in A.loops:
        ids = A.loop_ids(L)
        for k in range(len(ids)):
            i, j = int(ids[k]), int(ids[(k + 1) % len(ids)])
            lam = float(np.linalg.norm(A.M[j] - A.M[i]) / np.linalg.norm(A.D[j] - A.D[i]))
            emax = max(emax, lam)
            if lam > lmax:
                over_e.append(dict(edge=i, to=j, loop=L['kind'], stretch=lam, overLambdaMax=lam / lmax - 1,
                                   neckDeltaNonzero=bool(np.linalg.norm(A.Dx[i]) > 1e-12 or np.linalg.norm(A.Dx[j]) > 1e-12)))
    tri_l = np.sqrt(np.where(aM / aD > 0, aM / aD, 0.0))
    over_t = {c: int(np.sum((cls == c) & (tri_l > lmax))) for c in ('body', 'earStem', 'band', 'neck', 'ramp', 'closing', 'tie')
              if (cls == c).any()}
    c12['overLambdaMax'] = dict(lambdaMax=lmax, edgeStretchMax=emax,
                                edgeStretchMaxOverLambdaMax=emax / lmax, edgesOver=over_e,
                                triangleStretchMax=float(tri_l.max()), triangleStretchMaxOverLambdaMax=float(tri_l.max() / lmax),
                                trianglesOverByClass=over_t,
                                triangleStretchMaxByClass={c: float(tri_l[cls == c].max()) for c in over_t})
    c12['netAreaOverMSSF'] = A.net(A.M) / A.net(A.MS)
    # edges strictly (the rest lengths are the deflated edges; the SSF-Q67 / RN assets had edges up to +8.5 % over), triangles
    # within TRI_LAMBDA_TOL: the interior points are mean-value combinations of the whole boundary, so near the neck they
    # carry a little of the knot-scale closing and sit up to about 1 % off the lambda_ref similarity of the deflated frame
    c12['overLambdaMax']['triangleTol'] = TRI_LAMBDA_TOL
    c12['overLambdaMax']['gated'] = cyl
    # RN2 fix round: normal and max against deflated, strict (stretch_checks), plus onlyStretchOK and renderFlipOK
    lamx, stx, rfx = stretch_checks(A, jn, XD, XN, XM, T, cls)
    c12['lambdaMax'] = lamx
    c12['onlyStretch'] = stx
    c12['renderFlip'] = rfx
    lam_ok = lamx['passed']
    c12['lambdaMaxOK'] = bool(lam_ok)
    c12['onlyStretchOK'] = bool(stx['passed'])
    c12['renderFlipOK'] = bool(rfx['passed'])
    c12['kinkOK'] = bool(kink_ok)
    c12['c1OK'] = bool(c1r >= LF0B['c1MinChordRatio'])
    c12['knotOK'] = bool(knot_ok)
    c12['turnOK'] = bool(turn_ok)
    c12['chainJumpOK'] = bool(cj_ok)
    c12['body269OK'] = bool(body_ok)
    c12['passed'] = bool(class_ok and knot_ok and c12['c1OK'] and waist_ok and flare_ok and turn_ok and cj_ok
                         and c12['body269OK'] and vis_ok and uni_ok and bump_ok and taper_ok
                         and (not cyl or (kink_ok and lam_ok and stx['passed'] and rfx['passed'])) and v3_ok)
    return c11, c12


def v3_checks(A, jn):
    """RN3 gates (file header): deflatedUniformNeck and closingShape. Both read the side chains walked from the root
    pair away from the nozzle."""
    n = [L for L in A.loops if L['kind'] == 'outer'][0]['count']
    O, ax, pp = jn['O'], A.ax, A.pp
    uN = (A.N[:n] - O) @ ax
    r0, r1 = A.root
    chains = []
    for start, step in ((r0, -1), (r1, 1)):
        ch = [start]
        j = start
        for _ in range(n // 3):
            j = (j + step) % n
            if uN[j] < jn['uJ']:
                break
            ch.append(j)
        chains.append(ch)
    # deflated: the D frame keeps O and the axis (row map O + h a + s w p), so |w| is read about the same axis.
    # (1) no widening towards the knot: walking each side from u_J down to the waist (the narrowest point of the chain; below
    # it the lip flare of the knot block widens by design), the half-width never exceeds the smallest one met so far;
    # (2) the tube rows (normal |w| within 0.1 % of a_c) are uniform at W_D = sigma_lat a_c
    wN_ = np.abs((A.N[:n] - O) @ pp)
    widen, tube_dev, lower_upper = 0.0, 0.0, []
    for ch in chains:
        o = np.abs((A.D[ch] - O) @ pp)[::-1]          # from u_J towards the knot
        kw = int(np.argmin(o))
        o = o[:kw + 1]
        widen = max(widen, float(np.max(o / np.minimum.accumulate(o) - 1.0)))
        tube = [c for c in ch if abs(wN_[c] / jn['a_c'] - 1.0) <= 1e-3]
        if tube:
            tube_dev = max(tube_dev, float(np.max(np.abs(np.abs((A.D[tube] - O) @ pp) / jn['W_D'] - 1.0))))
        lower_upper.append(float(o[len(o) // 2:].max() / o[:len(o) // 2].max() - 1.0))
    du = dict(W_D_mm=jn['W_D'] * 1e3, widenTowardsKnotMax=widen, tubeRowsRelDevMax=tube_dev, lowerHalfOverUpperHalfMax=max(lower_upper),
              tol=DEFLATED_UNIFORM_TOL)
    du['passed'] = bool(widen <= DEFLATED_UNIFORM_TOL and tube_dev <= DEFLATED_UNIFORM_TOL)
    # max closing: from the root pair to the ramp top (and one vertex beyond), per side
    Xc = jn['cd']['sigma_lat'] * jn['a_c'] * A.d['lambdaMax'] * LAMBDA_FRACTION_DESIGN
    sides = []
    for ch in chains:
        ks = [k for k, c in enumerate(ch) if jn['ramp_top'] <= uN[c] <= jn['u_c']]
        seq = ch[max(ks[0] - 1, 0):ks[-1] + 2]
        Q = A.M[seq]
        OM = (A.M[A.noz['lips'][0]] + A.M[A.noz['lips'][1]]) / 2
        hq = -((Q - OM) @ ax)                    # height above the lips (away from the knot)
        wq = np.abs((Q - OM) @ pp)
        d = np.diff(np.stack([wq, hq], 1), axis=0)
        phi = np.degrees(np.arctan2(d[:, 0], d[:, 1]))   # slope angle to the axis, outward positive
        dphi = np.diff(phi)
        sg = np.sign(np.where(np.abs(dphi) < CLOSING_FLAT_DEG, 0.0, dphi))
        sg = sg[sg != 0]
        changes = int(np.sum(sg[1:] != sg[:-1]))
        full = CLOSING_FULL_FRAC * Xc
        k = int(np.argmax(wq >= full)) if np.any(wq >= full) else len(wq) - 1
        if k == 0 or wq[k] == wq[k - 1]:
            hfull = float(hq[k] - hq[0])
        else:
            hfull = float(hq[k - 1] + (full - wq[k - 1]) / (wq[k] - wq[k - 1]) * (hq[k] - hq[k - 1]) - hq[0])
        sides.append(dict(vertices=len(seq), peakSlopeDeg=float(phi.max()), slopeAtRootDeg=float(phi[0]),
                          slopeMaxima=int(np.sum((sg[1:] < 0) & (sg[:-1] > 0))), slopeSignChanges=changes,
                          heightToFullWidth_mm=hfull, heightOverTubeHalfWidth=hfull / Xc))
    cs = dict(sides=sides, tubeHalfWidthMax_mm=Xc * 1e3, peakMaxDeg=CLOSING_PEAK_MAX_DEG, heightMax=CLOSING_HEIGHT_MAX,
              fullFrac=CLOSING_FULL_FRAC)
    cs['passed'] = bool(all(sd['slopeSignChanges'] == 1 and sd['slopeMaxima'] == 1 and sd['peakSlopeDeg'] <= CLOSING_PEAK_MAX_DEG
                            and sd['heightOverTubeHalfWidth'] <= CLOSING_HEIGHT_MAX for sd in sides))
    return du, cs


# ------------------------------------------------------------------ main entry
def certify(asset_src, mode='generator', sidecar=None, reference=None, sigma_b=None, advected=None, design=None):
    """asset_src: path or dict. sidecar: generator sidecar dict (generator mode). reference: normal-compile asset (path or
    dict) used for the 'other fields unchanged' and C6 index/role comparison. advected: optional dict with generator
    passive-run interior points for the report-only comparison. design: dict(lambda_fraction, neck_max), default
    DESIGN_DEFAULT (the SSF-Q67 design); never taken from the sidecar."""
    dz = dict(DESIGN_DEFAULT)
    if design:
        dz.update(design)
    frac = dz['lambda_fraction']
    rule = dz.get('frame_rule', FRAME_RULE)   # 'neck' only to read the SSF-Q67 assets in their own frame (comparison)
    cyl_fd = dz.get('cyl')                    # RN2 fix round: frame-'cylneck' constants other than CYL_DEFAULTS (red
    #                                           control RN2-R6 reads the previous asset with CYL_PREV); never from the sidecar
    A = Asset(asset_src)
    nb = A.nb
    out = dict(mode=mode, checks={}, report={})
    ck = out['checks']
    rp = out['report']
    XD, XN, XM = A.mat(A.D), A.mat(A.N), A.mat(A.M)
    T = A.T
    aN = tri_area(XN, T)
    sign = np.where(aN > 0, 1.0, -1.0)
    majority = 1.0 if (aN > 0).sum() >= (aN < 0).sum() else -1.0
    normal_ok = bool(np.all(sign == majority) and np.all(aN != 0))

    # C1
    c1 = {}
    for lab, X0, X1, f0, f1 in (('DN', XD, XN, 0.0, 0.5), ('NM', XN, XM, 0.5, 1.0)):
        m, tm = chord_triangle_min(X0, X1, T, majority)
        i = int(np.argmin(m))
        c1[lab] = dict(minTri_mm2=float(0.5 * m[i] * 1e6), triangle=i, t=float(tm[i]), fill=float(f0 + (f1 - f0) * tm[i]),
                       nonPositive=int((m <= 0).sum()),
                       minChordAreaRatio=float(np.min(0.5 * m / np.abs(aN))))
    ck['C1'] = dict(passed=bool(normal_ok and c1['DN']['nonPositive'] == 0 and c1['NM']['nonPositive'] == 0),
                    normalOrientationConsistent=normal_ok, **c1)

    # C2 (report; generator mode also requires > 0 per section 10.1)
    c2 = {}
    for lab, X1 in (('DN', XD), ('NM', XM)):
        Am = affine(XN, X1, T)
        Ssym = 0.5 * (Am + np.swapaxes(Am, 1, 2))
        lam = np.linalg.eigvalsh(Ssym)[:, 0]
        c2[lab] = dict(lambdaMin=float(lam.min()), triangle=int(np.argmin(lam)), nonPositive=int((lam <= 0).sum()))
    ck['C2'] = dict(allPositive=bool(c2['DN']['nonPositive'] == 0 and c2['NM']['nonPositive'] == 0), **c2)

    # C3
    hits = {}
    for lab, P1 in (('DN', A.D[:nb]), ('NM', A.M[:nb])):
        h = ccd_contacts(A.N[:nb], P1, A.E, nb)
        hits[lab] = dict(count=len(h), first=sorted(h, key=lambda x: x['t'])[:5])
    gp = GapPairs(A)
    g_na, g_far = [], []
    for k in range(NFILL):
        f = k / (NFILL - 1)
        B = replay(A.D, A.N, A.M, f)
        g_na.append(float(gp.gaps(B, gp.nonadj).min()))
        g_far.append(float(gp.gaps(B, gp.far).min()))
    base = gp.gaps(A.N, gp.nonadj).min()
    ck['C3'] = dict(passed=bool(hits['DN']['count'] == 0 and hits['NM']['count'] == 0 and base > 0),
                    contactsDN=hits['DN'], contactsNM=hits['NM'], normalSimple=bool(base > 0),
                    minNonAdjacentGap_mm=min(g_na) * 1e3, minNonAdjacentGapFill=float(np.argmin(g_na) / (NFILL - 1)),
                    minRingSep5Gap_mm=min(g_far) * 1e3, minRingSep5GapFill=float(np.argmin(g_far) / (NFILL - 1)),
                    ringSep5Gap_mm_D_N_M=[g_far[0] * 1e3, g_far[NFILL // 2] * 1e3, g_far[-1] * 1e3])

    # C4
    def net_quad(P0, P1):
        tot = np.zeros(3)
        for L in A.loops:
            ids = A.loop_ids(L)
            q = np.array(poly_area_quadratic(P0[ids], P1[ids]))
            s = np.sign(shoelace(A.N[ids]))
            tot += (1 if L['kind'] == 'outer' else -1) * s * q
        return tot
    mono = {}
    for lab, P0, P1 in (('DN', A.D, A.N), ('NM', A.N, A.M)):
        a0, a1, a2 = net_quad(P0[:nb], P1[:nb])
        mono[lab] = dict(dA_dt_start=float(a1), dA_dt_end=float(a1 + 2 * a2), monotoneIncreasing=bool(a1 > 0 and a1 + 2 * a2 > 0))
    chambers = [(c['name'], c['vertexIDs']) for c in A.d['chambers']]
    throats = [(t['name'], t['vertexIDs']) for t in A.d['throats']]
    tabs, err = build_area_tables(chambers, throats, [tuple(q) for q in A.D.tolist()], [tuple(q) for q in A.N.tolist()],
                                  [tuple(q) for q in A.M.tolist()])
    An = A.net(A.N)
    ck['C4'] = dict(passed=bool(mono['DN']['monotoneIncreasing'] and mono['NM']['monotoneIncreasing'] and err is None),
                    netRatio_D_M=[A.net(A.D) / An, A.net(A.M) / An], chords=mono, areaTableError=err,
                    areaTableWorstRelDrop={t['regionName']: t['worstRelDrop'] for t in (tabs or [])})

    # C5
    holes = [L for L in A.loops if L['kind'] == 'hole']
    hole_rep = []
    area_pos = True
    for L in holes:
        ids = A.loop_ids(L)
        mins = []
        hn = abs(shoelace(A.N[ids]))
        s = np.sign(shoelace(A.N[ids]))
        for P0, P1 in ((A.D, A.N), (A.N, A.M)):
            q = poly_area_quadratic(P0[ids], P1[ids])
            mins.append(quad_min(*(s * np.array(q)), end0=s * shoelace(P0[ids]), end1=s * shoelace(P1[ids])))
        hm = abs(shoelace(A.MS[ids]))
        hd = abs(shoelace(A.D[ids]))
        sN, sM = pca_std(A.N[ids]), pca_std(A.MS[ids])
        gN, gM = ring_gap(A.N, ids), ring_gap(A.MS, ids)
        pos = bool(min(mins) > 1e-9 * hn)   # strictly positive up to 1e-9 of the normal hole area (round-off)
        area_pos &= pos
        hole_rep.append(dict(start=L['start'], holeRatio_D=hd / hn, holeRatio_M=hm / hn, minPathArea_mm2=min(mins) * 1e6,
                             pcaStd_mm_N=(sN * 1e3).tolist(), pcaStd_mm_M=(sM * 1e3).tolist(), pcaMinorRatio=float(sM[0] / sN[0]),
                             aspect_N=float(sN[1] / sN[0]) if sN[0] > 0 else float('inf'),
                             aspect_M=float(sM[1] / sM[0]) if sM[0] > 0 else float('inf'),
                             ringGap5_mm_N=gN * 1e3, ringGap5_mm_M=gM * 1e3, ringGap5Ratio=gM / gN))
    c5 = dict(holes=hole_rep, allHoleAreasPositive=area_pos)
    oL0 = [L for L in A.loops if L['kind'] == 'outer'][0]
    outerN = abs(shoelace(A.N[A.loop_ids(oL0)]))
    lstd0 = sorted({c['lambdaStd'] for c in A.d['chambers']})[0]
    rhoA0 = (frac * A.d.get('lambdaMax', float('nan')) / lstd0) ** 2
    for h, L in zip(hole_rep, holes):
        f = abs(shoelace(A.N[A.loop_ids(L)])) / outerN
        h['holeShare_N'] = f
        h['rhoTube'] = rho_tube(f, rhoA0)
        H0, H1 = A.N[A.loop_ids(L)], A.MS[A.loop_ids(L)]
        if abs(shoelace(H1)) > 1e-9 * abs(shoelace(H0)) and np.sign(shoelace(H1)) == np.sign(shoelace(H0)):
            with np.errstate(all='ignore'):
                m0, m1 = area_moment_std(H0), area_moment_std(H1)
                h['areaMomentMinorRatio'] = float(m1[0] / m0[0])
                h['areaMomentAspect_N_M'] = [float(m0[1] / m0[0]), float(m1[1] / m1[0]) if m1[0] > 0 else float('inf')]
                h['shapeVsSimilarN'] = shape_residual(H0, H1)
        else:   # degenerate or reversed max hole (manual red controls): no shape metric
            h['areaMomentMinorRatio'] = 0.0
            h['areaMomentAspect_N_M'] = [None, None]
            h['shapeVsSimilarN'] = None
    if mode == 'generator' and sidecar is not None:
        prm = sidecar['params']
        # target from the design (review N5): the sidecar's 'tube' and 'sink' switches are not consulted
        rho_list = [max(prm['rho_H'], h['rhoTube']) for h in hole_rep]
        for h, r in zip(hole_rep, rho_list):
            h['targetRhoHEff'] = r
        band = all(abs(h['holeRatio_M'] - r) <= 0.005 for h, r in zip(hole_rep, rho_list))
        declared = sidecar.get('rhoHEff')
        c5['declaredRhoHEffMatches'] = (None if declared is None else
                                        bool(all(abs(a_ - b_) < 1e-12 for a_, b_ in zip(rho_list, declared))))
        c5['rhoHDeclared'] = prm['rho_H']
        c5['rhoHIsDesignDefault'] = bool(abs(prm['rho_H'] - RHO_H_DESIGN) < 1e-12)
        c5['sidecarSwitches'] = dict(tube=prm.get('tube', True), sink=prm.get('sink', True))
        # placement (review N1): the hole translates with the body, c + e^{s_m/2} (c_j - c)
        aNs = tri_area(XN, T)
        cmat = ((XN[T[:, 0]] + XN[T[:, 1]] + XN[T[:, 2]]) / 3.0 * aNs[:, None]).sum(0) / aNs.sum()
        esc = math.exp(0.5 * sidecar['s_m'])
        oidsU = A.loop_ids(oL0)
        sU, RU, tU = umeyama(A.N[oidsU], A.MS[oidsU])
        place_ok = True
        for h, L in zip(hole_rep, holes):
            ids = A.loop_ids(L)
            cN, cM = poly_centroid(A.N[ids]), poly_centroid(A.MS[ids])
            size = math.sqrt(abs(shoelace(A.N[ids])))
            dev = float(np.linalg.norm(cM - (cmat + esc * (cN - cmat))) / size)
            devU = float(np.linalg.norm(cM - (sU * (RU @ cN) + tU)) / size)
            h['placement'] = dict(devRel=dev, dev_mm=dev * size * 1e3, outerUmeyamaDevRel=devU, outerUmeyamaDev_mm=devU * size * 1e3,
                                  centroidShift_mm=float(np.linalg.norm(cM - cN) * 1e3), sqrtHoleArea_mm=size * 1e3)
            place_ok &= dev <= HOLE_PLACEMENT_TOL
        c5['placementOK'] = bool(place_ok)
        c5['materialCentroid'] = cmat.tolist()
        slit = [h for h in hole_rep if h['areaMomentMinorRatio'] < 0.6 or h['ringGap5Ratio'] < 0.6]
        c5.update(targetBandOK=band, slitWarning=bool(slit))
        c5['passed'] = bool(area_pos and band and place_ok and not slit)
    else:
        c5['passed'] = bool(area_pos)
    ck['C5'] = c5

    # C6
    n_out = [L for L in A.loops if L['kind'] == 'outer'][0]['count']
    exp_vertices = [n_out - 3, n_out - 2, n_out - 1, 0, 1, 2]
    roles_ok = (A.noz['vertices'] == exp_vertices and A.noz['lips'] == [n_out - 1, 0] and A.noz['knot'] == [n_out - 2, 1]
                and A.root == (n_out - 3, 2))
    if reference is not None:
        R = Asset(reference)
        roles_ok = roles_ok and R.noz == A.noz and R.root == A.root
    kl = list(A.noz['knot']) + list(A.noz['lips'])
    pairs = [(i, j) for a_, i in enumerate(kl) for j in kl[a_ + 1:]]
    body = math.sqrt(A.net(A.MS) / An)     # SSF-Q67: body scale of M_SSF (the knot block follows the body, not the neck)
    ratios = np.array([np.linalg.norm(A.M[i] - A.M[j]) / np.linalg.norm(A.N[i] - A.N[j]) for i, j in pairs])
    sim_dev = float(np.max(np.abs(ratios / body - 1)))
    order = {}
    axis_ok = True
    for lab, B in (('D', A.D), ('N', A.N), ('M', A.M)):
        uk = float(np.min(B[kl] @ A.ax))
        ur = float(np.max(B[list(A.root)] @ A.ax))
        order[lab] = dict(u_k_minus_u_r_mm=(uk - ur) * 1e3)
        lm = (B[A.noz['lips'][0]] + B[A.noz['lips'][1]]) / 2
        rm = (B[A.root[0]] + B[A.root[1]]) / 2
        order[lab]['axisDot'] = float((lm - rm) @ A.ax / np.linalg.norm(lm - rm))
        axis_ok &= order[lab]['axisDot'] > 0
    order_ok = all(v['u_k_minus_u_r_mm'] > 0 for v in order.values())
    c6_gate = (roles_ok and order_ok and axis_ok and sim_dev < 1e-3) if mode == 'generator' else (roles_ok and order_ok and axis_ok)
    ck['C6'] = dict(passed=bool(c6_gate), knotSimilarityGated=(mode == 'generator'), rolesUnchanged=bool(roles_ok),
                    knotBlockSimilarityDev=sim_dev, bodyScale=body, knotBlockPairRatios=ratios.tolist(),
                    orderAndAxis=order, orderOK=bool(order_ok), axisOK=bool(axis_ok))

    # other fields unchanged versus the normal compile (section 3.4)
    if reference is not None:
        Rd = R.d
        diff = []
        for k in Rd:
            if k in ('keyframes', 'areaTables'):
                continue
            if Rd[k] != A.d.get(k):
                diff.append(k)
        if Rd['keyframes']['standard'] != A.d['keyframes']['standard']:
            diff.append('keyframes.standard')
        if set(A.d) != set(Rd):
            diff.append('keyset')
        rp['fieldsChangedVersusNormal'] = diff

    # C7 (generator only). Review S1: in generator mode a missing sidecar fails C7 and C8 (their declared constants cannot
    # be checked) instead of dropping them, and C11 and C12 run without it (they read no sidecar constant)
    jn = junction(A, FRAME_DEFAULTS['beta_J'], rule=rule, fd=cyl_fd) if mode == 'generator' else None
    if mode == 'generator' and sidecar is None:
        ck['C7'] = dict(passed=False, sidecarMissing=True, junctionFound=jn is not None)
        ck['C8'] = dict(passed=False, sidecarMissing=True, frameConstantsAtDesignDefault=False)
    if mode == 'generator' and sidecar is not None:
        FD = FRAME_DEFAULTS
        c7 = dict(junctionFound=jn is not None, frameConstants='design defaults')
        if jn is not None:
            R_ = XN - jn['O']
            u = R_ @ A.ax
            w = np.abs(R_ @ A.pp)
            Lk7 = jn['Lk']
            c7['slabContamination'] = int(np.sum((u > jn['uJ']) & (w > jn['a2'])))
            c7['slabContaminationAtWalkJunction'] = int(np.sum((u > jn['uJ_walk']) & (w > jn['a2'])))
            c7['neckFlanked'] = bool(jn['uJ'] >= jn.get('ramp_top', jn['u_r'] - Lk7))
            Lb = jn['Lb']
            c7['bandLateralPoints'] = int(np.sum((u > jn['uJ'] - Lb) & (u <= jn['uJ']) & (w > jn['a2'])))
            c7['uJ_mm'] = jn['uJ'] * 1e3
            c7['uJ_walk_mm'] = jn['uJ_walk'] * 1e3
            c7['a1_mm'] = jn['a1'] * 1e3
            c7['Lb_mm'] = jn['Lb'] * 1e3
            c7['matchesSidecar'] = bool(abs(jn['uJ'] - sidecar['neck']['uJ']) < 1e-12 and abs(jn['a1'] - sidecar['neck']['a1']) < 1e-12
                                        and abs(jn['Lb'] - sidecar['neck']['Lb']) < 1e-12)
        kap = sidecar['kappa'] if isinstance(sidecar['kappa'], list) else [sidecar['kappa']] * len(hole_rep)
        if sidecar['params'].get('sink', True):
            law = [math.exp(-k * sidecar['s_m']) for k in kap]
        else:
            law = [math.exp(sidecar['s_m'])] * len(hole_rep)
        c7['holeLawTarget'] = law
        c7['holeLawDev'] = [abs(h['holeRatio_M'] - l_) for h, l_ in zip(hole_rep, law)]
        c7['passed'] = bool(jn is not None and c7['slabContamination'] == 0 and not c7['neckFlanked']
                            and all(x <= 0.005 for x in c7['holeLawDev']))
        ck['C7'] = c7

        # C8 (generator only): endpoint targets from the design constants and the asset's lambda fields
        lstd = sorted({c['lambdaStd'] for c in A.d['chambers']})
        lam_ok = len(lstd) == 1 and 'lambdaMax' in A.d
        c8 = dict(lambdaStd=lstd, lambdaMax=A.d.get('lambdaMax'))
        if lam_ok:
            rho_A = (frac * A.d['lambdaMax'] / lstd[0]) ** 2
            sig_b = 1.0 / lstd[0]
            netM = A.net(A.MS) / An           # SSF-Q67: M_SSF = max - maxNeckDisplacement
            c8['netRatio_Mactual'] = A.net(A.M) / An
            c8['lambdaFraction'] = frac
            sig_neck = lstd[0] ** -0.5
            c8.update(rho_A=rho_A, sigma_b=sig_b, sigma_n=SIGMA_N, sigma_neck=sig_neck, netRatio_M=netM, netRatioRelDev=abs(netM / rho_A - 1))
            cylr = rule == 'cylneck'
            cdj = dict(CYL_DEFAULTS, **(cyl_fd or {}))
            if jn is not None:
                cdj['sigma_lat'] = jn['cd']['sigma_lat']
            neck_decl = (all(abs(sidecar['params'].get(k, float('nan')) - cdj[k]) <= 1e-9 for k in ('sigma_ax', 'sigma_lat'))
                         if cylr else abs(sidecar.get('sigma_neck', float('nan')) - sig_neck) <= 1e-12)
            c8['declaredMatchesDesign'] = bool(abs(sidecar['rho_A'] - rho_A) <= 1e-12 * rho_A and abs(sidecar['sigma_b'] - sig_b) <= 1e-12
                                               and abs(sidecar['params']['sigma_n'] - SIGMA_N) <= 1e-12 and neck_decl)
            kl8 = list(A.noz['knot']) + list(A.noz['lips'])
            c8['knotBlockSimilarityDev'] = pair_ratio_dev(A.N, A.D, kl8, SIGMA_N)
            if jn is not None:
                Lb = jn['Lb']
                uN = (A.N - jn['O']) @ A.ax
                wN = np.abs((A.N - jn['O']) @ A.pp)
                body = np.nonzero(uN < jn['uJ'] - Lb)[0]
                Lk = jn['Lk']
                core = [v for v in jn['neck'] if v not in kl8 and jn['uJ'] <= uN[v] <= jn.get('ramp_top', jn['u_r'] - Lk) and wN[v] <= jn['a1']]
                c8['nozzleRegionSimilarityDev'] = pair_ratio_dev(A.N, A.D, A.noz['vertices'], SIGMA_N)
                c8['bodyVertices'] = int(len(body))
                c8['bodySimilarityDev'] = pair_ratio_dev(A.N, A.D, body, sig_b) if len(body) >= 3 else None
                c8['neckBodyVertices'] = [int(v) for v in core]
                # fewer than two neck-body vertices (very short necks, e.g. rabbit-cookie at 14 mm): the target has no pair
                # to check and is vacuous; recorded, not failed
                if cylr:
                    # Q72 anisotropic neck rest: lateral sigma_lat per vertex, axial sigma_ax between the neck vertices
                    cdz = jn['cd']
                    RN_, RD_ = A.N[core] - jn['O'], A.D[core] - jn['O']
                    wn_, wd_ = RN_ @ A.pp, RD_ @ A.pp
                    un_, ud_ = RN_ @ A.ax, RD_ @ A.ax
                    lat = [abs(b_ / a_ / cdz['sigma_lat'] - 1) for a_, b_ in zip(wn_, wd_) if abs(a_) > 1e-6]
                    I_, J_ = np.triu_indices(len(core), 1)
                    du = un_[I_] - un_[J_]
                    keep_ = np.abs(du) > 1e-6
                    axd = np.abs((ud_[I_] - ud_[J_])[keep_] / du[keep_] / cdz['sigma_ax'] - 1)
                    c8['neckBodySimilarityDev'] = float(max(lat + axd.tolist())) if len(core) >= 2 else 0.0
                    c8['neckBodyRule'] = 'anisotropic rest (sigma_ax, sigma_lat), cylneck'
                else:
                    c8['neckBodySimilarityDev'] = pair_ratio_dev(A.N, A.D, core, sig_neck) if len(core) >= 2 else 0.0
                c8['neckBodyVacuous'] = bool(len(core) < 2)
                # review N2: the whole deflated boundary against the decision-5 map (axial scale included)
                Fd = cyl_map(A, jn, 'D', frac) if cylr else design_deflated(A, jn, Lb, Lk, sig_b, SIGMA_N, sig_neck)
                if Fd is not None:
                    err = np.linalg.norm(A.D[:nb] - Fd, axis=1)
                    uD = (A.N[:nb] - jn['O']) @ A.ax
                    wD = np.abs((A.N[:nb] - jn['O']) @ A.pp)
                    neckreg = (uD >= jn['uJ']) & (wD <= jn['a1'])
                    c8['designMapDev'] = float(err.max() / jn['a1'])
                    c8['designMapDevAt'] = int(np.argmax(err))
                    c8['designMapDevNeckRegion'] = float(err[neckreg].max() / jn['a1'])
                    c8['designMapNeckRegionVertices'] = int(neckreg.sum())
                else:
                    c8['designMapDev'] = None
            else:
                c8['bodySimilarityDev'] = None
                c8['neckBodySimilarityDev'] = None
                c8['designMapDev'] = None
            prm8 = sidecar['params']
            if cylr:
                declared_frame = dict({k: prm8.get(k, float('nan')) for k in CYL_DEFAULTS}, sigma_n=prm8.get('sigma_n', float('nan')),
                                      lambda_fraction=prm8.get('lambda_fraction', 0.985))
                design_frame = dict(CYL_DEFAULTS, **(cyl_fd or {}), sigma_n=SIGMA_N, lambda_fraction=frac)
                if jn is not None:
                    design_frame['sigma_lat'] = jn['cd']['sigma_lat']
                declared_frame = {k: (prm8.get(k, 'law' if k == 'band_rule' else None) if isinstance(v, str) or v is None else declared_frame[k])
                                  for k, v in design_frame.items()}   # the previous generator had only the band law
            else:
                declared_frame = dict({k: prm8.get(k, v) for k, v in FRAME_DEFAULTS.items()}, sigma_n=prm8.get('sigma_n', float('nan')),
                                      sigma_neck=sidecar.get('sigma_neck', float('nan')), lambda_fraction=prm8.get('lambda_fraction', 0.985))
                design_frame = dict(FRAME_DEFAULTS, sigma_n=SIGMA_N, sigma_neck=sig_neck, lambda_fraction=frac)
            c8['frameConstantsDeclared'] = declared_frame
            c8['frameRuleDeclared'] = prm8.get('frame')
            def _same(a_, b_):
                if isinstance(b_, str) or b_ is None:
                    return a_ == b_
                return a_ is not None and not isinstance(a_, str) and abs(a_ - b_) < 1e-12
            c8['frameConstantsAtDesignDefault'] = bool(all(_same(declared_frame.get(k), v) for k, v in design_frame.items())
                                                       and prm8.get('frame') == rule)
            c8['passed'] = bool(c8['declaredMatchesDesign'] and c8['frameConstantsAtDesignDefault'] and c8['netRatioRelDev'] < C8_TOL
                                and c8['knotBlockSimilarityDev'] is not None and c8['knotBlockSimilarityDev'] < C8_TOL
                                and c8['neckBodySimilarityDev'] is not None and c8['neckBodySimilarityDev'] < C8_TOL
                                and c8['bodySimilarityDev'] is not None and c8['bodySimilarityDev'] < C8_TOL
                                and c8['designMapDev'] is not None and c8['designMapDev'] < C8_TOL)
        else:
            c8['passed'] = False
        ck['C8'] = c8

    # C11 and C12 (generator only, SSF-Q67 design): required whenever the design has the neck term or the asset carries
    # maxNeckDisplacement, with or without a sidecar (review S1)
    if mode == 'generator' and (dz['neck_max'] or A.hasNeckField):
        c11, c12 = neck_checks(A, jn, ck, frac, An, XN, T)
        c11['sidecarMissing'] = sidecar is None
        c11['frameConstantsAtDesignDefault'] = bool(ck['C8'].get('frameConstantsAtDesignDefault', False))
        c11['passed'] = bool(c11['passed'] and c11['frameConstantsAtDesignDefault'])
        ck['C11'] = c11
        ck['C12'] = c12

    # C9 deflated recognisability (generator gate, reported in both modes) and C10 max outer bigger (generator gate)
    jn9 = junction(A, BETA_J_DEFAULT, rule=rule, fd=cyl_fd)
    lstd9 = sorted({c['lambdaStd'] for c in A.d['chambers']})[0]
    sb9 = 1.0 / lstd9
    c9 = dict(netExcess=float((A.net(A.D) / An) / sb9 ** 2), netExcessMax=C9_NET_EXCESS, bodyResidualMax=C9_BODY_RESIDUAL)
    if jn9 is not None:
        oids9 = A.loop_ids([L for L in A.loops if L['kind'] == 'outer'][0])
        neckset = set(jn9['neck'])
        bodyv = np.array([v for v in oids9 if v not in neckset])
        sfit, Rfit, tfit = umeyama(A.D[bodyv], A.N[bodyv])
        back = (sfit * (Rfit @ A.D[bodyv].T)).T + tfit
        res9 = np.linalg.norm(back - A.N[bodyv], axis=1)
        c9['bodyResidualRel'] = float(res9.max() / math.sqrt(An))
        c9['bodyResidualRms_mm_normalScale'] = float(np.sqrt(np.mean(res9 ** 2)) * 1e3)
        c9['bodyResidualMax_mm_deflated'] = float(res9.max() / sfit * 1e3)
        c9['bodyResidualAt'] = int(bodyv[int(np.argmax(res9))])

        def neck_body_ratio(B):
            lm = (B[A.noz['lips'][0]] + B[A.noz['lips'][1]]) / 2
            un = (B[list(neckset)] - lm) @ A.ax
            ub = (B[bodyv] - lm) @ A.ax
            neck_len = float(-un.min())
            return neck_len, float(np.ptp(ub)), neck_len / float(np.ptp(ub))
        nD, bD, rD9 = neck_body_ratio(A.D)
        nN, bN, rN9 = neck_body_ratio(A.N)
        c9.update(neckLength_mm_D=nD * 1e3, bodyLength_mm_D=bD * 1e3, neckOverBody_D=rD9, neckOverBody_N=rN9,
                  neckLength_mm_N=nN * 1e3, bodyLength_mm_N=bN * 1e3)
        c9['passed'] = bool(c9['netExcess'] <= C9_NET_EXCESS and c9['bodyResidualRel'] <= C9_BODY_RESIDUAL)
    else:
        c9['passed'] = False
    oL10 = [L for L in A.loops if L['kind'] == 'outer'][0]
    o10 = A.loop_ids(oL10)
    c10 = dict(outerLoopAreaRatio_M=float(abs(shoelace(A.M[o10])) / abs(shoelace(A.N[o10]))))
    c10['passed'] = bool(c10['outerLoopAreaRatio_M'] > 1.0)
    if mode == 'generator':
        ck['C9'] = c9
        ck['C10'] = c10
    else:
        rp['C9'] = c9
        rp['C10'] = c10

    # report-only quantities
    rD = tri_area(XD, T) / aN
    i = int(np.argmin(rD))
    cen = XN[T[i]].mean(0)
    sb = sigma_b if sigma_b is not None else (sidecar['sigma_b'] if sidecar else None)
    rp['deflatedTriAreaRatio'] = dict(min=float(rD.min()), median=float(np.median(rD)), triangle=i,
                                      centroidNormal_mm=(cen * 1e3).tolist(),
                                      overCompressedFlag=(bool(rD.min() < sb * sb / 4) if sb else None),
                                      threshold=(sb * sb / 4 if sb else None))
    rM = tri_area(XM, T) / aN
    rp['maxTriAreaRatio'] = dict(min=float(rM.min()), median=float(np.median(rM)), max=float(rM.max()))
    # outer-loop area (gas plus holes) ratios and the hole share of the normal outer area (review E1, report only)
    oL = [L for L in A.loops if L['kind'] == 'outer'][0]
    oids = A.loop_ids(oL)
    oN = abs(shoelace(A.N[oids]))
    rp['outerLoopAreaRatio'] = dict(D=abs(shoelace(A.D[oids])) / oN, M=abs(shoelace(A.M[oids])) / oN,
                                    holeShareOfOuter_N=sum(abs(shoelace(A.N[A.loop_ids(L)])) for L in holes) / oN)
    # deflated knot rest length (knot pair distance, probe/AssetAdapter.swift:166-172) relative to normal, both modes
    k0_, k1_ = A.noz['knot']
    rp['deflatedKnotRestRatio'] = float(np.linalg.norm(A.D[k0_] - A.D[k1_]) / np.linalg.norm(A.N[k0_] - A.N[k1_]))
    if advected is not None:
        rp['advected'] = advected

    # author-geometry contribution (section 8.3), max in X_mat (269 normalisation) relative to normal
    lam269 = math.sqrt(A.net(A.MS) / An)     # SSF-Q67: body-basis 269 normalization (the table without the neck term)

    def dist(B, i, j):
        return float(np.linalg.norm(B[i] - B[j]))

    r0, r1 = A.root
    l0, l1 = A.noz['lips']
    k0, k1 = A.noz['knot']

    def axial(B):
        return float(np.linalg.norm((B[l0] + B[l1]) / 2 - (B[r0] + B[r1]) / 2))

    quad = [k0, l0, l1, k1]
    qa = lambda B: abs(shoelace(B[quad]))
    contrib = dict(scale269=lam269,
                   rootWidth=dist(A.M, r0, r1) / dist(A.N, r0, r1) / lam269,
                   neckSpecAxial=axial(A.M) / axial(A.N) / lam269,
                   knotWidth=dist(A.M, k0, k1) / dist(A.N, k0, k1) / lam269,
                   lipWidth=dist(A.M, l0, l1) / dist(A.N, l0, l1) / lam269,
                   # RN-2026-09-25: None when the knot quad is degenerate at normal (knot points on the lip line)
                   knotBlockArea=(qa(A.M) / qa(A.N) / lam269 ** 2) if qa(A.N) > 1e-14 else None,
                   raw=dict(rootWidth=dist(A.M, r0, r1) / dist(A.N, r0, r1), knotWidth=dist(A.M, k0, k1) / dist(A.N, k0, k1),
                            lipWidth=dist(A.M, l0, l1) / dist(A.N, l0, l1)),
                   deflated=dict(rootWidth=dist(A.D, r0, r1) / dist(A.N, r0, r1), knotWidth=dist(A.D, k0, k1) / dist(A.N, k0, k1),
                                 lipWidth=dist(A.D, l0, l1) / dist(A.N, l0, l1), neckSpecAxial=axial(A.D) / axial(A.N)),
                   mm_N=dict(rootWidth=dist(A.N, r0, r1) * 1e3, knotWidth=dist(A.N, k0, k1) * 1e3, lipWidth=dist(A.N, l0, l1) * 1e3,
                             neckSpecAxial=axial(A.N) * 1e3))
    jn = junction(A, BETA_J_DEFAULT, rule=rule)
    if jn is not None:
        def span(B):
            v = B[jn['neck']]
            lm = (B[l0] + B[l1]) / 2
            return float(-((v - lm) @ A.ax).min())
        contrib['upperNeck_mm_N_D_Mraw'] = [span(A.N) * 1e3, span(A.D) * 1e3, span(A.M) * 1e3]
        contrib['upperNeck'] = span(A.M) / span(A.N) / lam269
    rp['authorContribution'] = contrib

    keys = ['C1', 'C3', 'C4', 'C5', 'C6'] + [k for k in ('C7', 'C8', 'C9', 'C10', 'C11', 'C12') if k in ck]
    out['passedAll'] = bool(all(ck[k]['passed'] for k in keys))
    if mode == 'generator':
        out['passedAllWithC2'] = bool(out['passedAll'] and ck['C2']['allPositive'])
    out['failed'] = [k for k in keys if not ck[k]['passed']]
    return out
