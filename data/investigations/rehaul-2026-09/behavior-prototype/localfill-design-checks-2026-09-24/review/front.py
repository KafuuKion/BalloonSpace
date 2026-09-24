# Front-model local fill allocation demo (design check only, not product code).
# One shared cavity per balloon; per-region area alpha_k is the history state.
# Per step: strictly convex separable problem with one equality constraint
#   min sum_k W_k(a_k) + c+_k (a_k-a0_k)^+ + c-_k (a0_k-a_k)^+ + (a_k-a0_k)^2/(2 mu h)
#   s.t. sum a_k = A_tot(n1)
# solved by bisection on the multiplier Lambda (cavity pressure), each region's
# response a_k(Lambda) is monotone. c+_k = kappa*D_k(s) (front premium),
# c-_k = tau0 during inflation; mirrored for venting.
import numpy as np, sys, json
c1, c2, lm, mexp = 0.18, 0.018, 40.64/7, 4.0
ls = 30.48/7
def T(l):
    x = np.clip((l*l-1)/(lm*lm-1), 0, 0.999); H = 1/(1-x**mexp)
    return np.where(l <= 1, 0.0, 2*(c1+c2*l*l)*(1-l**-6)*H)
PSTD = float(T(np.array(ls))/ls)
LPK = 1.4749
def chi(l):  # narrow-part barrier weight: 1 below peak, smooth to 0 at lambda_std
    t = np.clip((l-LPK)/(ls-LPK), 0, 1)
    return 1 - t*t*(3-2*t)

class Shape:
    def __init__(s, names, Astd, width, cent, edges, eta=0.0, gamma=2.0):
        s.names = names; s.A = np.array(Astd, float); s.w = np.array(width, float)
        s.c = np.array(cent, float); s.edges = edges; s.K = len(names)
        s.wref = s.w.max(); s.eta = eta; s.gamma = gamma
        s.Adef = s.A/ls**2; s.Amax = s.A*(0.985*lm/ls)**2
        s.gain = 1 + eta*(1 - s.w/s.wref); s.Rc = 0.0; s.neckLen = 1.0; s.fade = False; s.fadeLo = 0.40
    def lam(s, a): return ls*np.sqrt(np.maximum(a, 1e-12)/s.A)
    def P(s, a):   # normalized region pressure law (P_std = 1)
        l = s.lam(a); return T(l)/l/PSTD*(1+(s.gain-1)*chi(l))
    def dist(s, src, a, Rc=None):
        # src = (region j, point). Resistance-weighted internal distance from the injection
        # point. Region traversal resistance r_i = (wref/w_i(lam))^gamma * rho(lam_i), where
        # rho is large for a still-flat (deflated) region and ->1 once past the peak (open).
        Rc = s.Rc if Rc is None else Rc
        l = s.lam(a); wcur = s.w*l/ls
        t = np.clip((l-1)/(LPK-1), 0, 1); rho = 1 + Rc*(1 - t*t*(3-2*t))
        r = (s.wref/wcur)**s.gamma*rho
        K = s.K; G = np.full((K, K), np.inf); np.fill_diagonal(G, 0)
        for (i, j, we) in s.edges:
            L = np.linalg.norm(s.c[i]-s.c[j])
            wn = we*min(l[i], l[j])/ls
            cost = 0.5*L*(r[i]+r[j]) + s.neckLen*(s.wref/wn)**s.gamma*max(rho[i], rho[j])
            G[i, j] = G[j, i] = cost
        for k in range(K):
            G = np.minimum(G, G[:, k:k+1]+G[k:k+1, :])
        j, p = src
        return np.linalg.norm(s.c[j]-np.array(p))*r[j] + G[j]

