"""Addendum A review (X3, X4, X5, X9): orientation hold (OH) checks on the reference meshes.
X3  rigid-body estimate of the grab OH: the body (M, I_p about the mass centroid) is held at the top outer vertex by the
    P3-B grab (k = 676 M, c = 46.8 M, F = F_d = max(2 N, M g), relative damping) and by the OH about the centroid; the
    cursor starts from rest along +x at V (a step, or a linear ramp to V over T_r), no drag, zero gravity; then the static
    side-grab hang under the effective weight. Coefficients: A = the addendum as committed (k_th = 676 I_p, c_th = 46.8 I_p,
    tau = F l_p); B = revised (I_a = I_p + M l_a^2, k_th = 676 I_a, c_th = 46.8 I_a, tau = tau_d = F max(l_p, l_a)).
    RK4 with dt = 1e-4 s in continuous time (the implicit-Euler solver adds a little numerical damping).
X4  |grad theta(x1) . dx - u| / |u| for a rigid rotation of a configuration with 1 mm noise, and with 10 um in-step noise, at omega = 1 and 26 rad/s (h = 1/240 s).
X5  full OH Hessian E'' g g^T + E' grad^2 theta against central differences of the analytic gradient; the dropped
    Gauss-Newton part (spring H' rho'' g g^T + E' grad^2 theta, and damping D' grad^2 theta) measured exactly in the mass
    metric (it lives in the two-dimensional range of J^T), against the bound (5/2) tau h^2 I_p / |z|^2.
X9  cosine between the OH force field grad theta and the current rigid-rotation field in the metric M^-1 equals kappa."""
import numpy as np, json, os
from mesh import load
rng = np.random.default_rng(11)
g0 = 9.80665
h = 1.0 / 240.0
out = {}
from mesh import MASS


def huber_force(d, k, F):
    n = np.linalg.norm(d)
    return k * d if k * n <= F else F * d / n


def oh_torque(delta, omega, kth, cth, tau, taud):
    rc = tau / kth
    rho = 2 * abs(np.sin(delta / 2))
    if rho <= rc: ts = -kth * np.sin(delta)
    else: ts = -tau * np.cos(delta / 2) * np.sign(delta)
    td = -cth * omega
    if abs(td) > taud: td = taud * np.sign(td)
    return ts + td


def simulate(M, I, ra, coef, V, Tr, T=1.5, weight=0.0, dt=1e-4):
    k, c, F = 676 * M, 46.8 * M, max(2.0, M * g0)
    kth, cth, tau, taud = coef
    s = np.zeros(6)  # cx, cy, th, vx, vy, w

    def cursor(t):
        if Tr <= 0: return np.array([V * t, 0.0]) + ra, np.array([V, 0.0])
        if t < Tr: return np.array([0.5 * V * t * t / Tr, 0.0]) + ra, np.array([V * t / Tr, 0.0])
        return np.array([0.5 * V * Tr + V * (t - Tr), 0.0]) + ra, np.array([V, 0.0])

    def deriv(t, s):
        th = s[2]; R = np.array([[np.cos(th), -np.sin(th)], [np.sin(th), np.cos(th)]])
        r = R @ ra; a = s[:2] + r; w = s[5]
        adot = s[3:5] + w * np.array([-r[1], r[0]])
        gpos, gvel = cursor(t)
        Fs = huber_force(gpos - a, k, F)
        Fd = -c * (adot - gvel)
        n = np.linalg.norm(Fd)
        if n > F: Fd *= F / n
        Fh = Fs + Fd
        Ft = Fh + np.array([0.0, -weight])
        tq = r[0] * Fh[1] - r[1] * Fh[0]  # the weight acts at the centroid
        tq += oh_torque(th, w, kth, cth, tau, taud) if kth > 0 else 0.0
        return np.array([s[3], s[4], w, Ft[0] / M, Ft[1] / M, tq / I])

    t = 0.0; ths = []; ts = []
    for _ in range(int(T / dt)):
        k1 = deriv(t, s); k2 = deriv(t + dt / 2, s + dt / 2 * k1); k3 = deriv(t + dt / 2, s + dt / 2 * k2); k4 = deriv(t + dt, s + dt * k3)
        s = s + dt / 6 * (k1 + 2 * k2 + 2 * k3 + k4); t += dt
        ths.append(s[2]); ts.append(t)
    ths = np.degrees(np.array(ths)); ts = np.array(ts)
    return ths, ts


