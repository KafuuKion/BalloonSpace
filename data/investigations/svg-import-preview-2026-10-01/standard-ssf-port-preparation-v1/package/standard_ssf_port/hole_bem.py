"""Exterior Neumann hole flow for the SSF max endpoint (design doc section 0, second-round decision 3).

Velocity  v(x) = 0.5 (x - c) + grad phi(x)  in the material and outside the outer ring, where phi is harmonic in the
whole plane outside all holes. On the boundary of hole j (normal n pointing out of the hole, into the material)

    dphi/dn = (v_sim_j - 0.5 (x - c)) . n,    v_sim_j(x) = 0.5 (c_j - c) - (kappa_j / 2) (x - c_j),

i.e. the normal velocity of the hole edge is that of "translate with the body, contract about the hole's own area
centroid c_j at the rate that gives hole area A_j e^{-kappa_j s}". Since 0.5 (c_j - c) - 0.5 (x - c) = -0.5 (x - c_j),
the data is g = -(1 + kappa_j)/2 (x - c_j) . n, whose integral over hole j is -(1 + kappa_j) A_j: far away phi grows
like (sum_j flux_j) / (2 pi) log r, the same total flux as the round-1 uniform sink.

Discretisation: single-layer potential phi(x) = (1/2pi) sum_k sigma_k int_{panel k} log|x - y| ds, piecewise-constant
density on straight panels (every hole edge split into `sub` equal sub-panels), Galerkin projection of the second-kind
equation onto the same piecewise constants:
    sigma_i / 2 + sum_{k != i} K_ik sigma_k = g_i,   K_ik = (1/L_i) int_{panel i} (1/2pi) n_i . int_{panel k} (x - y)/|x - y|^2 ds_y ds_x.
The inner integral is the closed form of a straight segment (seg_gradint), so near-singular pairs (thin walls, the two
arms of a C, a hole close to the outer ring) carry no inner quadrature error; the outer integral uses `gauss`-point
Gauss-Legendre. The self term is exactly 0 on a straight panel (n_i . (x - y) = 0). Galerkin rather than midpoint
collocation because the panel-averaged equations sum to Gauss's law: the discrete flux of every hole equals int g up to
the outer quadrature of the log-singular adjacent-panel terms (1e-4 relative at 16 points on the treble hole; midpoint
collocation misses it by 1.4 %, first order in the panel length).

Boundary velocity of the hole vertices. The single-layer gradient has a logarithmic singularity at a polygon corner,
so it is not evaluated there. On the hole boundary the exact field satisfies v - v_sim = grad(phi + psi) with
psi = (1 + kappa_j)/4 |x - c_j|^2 and a zero normal component, so

    v(x_i) = v_sim_j(x_i) + tau_i t_i,   tau_i = d(phi + psi)/ds at x_i (3-point non-uniform stencil on the vertices),

with t_i the chord direction x_{i+1} - x_{i-1}; phi on the boundary is the (continuous, finite) single-layer value. The
normal part is the prescribed Neumann data, the tangential part is the surface gradient of the BEM potential. Inside a
hole (only the passive report grid goes there) the field is v_sim_j, which has the same normal component on the hole
edge, so the plane map is a homeomorphism that leaves every hole a similar copy of itself (tangential slip only).

No shape names, no per-shape constants.
"""
import math

import numpy as np

TWO_PI = 2.0 * math.pi


def sarea(Q):
    x, y = Q[:, 0], Q[:, 1]
    return 0.5 * np.sum(x * np.roll(y, -1) - np.roll(x, -1) * y)


def centroid(Q):
    x, y = Q[:, 0], Q[:, 1]
    xn, yn = np.roll(x, -1), np.roll(y, -1)
    cr = x * yn - xn * y
    a = 0.5 * cr.sum()
    return np.array([((x + xn) * cr).sum(), ((y + yn) * cr).sum()]) / (6.0 * a)