def respond(sh, Lam, a0, cp, cm, mh):
    # vectorized over Lam (M,) x regions (K,), monotone bisection on alpha
    M = Lam.shape[0]
    P0 = sh.P(a0)
    lo = np.broadcast_to(sh.Adef*0.999, (M, sh.K)).copy(); hi = np.broadcast_to(sh.Amax, (M, sh.K)).copy()
    L = Lam[:, None]
    up = L > P0+cp; dn = L < P0-cm
    tgt = np.where(up, L-cp, np.where(dn, L+cm, 0))
    lo2 = np.where(up, a0, lo); hi2 = np.where(dn, a0, hi)
    for _ in range(46):
        mid = 0.5*(lo2+hi2)
        f = sh.P(mid)+(mid-a0)/mh - tgt
        lo2 = np.where(f < 0, mid, lo2); hi2 = np.where(f >= 0, mid, hi2)
    a = 0.5*(lo2+hi2)
    return np.where(up | dn, a, a0)

def step(sh, a0, Atot, cp, cm, mh):
    lo, hi = -5.0, 40.0
    for _ in range(4):
        Ls = np.linspace(lo, hi, 33)
        tot = respond(sh, Ls, a0, cp, cm, mh).sum(axis=1)
        i = np.searchsorted(tot, Atot)
        i = min(max(i, 1), 32); lo, hi = Ls[i-1], Ls[i]
    Lf = np.array([0.5*(lo+hi)])
    a = respond(sh, Lf, a0, cp, cm, mh)[0]
    # exact constraint by tiny uniform correction (monotone, continuous)
    a = a + (Atot-a.sum())*sh.A/sh.A.sum()
    return a, Lf[0]

def mh_for(sh, h):
    # mobility so that each region's 1D problem stays strictly convex for h<=h
    aa = np.linspace(sh.Adef*1.0001, sh.Amax*0.999, 4000)
    dP = np.diff(sh.P(aa), axis=0)/np.diff(aa, axis=0)
    neg = max(1e-9, float(-dP.min()))
    return 0.9/neg  # = mu*h ; mu = this/h

def run(sh, src, schedule, Pi, tau0=0.002, h=1/240, log_every=24, vent_src=None, a_init=None, hook=None):
    a = sh.Adef.copy() if a_init is None else a_init.copy()
    mh = mh_for(sh, h)
    rows = []
    for it, (Atot, mode) in enumerate(schedule):
        lg = ls*np.sqrt(Atot/sh.A.sum()); Fg = 0.5*(lg-1)/(ls-1) if lg <= ls else 0.5
        tt = np.clip((Fg-sh.fadeLo)/(0.5-sh.fadeLo), 0, 1); PiE = Pi*(1-tt*tt*(3-2*tt)) if sh.fade else Pi
        if mode == 'in':
            D = sh.dist(src, a); cp = PiE*D/(D+sh.Dhalf) + tau0; cm = np.full(sh.K, tau0)
        elif mode == 'out':
            D = sh.dist(vent_src, a); cm = Pi*D/(D+sh.Dhalf); cp = np.full(sh.K, tau0)
        else:
            cp = cm = np.full(sh.K, tau0)
        a, Lam = step(sh, a, Atot, cp, cm, mh)
        if hook: hook(it, a)
        if it % log_every == 0 or it == len(schedule)-1:
            rows.append((it*h, Atot/sh.A.sum(), Lam, sh.lam(a).copy()))
    return rows, a

def fillnorm(sh, a):  # normalized local fill: 0 deflated, 0.5 standard, 1 limit (area-based lambda interp)
    l = sh.lam(a); lmax = 0.985*lm
    return np.where(l <= ls, 0.5*(l-1)/(ls-1), 0.5+0.5*(l-ls)/(lmax-ls))

def show(title, sh, rows, stride=1):
    print("\n==", title)
    print("  t(s)  Atot/Astd  Lam/Pstd | " + " ".join(f"{n:>6}" for n in sh.names) + "   (local fill f_k)")
    for r in rows[::stride]:
        t, A, L, l = r
        a = sh.A*(l/ls)**2
        print(f"{t:6.2f} {A:9.3f} {L:9.3f} | " + " ".join(f"{x:6.3f}" for x in fillnorm(sh, a)))
