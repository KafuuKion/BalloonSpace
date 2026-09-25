import json, math
import numpy as np
from shapely.geometry import Polygon, LineString, Point

def load_outer(shape, path):
    d = json.load(open(path))
    pts = d['keyframes']['standard']
    loop = d['loops'][0]
    s, c = loop['start'], loop['count']
    P = [(pts[(s+i) % len(pts)]['x'], pts[(s+i) % len(pts)]['y']) for i in range(c)]
    return P

def width_profile(P):
    n = len(P)
    poly = Polygon(P)
    widths = []
    for i in range(n):
        prev = np.array(P[(i-1) % n]); nxt = np.array(P[(i+1) % n]); cur = np.array(P[i])
        tan = nxt - prev
        norm = np.linalg.norm(tan)
        if norm < 1e-12:
            widths.append(float('nan')); continue
        tan = tan / norm
        normal = np.array([-tan[1], tan[0]])
        # try both normal directions, take the ray that goes inside the polygon
        best = None
        for sgn in (1, -1):
            d = normal * sgn
            far = cur + d * 10.0  # far enough given shape scale ~0.5
            ray = LineString([tuple(cur), tuple(far)])
            inter = ray.intersection(poly.boundary)
            # collect candidate points other than the start
            cands = []
            if inter.is_empty:
                continue
            if inter.geom_type == 'Point':
                cands = [inter]
            elif inter.geom_type == 'MultiPoint':
                cands = list(inter.geoms)
            elif inter.geom_type in ('LineString','MultiLineString'):
                continue
            for p in cands:
                dist = Point(cur).distance(p)
                if dist > 1e-6:
                    if best is None or dist < best:
                        best = dist
        widths.append(best if best is not None else float('nan'))
    return widths

if __name__ == '__main__':
    import sys
    shape = sys.argv[1] if len(sys.argv) > 1 else 'notes'
    path = f'~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-round-neck-2026-09-25/Resources/meshes/{shape}.balloonmesh'
    P = load_outer(shape, path)
    w = width_profile(P)
    for i, wi in enumerate(w):
        print(i, round(P[i][0],4), round(P[i][1],4), round(wi,4) if wi==wi else None)
