"""NC7-2026-09-26: interior mesh of a neck-chain asset (README section "方法", 网格缝合).

  * neck chain and body rows: the v3.2 row ladder (build_asset_v32.ladder_mesh, copied here): row k (pair NV-1-k, k) carries
    an odd number of interior points on the segment between its two outline vertices (weights (1-u, u), the same map at all
    times), the outermost 6 mm (standard state) from the outline, none on the knot rows 2..3; consecutive rows are zipped
    into triangles that each span one row gap. Change for the round top (renderFlip): at the last row gap the zipper
    advances the upper row first when both reach their end, so the pole triangle (81, 82, 83) with two boundary edges is
    replaced by two triangles with one boundary edge each.
  * free vertices (shapes whose rows end below the top, e.g. the heart lobes): the region above the last row is triangulated
    separately. Its boundary is the last row's ladder points (side B -> side A) and the free outline vertices; interior points
    on a triangular grid (spacing ~ the region's mean boundary edge in the standard state, >= 0.55 spacing and >= 6 mm from the
    boundary), Delaunay, triangles outside the region dropped, every boundary edge required present. The interior points
    carry mean-value weights of the region polygon (the last row's two outline vertices and the free vertices; the row segment
    is the polygon's closing edge, straight at every time because the row points are on it), so the body interior follows
    only the body. The two meshes share the last row's points: stitched, no T-junctions.
  * uv from the standard bounding box, boundaryDistance = distance to the standard outline over its maximum, plus the F8 ramp
    on the neck rows (build_asset_v32).
"""
import numpy as np
from scipy.spatial import Delaunay
from shapely.geometry import Point, Polygon

BOUNDARY_MARGIN = 0.006
LADDER_ASPECT = 2.0
KNOT_ROWS = 3
AXIS_RAMP = 0.004


def point_segment_distance(p, A, B):
    d = B - A
    t = np.clip((((p - A) * d).sum(1)) / np.maximum((d * d).sum(1), 1e-30), 0.0, 1.0)
    q = A + t[:, None] * d
    return np.sqrt(((q - p) ** 2).sum(1)).min()


def mvc(poly, x):
    """mean-value coordinates of x w.r.t. the closed polygon poly (m x 2), Floater's formula"""
    d = poly - x
    r = np.linalg.norm(d, axis=1)
    m = len(poly)
    tan_half = np.zeros(m)
    for i in range(m):
        j = (i + 1) % m
        cr = d[i, 0] * d[j, 1] - d[i, 1] * d[j, 0]
        dt = d[i] @ d[j]
        ang = np.arctan2(cr, dt)
        tan_half[i] = np.tan(ang / 2)
    w = np.array([(tan_half[i - 1] + tan_half[i]) / r[i] for i in range(m)])
    return w / w.sum()


def zipper(L, U, fL, fU, end_u_first=False):
    tris = []
    i = j = 0
    while i < len(L) - 1 or j < len(U) - 1:
        adv_l = j == len(U) - 1 or (i < len(L) - 1 and fL[i + 1] <= fU[j + 1])
        if end_u_first and i < len(L) - 1 and j < len(U) - 1 and fL[i + 1] >= 1 - 1e-12 and fU[j + 1] >= 1 - 1e-12:
            adv_l = False
        if adv_l:
            tris.append([L[i], L[i + 1], U[j]])
            i += 1
        else:
            tris.append([L[i], U[j + 1], U[j]])
            j += 1
    return tris