def seg_logint(X, A, B):
    """(N,E): int_0^L log|x - (A + t dhat)| dt (closed form z log r - z + |beta| atan(z/|beta|))."""
    d = B - A
    L = np.linalg.norm(d, axis=1)
    dh = d / L[:, None]
    R = X[:, None, :] - A[None, :, :]
    al = np.einsum('nek,ek->ne', R, dh)
    be = np.abs(dh[None, :, 0] * R[..., 1] - dh[None, :, 1] * R[..., 0])

    def F(t):
        z = t - al
        r2 = z * z + be * be
        with np.errstate(divide='ignore', invalid='ignore'):
            lg = np.where(r2 > 0, 0.5 * np.log(np.where(r2 > 0, r2, 1.0)), 0.0)
            at = np.where(be > 0, be * np.arctan2(z, np.where(be > 0, be, 1.0)), 0.0)
        return z * lg - z + at

    return F(L[None, :]) - F(np.zeros_like(L)[None, :])


def seg_gradint(X, A, B):
    """(N,E,2): int_0^L (x - y)/|x - y|^2 dt, y = A + t dhat (the gradient of seg_logint), closed form:
    dhat * [-1/2 log(z^2 + b^2)]_{z0}^{z1} + mhat * [atan(z/b)]_{z0}^{z1}, z = t - alpha, b = cross(dhat, x - A),
    mhat = dhat rotated +90 deg; the atan difference is taken as atan2(b (z1 - z0), b^2 + z0 z1) (exact, no branch cut
    for points off the segment)."""
    d = B - A
    L = np.linalg.norm(d, axis=1)
    dh = d / L[:, None]
    mh = np.stack([-dh[:, 1], dh[:, 0]], 1)
    R = X[:, None, :] - A[None, :, :]
    al = np.einsum('nek,ek->ne', R, dh)
    b = dh[None, :, 0] * R[..., 1] - dh[None, :, 1] * R[..., 0]
    z0 = -al
    z1 = L[None, :] - al
    r0 = z0 * z0 + b * b
    r1 = z1 * z1 + b * b
    with np.errstate(divide='ignore', invalid='ignore'):
        lg = -0.5 * (np.log(r1) - np.log(r0))
    th = np.arctan2(b * (z1 - z0), b * b + z0 * z1)
    return lg[..., None] * dh[None, :, :] + th[..., None] * mh[None, :, :]