print('X3 grab OH, rigid estimate: max |theta| (deg) during a start from rest along +x, zero gravity')
for shape in ['round', 'notes', 'bunny', 'donut']:
    D = load(shape); X = D['X']; m = D['m']; M = m.sum()
    c0 = (m[:, None] * X).sum(0) / M; r0 = X - c0; Ip = np.sum(m * (r0 ** 2).sum(1))
    outer = [e[0] for e in D['edges'] if e[4] == 'outer']
    top = max(outer, key=lambda i: X[i][1]); ra = X[top] - c0
    la = np.linalg.norm(ra); lp = np.sqrt(Ip / M); F = max(2.0, M * g0)
    Ia = Ip + M * la * la
    A = (676 * Ip, 46.8 * Ip, F * lp, F * lp)
    B = (676 * Ia, 46.8 * Ia, F * max(lp, la), F * max(lp, la))
    ratio = json.load(open(MASS + f'{shape}-standard-mass.json'))['weight_to_inertia_ratio']
    row = {'M': M, 'Ip': Ip, 'l_p': lp, 'l_a': la, 'la_over_lp': la / lp, 'I_a_over_I_p': Ia / Ip,
           'tauA': A[2], 'tauB': B[2], 'handTorqueCapSpring': F * la, 'handTorqueCapSpringDamping': 2 * F * la}
    line = f' {shape:6s} l_a={la*1e3:.1f}mm l_p={lp*1e3:.1f}mm l_a/l_p={la/lp:.2f} tau_A={A[2]:.3f} F*l_a={F*la:.3f} (F+F_d) l_a={2*F*la:.3f} I_a/I_p={Ia/Ip:.2f} |'
    for label, coef in (('A', A), ('B', B)):
        for Tr in (0.0, 0.25):
            for V in (0.3, 1.0, 3.0):
                th, ts = simulate(M, Ip, ra, coef, V, Tr)
                late = th[ts >= Tr + 0.25]
                row[f'{label} Tr={Tr} V={V}'] = {'max': float(np.abs(th).max()), 'maxAfterRamp+0.25s': float(np.abs(late).max())}
                line += f' {label}{"s" if Tr == 0 else "r"}{V}:{np.abs(th).max():.2f}/{np.abs(late).max():.2f}'
    out[f'X3 {shape}'] = row
    print(line)
print('   (As/Ar: A with a step / a 0.25 s ramp; value pairs are max over the run / max from 0.25 s after the ramp end)')

# Side grab hang: anchor at the rightmost outer vertex, weight pulls the centroid down: static offset
print('X3 side grab static hang (cursor fixed), final |theta| (deg)')
for shape in ['round', 'notes']:
    D = load(shape); X = D['X']; m = D['m']; M = m.sum()
    c0 = (m[:, None] * X).sum(0) / M; r0 = X - c0; Ip = np.sum(m * (r0 ** 2).sum(1))
    outer = [e[0] for e in D['edges'] if e[4] == 'outer']
    side = max(outer, key=lambda i: X[i][0]); ra = X[side] - c0
    la = np.linalg.norm(ra); lp = np.sqrt(Ip / M); F = max(2.0, M * g0); Ia = Ip + M * la * la
    ratio = json.load(open(MASS + f'{shape}-standard-mass.json'))['weight_to_inertia_ratio']
    res = {}
    for label, coef in (('A', (676 * Ip, 46.8 * Ip, F * lp, F * lp)), ('B', (676 * Ia, 46.8 * Ia, F * max(lp, la), F * max(lp, la)))):
        th, ts = simulate(M, Ip, ra, coef, 0.0, 0.0, T=3.0, weight=M * ratio * g0)
        res[label] = float(abs(th[-1]))
    out[f'X3 side {shape}'] = res
    print(f' {shape:6s} A {res["A"]:.3f} deg  B {res["B"]:.3f} deg  (static estimate W l_a / k_th: A {np.degrees(M*ratio*g0*abs(ra[0])/(676*Ip)):.3f}, B {np.degrees(M*ratio*g0*abs(ra[0])/(676*Ia)):.3f})')