def ladder(D, N, nrow, last_row_points=False, top_fix=True, margin=BOUNDARY_MARGIN):
    """rows 2..nrow-2 (round: the top pair nrow-1 is the pole edge) or 2..nrow-1 (last_row_points: free vertices above).
    Returns (pts [(k, u)], weights, rowpts {k: ids}, tris, n_interior)"""
    n = len(D)
    k_all = np.arange(nrow)
    hD = 0.5 * (D[k_all, 1] + D[n - 1 - k_all, 1])
    wD = 0.5 * (D[k_all, 0] - D[n - 1 - k_all, 0])
    wN = 0.5 * (N[k_all, 0] - N[n - 1 - k_all, 0])
    gap = np.gradient(hD)
    pts, wts, rowpts = [], [], {}
    last = nrow - 1 if last_row_points else nrow - 2
    for k in range(2, last + 1):
        nk = int(max(0, round(2 * wD[k] / (LADDER_ASPECT * max(abs(gap[k]), 1e-4))) - 1))
        nk = 2 * (nk // 2) + 1
        if k <= KNOT_ROWS:
            nk = 0
        us = [j / (nk + 1) for j in range(1, nk + 1)]
        u1 = margin / max(2 * wN[k], 1e-9)
        if nk > 1 and u1 > us[0]:
            u1 = min(u1, 0.45)
            m_ = int(round((1 - 2 * u1) * (nk + 1)))
            m_ = max(0, 2 * (m_ // 2))
            nk = m_ + 1
            us = [0.5] if nk == 1 else [u1 + (1 - 2 * u1) * i / m_ for i in range(nk)]
        ids = [n - 1 - k]
        for j in range(1, nk + 1):
            u = us[j - 1]
            wts.append(dict(indices=[n - 1 - k, k], weights=[1.0 - u, u]))
            pts.append((k, u))
            ids.append(n + len(pts) - 1)
        ids.append(k)
        rowpts[k] = ids
    rowpts[1] = [n - 2, n - 1, 0, 1]
    if not last_row_points:
        rowpts[nrow - 1] = [n - nrow, nrow - 1]
    ni = len(pts)
    Wm = np.zeros((ni, n))
    for i, w in enumerate(wts):
        Wm[i, w['indices']] = w['weights']
    XD = np.vstack([D, Wm @ D])

    def frac(ids, X):
        x = X[ids, 0]
        return (x - x[0]) / max(x[-1] - x[0], 1e-12)
    tris = []
    for k in range(1, nrow - 1):
        if k + 1 not in rowpts:
            break
        L, U = rowpts[k], rowpts[k + 1]
        tris += zipper(L, U, frac(L, XD), frac(U, XD), end_u_first=(top_fix and not last_row_points and k == nrow - 2))
    return pts, wts, rowpts, tris


def top_region(N, row_ids_N, free, a_id, b_id, n_int0, margin=BOUNDARY_MARGIN, spacing=None):
    """triangulation of the region above the last row (module header). row_ids_N: positions (standard state) of the last row's
    ladder points from side B to side A (outline vertex b_id, interior points, outline vertex a_id) with their global ids;
    free: the free outline vertex ids from side A over the top to side B. Returns (interior points (standard state), weights,
    triangles in global ids)."""
    ids_row, P_row = row_ids_N
    poly_ids = [a_id] + list(free) + [b_id]
    polyV = N[poly_ids]                                     # the mvc polygon (closing edge b -> a is the row segment)
    bnd_ids = list(poly_ids) + list(ids_row[1:-1])          # A, free..., B, then the row's interior points from B to A
    bnd = np.vstack([polyV, P_row[1:-1]])
    poly = Polygon(bnd)
    el = np.linalg.norm(np.roll(bnd, -1, axis=0) - bnd, axis=1)
    h = spacing or float(np.median(el))
    mn, mx = bnd.min(0), bnd.max(0)
    cand = []
    ys = np.arange(mn[1] + 0.5 * h, mx[1], h * np.sqrt(3) / 2)
    for r, y in enumerate(ys):
        xs = np.arange(mn[0] + (0.5 * h if r % 2 else 0.0), mx[0], h)
        for x in xs:
            p = Point(x, y)
            if poly.contains(p) and poly.exterior.distance(p) >= max(0.55 * h, margin):
                cand.append((x, y))
    Pin = np.array(cand)
    nb = len(bnd)
    need = [(i, (i + 1) % nb) for i in range(nb)]

    def edges_of(tr):
        E = set()
        for t in tr:
            for e in range(3):
                E.add((min(t[e], t[(e + 1) % 3]), max(t[e], t[(e + 1) % 3])))
        return E
    for attempt in range(8):
        allP = np.vstack([bnd, Pin])
        tri = Delaunay(allP).simplices
        a = allP[tri]
        ar = 0.5 * ((a[:, 1, 0] - a[:, 0, 0]) * (a[:, 2, 1] - a[:, 0, 1]) - (a[:, 1, 1] - a[:, 0, 1]) * (a[:, 2, 0] - a[:, 0, 0]))
        tri[ar < 0] = tri[ar < 0][:, [0, 2, 1]]
        missing = [(i, j) for i, j in need if (min(i, j), max(i, j)) not in edges_of(tri)]
        if missing:
            tri = recover_edges(allP, tri, missing)       # on the full triangulation (flips may use outside triangles)
        cen = allP[tri].mean(1)
        tri = tri[np.array([poly.contains(Point(*c)) for c in cen])]
        missing = [(i, j) for i, j in need if (min(i, j), max(i, j)) not in edges_of(tri)]
        if not missing:
            break
        # drop the interior grid points inside the (enlarged) diametral circles of the missing boundary edges
        drop = np.zeros(len(Pin), bool)
        for i, j in missing:
            c = 0.5 * (bnd[i] + bnd[j])
            r = 0.6 * np.linalg.norm(bnd[i] - bnd[j]) + 0.5 * h
            drop |= np.linalg.norm(Pin - c, axis=1) < r
        if not drop.any():
            break
        Pin = Pin[~drop]
    if missing:
        raise ValueError('top region: boundary edges missing from the triangulation: %s' % missing[:8])
    gid = np.array(bnd_ids + [n_int0 + i for i in range(len(Pin))])
    wts = []
    for x in Pin:
        lam = mvc(polyV, x)
        wts.append(dict(indices=[int(i) for i in poly_ids], weights=[float(v) for v in lam]))
    return Pin, wts, gid[tri].tolist()


def _cross(o, a, b):
    return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])


def _seg_x(p1, p2, q1, q2):
    return (_cross(p1, p2, q1) * _cross(p1, p2, q2) < 0) and (_cross(q1, q2, p1) * _cross(q1, q2, p2) < 0)


def recover_edges(P, tri, edges, max_iter=2000):
    """constrained-edge recovery by Lawson flips (the triangulation stays counter-clockwise): for each missing edge (a, b),
    flip an edge crossing segment ab whose two triangles form a convex quad, until ab is an edge"""
    T = [list(map(int, t)) for t in tri]
    for a, b in edges:
        for _ in range(max_iter):
            if any(a in t and b in t for t in T):
                break
            done = False
            for ti, t in enumerate(T):
                for e in range(3):
                    u, v = t[e], t[(e + 1) % 3]
                    if a in (u, v) or b in (u, v) or not _seg_x(P[a], P[b], P[u], P[v]):
                        continue
                    w = t[(e + 2) % 3]
                    tj = next((j for j, s in enumerate(T) if j != ti and u in s and v in s), None)
                    if tj is None:
                        continue
                    x = [q for q in T[tj] if q not in (u, v)][0]
                    # convex quad u, x, v, w: the new diagonal w-x must cross u-v
                    if not _seg_x(P[w], P[x], P[u], P[v]):
                        continue
                    T[ti] = [w, u, x] if _cross(P[w], P[u], P[x]) > 0 else [w, x, u]
                    T[tj] = [w, x, v] if _cross(P[w], P[x], P[v]) > 0 else [w, v, x]
                    done = True
                    break
                if done:
                    break
            if not done:
                break
    return np.array(T, int)


def finalize(N, pts_all, wts, tris, nrow_ramp_rows, hD_rows, n):
    """uv, boundaryDistance (with the F8 ramp on the ladder points of rows <= 48). pts_all: standard-state interior points;
    nrow_ramp_rows: per interior point its row (or None for top-region points)"""
    mn, mx = N.min(0), N.max(0)
    XN = np.vstack([N, pts_all])
    uv = [dict(x=float((p[0] - mn[0]) / (mx[0] - mn[0])), y=float(1.0 - (p[1] - mn[1]) / (mx[1] - mn[1]))) for p in XN]
    Aseg, Bseg = N, np.roll(N, -1, axis=0)
    dist = np.zeros(n + len(pts_all))
    for i in range(len(pts_all)):
        dist[n + i] = point_segment_distance(pts_all[i], Aseg, Bseg)
    dist /= dist.max()
    for i, k in enumerate(nrow_ramp_rows):
        if k is not None and k <= 48:
            dist[n + i] += AXIS_RAMP * (hD_rows[k] - hD_rows[2]) / (hD_rows[48] - hD_rows[2])
    return dict(boundaryDistance=[float(v) for v in dist], interiorPoints=[dict(x=float(p[0]), y=float(p[1])) for p in pts_all],
                meanValueWeights=wts, triangles=[list(map(int, t)) for t in tris], uv=uv)


def check_orientation(D, N, interior):
    W = interior['meanValueWeights']
    n = len(N)
    Wm = np.zeros((len(W), n))
    for i, m in enumerate(W):
        Wm[i, m['indices']] = m['weights']
    T = np.array(interior['triangles'])
    out = {}
    for lab, X in (('D', D), ('N', N)):
        XX = np.vstack([X, Wm @ X])
        A, B, C = XX[T[:, 0]], XX[T[:, 1]], XX[T[:, 2]]
        ar = 0.5 * ((B - A)[:, 0] * (C - A)[:, 1] - (B - A)[:, 1] * (C - A)[:, 0])
        out[lab] = int((ar <= 0).sum())
    return out