class HoleSystem:
    """One BEM solve for the current hole polygons. holes: list of (m_j, 2) arrays (any orientation);
    kappa: per-hole contraction rate; c: the body similarity centre; sub: sub-panels per hole edge."""

    def __init__(self, holes, kappa, c, sub=1, gauss=16):
        self.holes = [np.asarray(H, float) for H in holes]
        self.kappa = [float(k) for k in kappa]
        self.c = np.asarray(c, float)
        self.sub = int(sub)
        A, B, n, g, owner = [], [], [], [], []
        self.cj = []
        for j, H in enumerate(self.holes):
            sg = 1.0 if sarea(H) > 0 else -1.0
            cj = centroid(H)
            self.cj.append(cj)
            H1 = np.roll(H, -1, 0)
            for q in range(self.sub):
                a = H + (H1 - H) * (q / self.sub)
                b = H + (H1 - H) * ((q + 1) / self.sub)
                A.append(a)
                B.append(b)
            d = H1 - H
            nn = np.stack([d[:, 1], -d[:, 0]], 1) * sg
            nn /= np.linalg.norm(nn, axis=1)[:, None]
            for q in range(self.sub):
                n.append(nn)
                owner.append(np.full(len(H), j))
        # panel order: for each hole, sub-panel q of every edge; reorder to edge-major for readability
        self.A = np.vstack(A)
        self.B = np.vstack(B)
        self.n = np.vstack(n)
        self.owner = np.concatenate(owner)
        self.mid = 0.5 * (self.A + self.B)
        kap = np.array([self.kappa[j] for j in self.owner])
        cjs = np.array([self.cj[j] for j in self.owner])
        self.g = -(1.0 + kap) / 2.0 * np.einsum('ij,ij->i', self.mid - cjs, self.n)
        xq, wq = np.polynomial.legendre.leggauss(int(gauss))
        xq, wq = 0.5 * (xq + 1.0), 0.5 * wq
        K = np.zeros((len(self.g), len(self.g)))
        for x_, w_ in zip(xq, wq):
            Xq = self.A + x_ * (self.B - self.A)
            Kq = np.einsum('ik,ijk->ij', self.n, seg_gradint(Xq, self.A, self.B)) / TWO_PI
            np.fill_diagonal(Kq, 0.0)                                    # flat self panel: n . (x - y) = 0
            K += w_ * Kq
        M = 0.5 * np.eye(len(self.g)) + K
        self.sigma = np.linalg.solve(M, self.g)
        self.K = K

    # ---------------------------------------------------------------- field
    def phi(self, X):
        return (seg_logint(X, self.A, self.B) @ self.sigma) / TWO_PI

    def grad_phi(self, X):
        return np.einsum('nek,e->nk', seg_gradint(X, self.A, self.B), self.sigma) / TWO_PI

    def v_sim(self, j, X):
        return 0.5 * (self.cj[j] - self.c) - 0.5 * self.kappa[j] * (X - self.cj[j])

    def hole_vertex_velocity(self, j):
        """Boundary velocity of the vertices of hole j: v_sim + tau t (see module docstring)."""
        H = self.holes[j]
        Psi = self.phi(H) + (1.0 + self.kappa[j]) / 4.0 * np.sum((H - self.cj[j]) ** 2, axis=1)
        Hp, Hm = np.roll(H, -1, 0), np.roll(H, 1, 0)
        h1 = np.linalg.norm(H - Hm, axis=1)
        h2 = np.linalg.norm(Hp - H, axis=1)
        Pp, Pm = np.roll(Psi, -1), np.roll(Psi, 1)
        tau = (h1 * h1 * Pp - h2 * h2 * Pm + (h2 * h2 - h1 * h1) * Psi) / (h1 * h2 * (h1 + h2))
        t = Hp - Hm
        t /= np.linalg.norm(t, axis=1)[:, None]
        return self.v_sim(j, H) + tau[:, None] * t, tau

    def inside_hole(self, X):
        """index of the hole containing each point, -1 outside all holes (even-odd rule)."""
        out = np.full(len(X), -1)
        for j, H in enumerate(self.holes):
            x, y = X[:, 0], X[:, 1]
            inside = np.zeros(len(X), bool)
            Hn = np.roll(H, -1, 0)
            for (ax_, ay_), (bx_, by_) in zip(H, Hn):
                cond = (ay_ > y) != (by_ > y)
                with np.errstate(divide='ignore', invalid='ignore'):
                    xi = ax_ + (y - ay_) / (by_ - ay_) * (bx_ - ax_)
                inside ^= cond & (x < xi)
            out[inside] = j
        return out

    def velocity_offboundary(self, X):
        """Field at points not on a hole boundary: body field outside holes, v_sim inside hole j."""
        V = 0.5 * (X - self.c) + self.grad_phi(X)
        ih = self.inside_hole(X)
        for j in range(len(self.holes)):
            m = ih == j
            if m.any():
                V[m] = self.v_sim(j, X[m])
        return V

    # ---------------------------------------------------------------- diagnostics
    def neumann_residual(self, npts=4):
        """Residual of the Neumann condition at `npts` Gauss points per panel:
        dphi/dn_+ = sigma_k/2 + (1/2pi) sum_{l != k} sigma_l n_k . int_l (x - y)/|x - y|^2 (self term 0 on a flat panel),
        relative to max|g|: max, and length-weighted RMS (the L2 norm the Galerkin error converges in; the max stays near
        the polygon corners, where the exact polygon density is singular). Also the per-hole flux error sum sigma L / int g - 1."""
        xq, wq = np.polynomial.legendre.leggauss(int(npts))
        xq, wq = 0.5 * (xq + 1.0), 0.5 * wq
        pts, own, ww = [], [], []
        kap = np.array([self.kappa[j] for j in self.owner])
        cjs = np.array([self.cj[j] for j in self.owner])
        Lp = np.linalg.norm(self.B - self.A, axis=1)
        for x_, w_ in zip(xq, wq):
            pts.append(self.A + x_ * (self.B - self.A))
            own.append(np.arange(len(self.A)))
            ww.append(w_ * Lp)
        P = np.vstack(pts)
        k = np.concatenate(own)
        W = np.concatenate(ww)
        Gm = seg_gradint(P, self.A, self.B)
        Kn = np.einsum('ik,ijk->ij', self.n[k], Gm) / TWO_PI
        Kn[np.arange(len(P)), k] = 0.0
        dn = 0.5 * self.sigma[k] + Kn @ self.sigma
        g = -(1.0 + kap[k]) / 2.0 * np.einsum('ij,ij->i', P - cjs[k], self.n[k])
        scale = max(float(np.max(np.abs(self.g))), 1e-300)
        r = dn - g
        flux = [float((self.sigma * Lp)[self.owner == j].sum() / ((self.g * Lp)[self.owner == j].sum()) - 1.0)
                for j in range(len(self.holes))]
        return dict(maxAbs=float(np.max(np.abs(r))), relMax=float(np.max(np.abs(r)) / scale),
                    relL2=float(np.sqrt(np.sum(W * r * r) / np.sum(W)) / scale), fluxRelErr=flux, panels=int(len(self.A)))