def parts(X, m, r0):
    C = np.sum(m * np.einsum('ij,ij->i', r0, X)); S = np.sum(m * (r0[:, 0] * X[:, 1] - r0[:, 1] * X[:, 0]))
    return C, S


def grad_theta(X, m, r0):
    C, S = parts(X, m, r0); q = C * C + S * S
    perp = np.stack([-r0[:, 1], r0[:, 0]], 1)
    return m[:, None] * (C * perp - S * r0) / q


print('X4 |grad theta(x1).dx - u|/|u|: rigid step of a noisy configuration, and the same step plus 10 um in-step deformation')
for shape in ['round', 'donut', 'bunny']:
    D = load(shape); X0 = D['X']; m = D['m']; M = m.sum(); c0 = (m[:, None] * X0).sum(0) / M; r0 = X0 - c0
    res = {}
    for w in (1.0, 26.0):
        for noise in (0.0, 1e-5):
            worst = 0.0
            for _ in range(20):
                x0 = r0 + 0.001 * rng.standard_normal(r0.shape)
                a = w * h; R = np.array([[np.cos(a), -np.sin(a)], [np.sin(a), np.cos(a)]])
                x1 = x0 @ R.T + noise * rng.standard_normal(r0.shape)
                C0, S0 = parts(x0, m, r0); C1, S1 = parts(x1, m, r0)
                u = np.arctan2(S1 * C0 - C1 * S0, C1 * C0 + S1 * S0)
                lin = np.sum(grad_theta(x1, m, r0) * (x1 - x0))
                worst = max(worst, abs(lin - u) / abs(u))
            res[f'{w},{noise}'] = worst
    out[f'X4 {shape}'] = res
    print(f' {shape:6s} omega=1: {res["1.0,0.0"]:.2e} / {res["1.0,1e-05"]:.2e}  omega=26: {res["26.0,0.0"]:.2e} / {res["26.0,1e-05"]:.2e}  (pure rigid (a - sin a)/a: {(1/240)**2/6:.2e}, {(26/240)**2/6:.2e})')

