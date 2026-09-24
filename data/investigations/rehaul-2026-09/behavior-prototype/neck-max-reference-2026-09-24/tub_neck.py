"""Task step 2 (law part): can the same latex law plus geometry give the neck's standard state and a later opening?

Same normalized law as localfill orchestrator/tub.py and review/neck.py (LatexLaw.calibrated, 2D Laplace T(λ)/λ,
hardening clamp 0.999), λ measured relative to the deflated keyframe (skin rest).
  A. the SSF neck at standard sits at λ_n = 1/σ_neck = sqrt(λ_std): where is it on the tub curve;
  B. equal pressure with the body under the same law (no size factor): which λ would the neck take;
  C. with the 2D Laplace size factor k = ρ_body,rest / ρ_neck,rest (rest radii from the SSF deflated keyframe):
     the neck's standard equilibrium, its peak pressure and whether the body ever reaches it before max;
  D. body C-branch pressure Λ(f) from standard to max (for the pressure-paced candidate);
  E. calibration of the gas-limit estimate used in q67_reference.py against P3-D1 (legacy round: ΔP_max 112463 Pa,
     1.x n_max ~ 4.7 n_std).
"""
import math

import numpy as np

from neckref import Shape, LSTD, LMAX, LREF

C1, C2, M_H = 0.18, 0.018, 4.0


def T(l):
    l = np.asarray(l, float)
    x = np.clip((l * l - 1) / (LMAX ** 2 - 1), 0, 0.999)
    return np.where(l <= 1, 0.0, 2 * (C1 + C2 * l * l) * (1 - l ** -6) / (1 - x ** M_H))


PSTD = float(T(LSTD) / LSTD)


def P(l):
    return T(l) / np.asarray(l, float) / PSTD


L = np.linspace(1.0001, LMAX * 0.99999, 400001)
PL = P(L)
d = np.diff(PL)
ext = np.where(np.sign(d[1:]) != np.sign(d[:-1]))[0] + 1
lpk, lva = L[ext[0]], L[ext[1]]
print('tub: peak λ=%.3f P=%.3f, valley λ=%.3f P=%.3f, P(λ_std)=1, P(LREF=%.3f)=%.3f' % (lpk, PL[ext[0]], lva, PL[ext[1]], LREF, float(P(LREF))))

ln = math.sqrt(LSTD)
slope = float((P(ln + 1e-4) - P(ln - 1e-4)) / 2e-4)
print('\nA. SSF neck at standard: λ_n=sqrt(λ_std)=%.3f, P=%.3f, dP/dλ=%.3f (%s branch)'
      % (ln, float(P(ln)), slope, 'descending, unstable' if slope < 0 else 'rising'))
lA = L[(L < lpk)][np.argmin(abs(PL[L < lpk] - 1))]
lC = L[(L > lva)][np.argmin(abs(PL[L > lva] - 1))]
print('B. same law, equal pressure Λ=1 without size factor: A branch λ=%.3f, C branch λ=%.3f (= body λ_std); the author neck (λ=%.3f) is neither'
      % (lA, lC, ln))

print('\nC. 2D Laplace size factor k = body rest radius / neck rest half-width (SSF deflated keyframe):')
for s in ('round', 'notes', 'bunny', 'heart'):
    sh = Shape(s, 'ssf')
    ids = sorted({i for (i, j, c) in sh.ecls if c == 'body'})
    # body rest radius: sqrt(A_D / pi) of the net deflated area; neck rest half-width: a1 * sigma_neck and mean half-width
    rb = math.sqrt(sh.net_area(sh.D) / math.pi)
    nm = sh.neck_main(sh.D)
    wmean = np.mean([nm['W'][j] for j in (3, 4, 5, 6)]) / 2
    for lab, rn in (('a1·σ_neck', sh.a1 * 0.4792272870475122), ('mean station half-width', wmean)):
        k = rb / rn
        Lk = L[L < lpk]
        leq = Lk[np.argmin(abs(k * P(Lk) - 1))]
        ppk = k * float(P(lpk))
        opens = ppk < float(P(LREF))
        # body λ where body pressure reaches the neck peak
        lb = L[(L > lva)][np.argmin(abs(PL[L > lva] - ppk))] if opens else float('nan')
        print('  %-6s %-24s k=%5.2f  neck λ_eq(Λ=1)=%.3f (author %.3f)  neck peak Λ=%.2f  body Λ(LREF)=%.2f  -> %s'
              % (s, lab, k, leq, ln, ppk, float(P(LREF)),
                 ('opens at body λ=%.3f (λ-linear fill %.3f)' % (lb, 0.5 + 0.5 * (lb - LSTD) / (LREF - LSTD))) if opens else 'never opens before max'))

print('\nD. body C-branch Λ vs λ-linear fill (standard 0.5 -> max 1) and pressure-paced neck parameter g=(Λ-1)/(Λ(1)-1):')
P1 = float(P(LREF))
for f in (0.5, 0.6, 0.7, 0.8, 0.9, 0.95, 0.98, 1.0):
    l = LSTD + (f - 0.5) / 0.5 * (LREF - LSTD)
    Lam = float(P(l))
    print('  f=%.2f λ=%.3f Λ=%.3f g=%.3f' % (f, l, Lam, (Lam - 1) / (P1 - 1)))

print('\nE. gas-limit model calibration (legacy assets; P3-D1 GS9 round: ΔP_max 112463 Pa; 1.x round n_max ~4.7 n_std):')
for s in ('round', 'notes', 'bunny', 'heart', 'treble', 'rabbit-cookie', 'donut'):
    for aset in ('legacy', 'ssf'):
        sh = Shape(s, aset)
        AN, AM = sh.net_area(sh.N), sh.net_area(sh.M)
        l1 = LSTD * math.sqrt(AM / AN)
        dp_std = 4410.26363
        dp_max = dp_std * float(P(l1))
        Ad = AN / LSTD ** 2
        n_ratio = (101325 + dp_max) * (AM - Ad) ** 1.5 / ((101325 + dp_std) * (AN - Ad) ** 1.5)
        print('  %-13s %-6s λ(1)=%.4f (%.4f λmax), ΔP_max=%6.0f Pa, n_max/n_std=%.3f' % (s, aset, l1, l1 / LMAX, dp_max, n_ratio))
