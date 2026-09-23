"""Analytic annulus tests of the SSF max field (design doc 10.1 inputs) and red control R1 (bare Poisson closure).

Flow-only test: a polar annulus mesh (no nozzle, no knot window, all nodes advected; not an asset, no mean-value weights),
field v = 0.5 x + grad N_H with density -(1+kappa) on the current inner ring, imported from ssf_generator.hole_velocity.
Closed form: a = a0 e^{-kappa s/2}, R^2 = a0^2 e^{-kappa s} + (R0^2 - a0^2) e^s = a^2 + (R0^2 - a0^2) e^s
(the design draft 4.2 printed a^2 e^{-kappa s}, which double-counts the hole decay; corrected here and in the design doc).
Annulus convention q = a^2/(R^2 - a^2) as in decision 272.
Draft source: design-phase/tri-state-A/annulus.py and q01.py (paths rewritten, s=3 stress kept, Poisson ODE added).
"""
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from ssf_generator import hole_velocity, sarea, RHO_A, NormalInput  # noqa: E402

BASE = os.path.dirname(HERE)
WT = os.path.abspath(os.path.join(BASE, '..', '..', '..', '..', '..'))


def analytic(R0, a0, s, kappa):
    a = a0 * math.exp(-kappa * s / 2)
    R = math.sqrt(a0 * a0 * math.exp(-kappa * s) + (R0 * R0 - a0 * a0) * math.exp(s))
    R_draft = math.sqrt(a * a * math.exp(-kappa * s) + (R0 * R0 - a0 * a0) * math.exp(s))
    return dict(a=a, R=R, holeRatio=(a / a0) ** 2, netRatio=(R * R - a * a) / (R0 * R0 - a0 * a0),
                R_draftFormula=R_draft, netRatio_draftFormula=(R_draft ** 2 - a * a) / (R0 * R0 - a0 * a0))


def mesh(R0, a0, nt=96, nr=12):
    th = np.linspace(0, 2 * np.pi, nt, endpoint=False)
    rs = a0 * (R0 / a0) ** np.linspace(0, 1, nr + 1)
    P = np.array([[r * math.cos(t + (i % 2) * math.pi / nt), r * math.sin(t + (i % 2) * math.pi / nt)] for i, r in enumerate(rs) for t in th])
    T = []
    for i in range(nr):
        for j in range(nt):
            a = i * nt + j
            b = i * nt + (j + 1) % nt
            c = (i + 1) * nt + j
            d = (i + 1) * nt + (j + 1) % nt
            T += [[a, b, c], [b, d, c]] if i % 2 == 0 else [[a, b, d], [a, d, c]]
    T = np.array(T)
    ar = tri(P, T)
    T[ar < 0] = T[ar < 0][:, [0, 2, 1]]
    return P, T, nt


def tri(X, T):
    a, b, c = X[T[:, 0]], X[T[:, 1]], X[T[:, 2]]
    return 0.5 * ((b - a)[:, 0] * (c - a)[:, 1] - (b - a)[:, 1] * (c - a)[:, 0])


def chord_min(X0, X1, T):
    e1 = X0[T[:, 1]] - X0[T[:, 0]]
    e2 = X0[T[:, 2]] - X0[T[:, 0]]
    d0 = X1[T[:, 0]] - X0[T[:, 0]]
    de1 = X1[T[:, 1]] - X0[T[:, 1]] - d0
    de2 = X1[T[:, 2]] - X0[T[:, 2]] - d0
    cr = lambda u, v: u[:, 0] * v[:, 1] - u[:, 1] * v[:, 0]
    a = cr(e1, e2)
    b = cr(de1, e2) + cr(e1, de2)
    c = cr(de1, de2)
    m = np.minimum(a, a + b + c)
    v = np.where(c > 0, -b / (2 * np.where(c > 0, c, 1)), -1.0)
    ins = (v > 0) & (v < 1)
    return 0.5 * np.where(ins, np.minimum(m, a + b * v + c * v * v), m)


def discrete(R0, a0, s_end, kappa, steps):
    P, T, nt = mesh(R0, a0)
    hole = np.arange(nt)[::-1]
    outer = np.arange(len(P) - nt, len(P))

    def vel(X):
        return 0.5 * X + hole_velocity(X, X[hole], -(1 + kappa))

    X = P.copy()
    h = s_end / steps
    for _ in range(steps):
        k1 = vel(X)
        k2 = vel(X + 0.5 * h * k1)
        k3 = vel(X + 0.5 * h * k2)
        k4 = vel(X + h * k3)
        X = X + h / 6 * (k1 + 2 * k2 + 2 * k3 + k4)
    Ah0, Ah = abs(sarea(P[hole])), abs(sarea(X[hole]))
    Ao0, Ao = abs(sarea(P[outer])), abs(sarea(X[outer]))
    rr = np.linalg.norm(X[hole], axis=1)
    Rr = np.linalg.norm(X[outer], axis=1)
    ratio = tri(X, T) / tri(P, T)
    return dict(holeRatio=Ah / Ah0, netRatio=(Ao - Ah) / (Ao0 - Ah0), aMean=float(rr.mean()), RMean=float(Rr.mean()),
                holeRadiusSpreadRel=float(rr.std() / rr.mean()), minTriRatio=float(ratio.min()), maxTriRatio=float(ratio.max()),
                chordMinTri=float(chord_min(P, X, T).min()), chordAllPositive=bool(chord_min(P, X, T).min() > 0))