print('X5 OH Hessian: FD check and dropped Gauss-Newton part in the mass metric, relative to M/h^2')
for shape in ['round', 'notes', 'bunny', 'donut']:
    D = load(shape); X0 = D['X']; m = D['m']; M = m.sum(); c0 = (m[:, None] * X0).sum(0) / M; r0 = X0 - c0
    Ip = np.sum(m * (r0 ** 2).sum(1)); lp = np.sqrt(Ip / M); F = max(2.0, M * g0)
    kth = 676 * Ip; tau = F * lp; rc = tau / kth
    fd_worst = 0.0; spring_ratio = 0.0; spring_rel = 0.0; both_rel = 0.0; both_ratio = 0.0
    for trial in range(20):
        a = rng.uniform(-np.pi, np.pi); R = np.array([[np.cos(a), -np.sin(a)], [np.sin(a), np.cos(a)]])
        X = r0 @ R.T * (1 + 0.1 * rng.standard_normal()) + rng.standard_normal(2) + 0.01 * rng.standard_normal(r0.shape)
        C, S = parts(X, m, r0); q = C * C + S * S; z = np.sqrt(q)
        th = np.arctan2(S, C)
        for delta_target in (0.5 * rc, 0.99 * rc, 2.0 * rc if 2 * rc < 2 else 1.9):
            # choose theta_g so that rho = delta_target (chord)
            dl = 2 * np.arcsin(min(delta_target / 2, 1.0)) * rng.choice([-1, 1])
            tg = th - dl
            rho = 2 * abs(np.sin(dl / 2))
            Hp = kth * rho if rho <= rc else tau
            Hpp = kth if rho <= rc else 0.0
            Ep = Hp * np.cos(dl / 2) * np.sign(dl)
            Epp = Hpp * np.cos(dl / 2) ** 2 - Hp * rho / 4
            gv = np.array([-S / q, C / q])
            Harg = np.array([[2 * C * S, S * S - C * C], [S * S - C * C, -2 * C * S]]) / q ** 2
            # FD of the analytic gradient on 12 random coordinates
            if trial < 5:
                J = np.zeros((2, X.size))
                J[0, 0::2] = m * r0[:, 0]; J[0, 1::2] = m * r0[:, 1]
                J[1, 0::2] = -m * r0[:, 1]; J[1, 1::2] = m * r0[:, 0]
                full = J.T @ (Epp * np.outer(gv, gv) + Ep * Harg) @ J

                def grad(Y):
                    Cy, Sy = parts(Y, m, r0); thy = np.arctan2(Sy, Cy); dy = np.arctan2(np.sin(thy - tg), np.cos(thy - tg))
                    ry = 2 * abs(np.sin(dy / 2)); Hy = kth * ry if ry <= rc else tau
                    return (Hy * np.cos(dy / 2) * np.sign(dy) * grad_theta(Y, m, r0)).ravel()
                eps = 1e-7
                for _ in range(12):
                    col = rng.integers(X.size)
                    Yp = X.copy().ravel(); Yp[col] += eps; Ym = X.copy().ravel(); Ym[col] -= eps
                    fdc = (grad(Yp.reshape(X.shape)) - grad(Ym.reshape(X.shape))) / (2 * eps)
                    fd_worst = max(fd_worst, np.abs(fdc - full[:, col]).max() / (np.abs(full).max()))
            Aspring = Hp * (-rho / 4) * np.outer(gv, gv) + Ep * Harg
            nspring = Ip * np.abs(np.linalg.eigvalsh(Aspring)).max() * h * h
            bound32 = 1.5 * tau * h * h * Ip / q
            spring_ratio = max(spring_ratio, nspring / bound32); spring_rel = max(spring_rel, nspring)
            for sd in (1, -1):
                Aboth = Aspring + sd * tau * Harg
                nb = Ip * np.abs(np.linalg.eigvalsh(Aboth)).max() * h * h
                both_rel = max(both_rel, nb); both_ratio = max(both_ratio, nb / (2.5 * tau * h * h * Ip / q))
    atIp = tau * h * h / Ip
    out[f'X5 {shape}'] = {'fdRelErr': fd_worst, 'springDroppedOver32Bound': spring_ratio, 'springDroppedRel': spring_rel,
                          'springDampingDroppedRel': both_rel, 'springDampingOver52Bound': both_ratio,
                          'tau h^2/I_p': atIp, '5/2 bound at |z|=I_p': 2.5 * atIp}
    print(f' {shape:6s} FD rel err {fd_worst:.1e}; spring dropped max {spring_rel*100:.2f}% of M/h^2 ({spring_ratio:.2f} of the 3/2 bound); '
          f'spring+saturated damping {both_rel*100:.2f}% ({both_ratio:.2f} of the 5/2 bound); tau h^2/I_p = {atIp:.3e}, 5/2 bound at |z|=I_p {2.5*atIp*100:.2f}%')

print('X9 cosine of grad theta with the current rigid field in the metric M^-1, against kappa')
D = load('notes'); X0 = D['X']; m = D['m']; M = m.sum(); c0 = (m[:, None] * X0).sum(0) / M; r0 = X0 - c0
Ip = np.sum(m * (r0 ** 2).sum(1))
worst = 0.0; rows = []
for amp in (0.05, 0.2, 0.5, 1.0):
    A = np.array([[1 + amp, 0.3 * amp], [0.0, 1 / (1 + amp)]])
    X = r0 @ A.T + 0.005 * amp * rng.standard_normal(r0.shape)
    c = (m[:, None] * X).sum(0) / M; r = X - c; I = np.sum(m * (r ** 2).sum(1))
    C, S = parts(X, m, r0); z = np.hypot(C, S); kappa = z / np.sqrt(Ip * I)
    gth = grad_theta(X, m, r0); rig = m[:, None] * np.stack([-r[:, 1], r[:, 0]], 1)
    ip = lambda u, v: np.sum(u * v / m[:, None])
    cos = ip(gth, rig) / np.sqrt(ip(gth, gth) * ip(rig, rig))
    worst = max(worst, abs(cos - kappa)); rows.append((amp, kappa, cos, np.sqrt(max(0, 1 - kappa ** 2))))
    print(f' shear/stretch amplitude {amp}: kappa={kappa:.4f} cosine={cos:.4f} non-rigid share sqrt(1-kappa^2)={np.sqrt(max(0,1-kappa**2)):.3f}')
out['X9'] = {'maxAbsCosMinusKappa': worst, 'rows': rows}
print(f' max |cos - kappa| = {worst:.1e}')
json.dump(out, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'review_oh.json'), 'w'), indent=1, default=float)
