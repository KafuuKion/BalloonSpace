"""Addendum A review (X1, X2, X10, X11): static checks of the low-speed terms on the reference meshes.
X1  low-speed translation: along-velocity factor 1 + b/|V| (b = 1.155 (v_n + v_t), direction mean), glide distance after
    a push at 0.1 and 0.3 m/s over 2 s and 5 s relative to decision 270, near-neutral terminal speeds V0 = 0.1, 0.3 m/s.
X2  rotation decay rate k_lin = k_n v_n + k_t v_t on the deflated keyframe (a_e with the current edge length, beta and
    the inertial masses of the standard state as decision 279), against normal; the rigid-rotation drag D_w decays at
    k_w in every state by construction.
X10 rigid-translation torque of the cubic BFD and of the linear term: stable zero-torque directions (d tau/d phi > 0,
    phi the body-frame velocity angle) and the crossover speed max|tau_lin(1 m/s)| / max|tau_cub(1 m/s)|.
X11 water (beta x 830): towing speed at the 2 N cap with the linear term, relative to the cubic-only 0.34 m/s of 4.3.
Vc  the crossover speed V_c of Cd(V) = Cd(1 m/s) (1 + V_c/V) fitted (least squares in log) to the standard sphere curve
    Cd = 24/Re (1 + 0.15 Re^0.687) + 0.42/(1 + 42500 Re^-1.16) for D = 0.3 m, nu = 1.5e-5 m^2/s over 5 to 50 mm/s; the
    isotropic linear term has V_c = 1.155 (v_n + v_t)."""
import numpy as np, json, os
from mesh import load, cr2
lam, kt = 1.0, 0.02
CANDS = [(0.02, 0.2), (0.003, 0.003), (0.02, 0.02), (0.01, 0.01), (0.02, 0.0)]
SHAPES = ['round', 'notes', 'donut', 'heart', 'bunny', 'treble', 'rabbit-cookie']
out = {}


def glide(b, v0, T, CM):
    # M v' = -C (v^2 + b v), direction mean; returns distance at T
    v, x, dt = v0, 0.0, 1e-4
    for _ in range(int(T / dt)):
        a = -CM * (v * v + b * v)
        v += a * dt; x += v * dt
    return x


print('X1 low-speed translation (direction mean; C/M per asset)')
for vn, vt in CANDS:
    b = 1.155 * (vn + vt)
    row = {'b': b, 'factor': {V: 1 + b / V for V in (0.1, 0.25, 0.3, 1.0)},
           'terminal': {V0: ((-b + np.sqrt(b * b + 4 * V0 * V0)) / 2) / V0 - 1 for V0 in (0.1, 0.3)}}
    gl = {}
    for shape in SHAPES:
        d = load(shape); CM = d['C'] / d['M']
        gl[shape] = {f'{v0}@{T}': glide(b, v0, T, CM) / glide(0.0, v0, T, CM) - 1 for v0 in (0.1, 0.3) for T in (2.0, 5.0)}
        gl[shape]['linRate'] = b * CM
    row['glide'] = gl
    out[f'X1 {vn},{vt}'] = row
    print(f' v=({vn},{vt}) b={b:.4f} factor@0.1/0.25/0.3/1: ' + ' '.join(f'{row["factor"][V]:.3f}' for V in (0.1, 0.25, 0.3, 1.0))
          + f'  terminal V0=0.1: {row["terminal"][0.1]*100:+.1f}%  V0=0.3: {row["terminal"][0.3]*100:+.1f}%')
    for shape in SHAPES:
        g = gl[shape]
        print(f'   {shape:14s} linRate={g["linRate"]:.4f}/s glide 0.1@2s {g["0.1@2.0"]*100:+.1f}% 0.1@5s {g["0.1@5.0"]*100:+.1f}% 0.3@2s {g["0.3@2.0"]*100:+.1f}% 0.3@5s {g["0.3@5.0"]*100:+.1f}%')


def rot_rates(d, beta, frame_X):
    X, m = frame_X, d['m']
    M = m.sum(); c = (m[:, None] * X).sum(0) / M
    I = (m * ((X - c) ** 2).sum(1)).sum()
    kn = ktt = 0.0
    for (i, j, L, n, kind) in d['edges']:
        if kind != 'outer': continue
        t = np.array([-n[1], n[0]]); a = beta * L / 2
        for k in (i, j):
            r = X[k] - c; zr = np.array([-r[1], r[0]])
            kn += a * (n @ zr) ** 2; ktt += a * (t @ zr) ** 2
    return I, kn / I, ktt / I


print('X2 deflated keyframe: k_n, k_t and k_lin (1/s)')
for shape in SHAPES:
    dn = load(shape); dd = load(shape, 'deflated')
    outer = [e for e in dn['edges'] if e[4] == 'outer']
    P = sum(e[2] for e in outer); beta = dn['C'] / (P * (4 / (3 * np.pi)) * ((1 + lam) / 2 + kt))
    In, knn, ktn = rot_rates(dn, beta, dn['X'])
    Id, knd, ktd = rot_rates(dd, beta, dd['X'])
    Pd = sum(e[2] for e in dd['edges'] if e[4] == 'outer')
    row = {'Inormal': In, 'Ideflated': Id, 'Iratio': Id / In, 'perimeterRatio': Pd / P, 'kn': [knn, knd], 'kt': [ktn, ktd]}
    for vn, vt in CANDS:
        row[f'klin {vn},{vt}'] = [knn * vn + ktn * vt, knd * vn + ktd * vt]
    out[f'X2 {shape}'] = row
    kl = row['klin 0.02,0.2']
    print(f' {shape:14s} I_defl/I_norm={Id/In:.3f} P ratio={Pd/P:.3f} k_n {knn:.3f}->{knd:.3f} k_t {ktn:.3f}->{ktd:.3f} '
          f'k_lin(0.02,0.2) {kl[0]:.3f}->{kl[1]:.3f}/s (tau {1/kl[1]:.2f}s; 0.3->0.05 rad/s in {np.log(6)/kl[1]:.1f}s)'
          f'  k_lin(0.003,0.003) {row["klin 0.003,0.003"][0]:.4f}->{row["klin 0.003,0.003"][1]:.4f}')