def poisson_closure(q0, dt=1e-6):
    """Bare Poisson free-boundary growth on an annulus (-Lap phi = 1, phi = 0 on both rings, v = -grad phi).
    Radial solution phi = -r^2/4 + C ln r + D; with y = a^2, Y = R^2: dy/dt = y - 2C, dY/dt = Y - 2C,
    C = (Y - y) / (2 ln(Y/y)). Net area grows as e^t. Integrate until y reaches 0 (RK4, linear interpolation)."""
    Y, y = 1.0 + q0, q0          # R^2 - a^2 = 1

    def f(Y, y):
        C = (Y - y) / (2 * math.log(Y / y))
        return Y - 2 * C, y - 2 * C

    t = 0.0
    while True:
        k1 = f(Y, y)
        yy = [(Y + 0.5 * dt * k1[0], y + 0.5 * dt * k1[1])]
        if yy[0][1] <= 0:
            break
        k2 = f(*yy[0])
        yy = (Y + 0.5 * dt * k2[0], y + 0.5 * dt * k2[1])
        if yy[1] <= 0:
            break
        k3 = f(*yy)
        yy = (Y + dt * k3[0], y + dt * k3[1])
        if yy[1] <= 0:
            break
        k4 = f(*yy)
        Yn = Y + dt / 6 * (k1[0] + 2 * k2[0] + 2 * k3[0] + k4[0])
        yn = y + dt / 6 * (k1[1] + 2 * k2[1] + 2 * k3[1] + k4[1])
        if yn <= 0:
            break
        Y, y, t = Yn, yn, t + dt
    t_close = t + y / max(-f(Y, y)[1], 1e-300) if y > 0 else t
    closed_form = (q0 + 1) * math.log(q0 + 1) - q0 * math.log(q0)
    return dict(q0=q0, closeTimeNumeric=t_close, closeTimeClosedForm=closed_form, netRatioAtCloseNumeric=math.exp(t_close),
                netRatioAtCloseClosedForm=math.exp(closed_form))


def main():
    s_m = math.log(RHO_A)
    kappa = -math.log(0.72) / s_m
    out = dict(s_m=s_m, kappa=kappa, rho_A=RHO_A)
    cases = {}
    for q in (0.01, 0.1, 0.5):
        a0 = math.sqrt(q / (1 + q))
        cases[f'q0={q}'] = (1.0, a0)
    for sh in ('treble', 'donut'):
        nm = NormalInput(os.path.join(WT, 'Resources', 'meshes', sh + '.balloonmesh'))
        Ao = abs(sarea(nm.P[:nm.outer['count']]))
        Ah = sum(nm.hole_areas(nm.P))
        cases[f'{sh}-equal-area'] = (math.sqrt(Ao / math.pi), math.sqrt(Ah / math.pi))
    for name, (R0, a0) in cases.items():
        r = dict(R0=R0, a0=a0, q0=a0 * a0 / (R0 * R0 - a0 * a0))
        r['sm'] = dict(analytic=analytic(R0, a0, s_m, kappa), discrete240=discrete(R0, a0, s_m, kappa, 240))
        r['s3'] = dict(analytic=analytic(R0, a0, 3.0, kappa), discrete480=discrete(R0, a0, 3.0, kappa, 480))
        for key in ('sm', 's3'):
            an, di = r[key]['analytic'], r[key][[k for k in r[key] if k.startswith('discrete')][0]]
            r[key]['holeRatioErr'] = di['holeRatio'] - an['holeRatio']
            r[key]['netRatioErr'] = di['netRatio'] - an['netRatio']
            r[key]['aRelErr'] = di['aMean'] / an['a'] - 1
            r[key]['RRelErr'] = di['RMean'] / an['R'] - 1
        out[name] = r
        print(name, json.dumps({k: (r[k]['holeRatioErr'], r[k]['netRatioErr'], r[k]['aRelErr'], r[k]['RRelErr']) for k in ('sm', 's3')}))
    out['R1_poisson'] = poisson_closure(0.1)
    print('R1', json.dumps(out['R1_poisson']))
    os.makedirs(os.path.join(BASE, 'results'), exist_ok=True)
    with open(os.path.join(BASE, 'results', 'stageA-annulus.json'), 'w') as f:
        json.dump(out, f, indent=1, default=float)


if __name__ == '__main__':
    main()