def similarity_residual(H0, H1):
    """Shape residual of polygon H1 against a similar copy of polygon H0 (report helper).
    vertexRms: Umeyama similarity fit vertex to vertex (includes tangential slip of the vertices).
    curveMax / curveRms: distance of every H1 vertex to the polygon s R H0 + t after an ICP refinement of the fit
    against closest points on that polygon (tangential slip removed). Both relative to sqrt(area(H1))."""
    def umeyama(P, Q):
        cp, cq = P.mean(0), Q.mean(0)
        a, b = P - cp, Q - cq
        U, S, Vt = np.linalg.svd(a.T @ b)
        D = np.diag([1, np.sign(np.linalg.det(Vt.T @ U.T))])
        R = Vt.T @ D @ U.T
        s = np.trace(np.diag(S) @ D) / np.sum(a * a)
        return s, R, cq - s * (R @ cp)

    def closest_on_poly(X, Q):
        A_, B_ = Q, np.roll(Q, -1, 0)
        AB = B_ - A_
        t = np.einsum('nek,ek->ne', X[:, None, :] - A_[None], AB) / np.maximum(np.einsum('ek,ek->e', AB, AB), 1e-300)
        t = np.clip(t, 0, 1)
        C = A_[None] + t[..., None] * AB[None]
        d = np.linalg.norm(X[:, None, :] - C, axis=2)
        i = np.argmin(d, axis=1)
        return C[np.arange(len(X)), i], d[np.arange(len(X)), i]

    size = math.sqrt(abs(sarea(H1)))
    s, R, t = umeyama(H0, H1)
    vr = np.linalg.norm((s * (R @ H0.T)).T + t - H1, axis=1)
    # ICP: fit H1 (source) -> closest points on the fitted polygon, accumulate
    s2, R2, t2 = s, R, t
    for _ in range(30):
        Q = (s2 * (R2 @ H0.T)).T + t2
        C, _ = closest_on_poly(H1, Q)
        # express C back on H0 then refit H0-parameter points -> H1
        Cb = (R2.T @ ((C - t2).T)).T / s2
        s2, R2, t2 = umeyama(Cb, H1)
    Q = (s2 * (R2 @ H0.T)).T + t2
    _, d = closest_on_poly(H1, Q)
    return dict(vertexRms=float(np.sqrt(np.mean(vr ** 2)) / size), vertexMax=float(vr.max() / size),
                curveRms=float(np.sqrt(np.mean(d ** 2)) / size), curveMax=float(d.max() / size),
                scale=float(s2), size=size)