def torques(d, beta, vn, vt, V=1.0, N=720):
    X, m = d['X'], d['m']; M = m.sum(); c = (m[:, None] * X).sum(0) / M
    phis = np.linspace(0, 2 * np.pi, N, endpoint=False)
    tc = np.zeros(N); tl = np.zeros(N)
    for q, p in enumerate(phis):
        u = V * np.array([np.cos(p), np.sin(p)])
        for (i, j, L, n, kind) in d['edges']:
            if kind != 'outer': continue
            t = np.array([-n[1], n[0]]); a = beta * L / 2
            sn, st = n @ u, t @ u
            fc = -a * (abs(sn) * sn * n + kt * abs(st) * st * t)
            fl = -a * (vn * sn * n + vt * st * t)
            for k in (i, j):
                r = X[k] - c
                tc[q] += cr2(r, fc); tl[q] += cr2(r, fl)
    return phis, tc, tl


def stable_zeros(phis, tau):
    z = []
    N = len(phis)
    for q in range(N):
        a, b = tau[q], tau[(q + 1) % N]
        if a == 0 or a * b < 0:
            # body-frame velocity angle phi: the body turns to increase phi when tau < 0 (convention of the runner table)
            slope = (b - a) / (phis[1] - phis[0])
            if slope > 0:
                f = a / (a - b)
                z.append(float(np.degrees(phis[q] + f * (phis[1] - phis[0])) % 360))
    return z


print('X10 stable zero-torque directions (deg) and crossover speed')
for shape in SHAPES:
    d = load(shape)
    outer = [e for e in d['edges'] if e[4] == 'outer']
    P = sum(e[2] for e in outer); beta = d['C'] / (P * (4 / (3 * np.pi)) * ((1 + lam) / 2 + kt))
    row = {}
    phis, tc, _ = torques(d, beta, 0, 0)
    row['cubicStable'] = stable_zeros(phis, tc)
    for vn, vt in CANDS[:2]:
        _, _, tl = torques(d, beta, vn, vt)
        row[f'lin {vn},{vt}'] = {'stable': stable_zeros(phis, tl), 'crossoverSpeed': float(np.abs(tl).max() / np.abs(tc).max())}
    out[f'X10 {shape}'] = row
    print(f' {shape:14s} cubic {[round(x,1) for x in row["cubicStable"]]} | lin(0.02,0.2) {[round(x,1) for x in row["lin 0.02,0.2"]["stable"]]} '
          f'Vx={row["lin 0.02,0.2"]["crossoverSpeed"]:.3f} | lin(0.003,0.003) {[round(x,1) for x in row["lin 0.003,0.003"]["stable"]]} Vx={row["lin 0.003,0.003"]["crossoverSpeed"]:.4f}')

print('X11 water: towing speed at the force cap relative to cubic-only V_w (4.3: 0.34 m/s)')
Vw = 0.34
for vn, vt in CANDS:
    b = 1.155 * (vn + vt)
    V = (-b + np.sqrt(b * b + 4 * Vw * Vw)) / 2
    out[f'X11 {vn},{vt}'] = {'extraDragAtVw': b / Vw, 'towSpeed': V}
    print(f' ({vn},{vt}) linear/cubic at 0.34 m/s = {b/Vw*100:.1f}%  towing speed {V:.3f} m/s')
def cd_sphere(Re):
    return 24 / Re * (1 + 0.15 * Re ** 0.687) + 0.42 / (1 + 42500 * Re ** -1.16)


D, nu = 0.3, 1.5e-5
ref = cd_sphere(1.0 * D / nu)
Vs = np.geomspace(0.005, 0.05, 40); r = np.array([cd_sphere(V * D / nu) / ref for V in Vs])
cands = np.linspace(0.001, 0.05, 491)
Vc = float(cands[np.argmin([np.sum((np.log(1 + vc / Vs) - np.log(r)) ** 2) for vc in cands])])
curve = {V: cd_sphere(V * D / nu) / ref for V in (0.005, 0.01, 0.02, 0.05, 0.1, 0.3, 1.0, 3.0)}
out['Vc'] = {'fit': Vc, 'vnPlusVt': Vc / 1.155, 'curveRelativeTo1ms': curve}
print(f'Vc sphere-curve fit {Vc*1e3:.1f} mm/s -> v_n + v_t = {Vc/1.155*1e3:.2f} mm/s; Cd(V)/Cd(1 m/s): ' + ' '.join(f'{V}:{c:.3f}' for V, c in curve.items()))
json.dump(out, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'review_drag.json'), 'w'), indent=1, default=str)
