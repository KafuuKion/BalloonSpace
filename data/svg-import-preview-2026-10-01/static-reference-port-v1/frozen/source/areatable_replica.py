# Python replica of Sources/BalloonMeshKit/KeyframeGenerator.swift AreaTableBuilder (lines 396-431 at main 64c6e0c; blend 397-404, build 409-430)
# and BalloonCore PolygonMath.signedArea(of:indices:) (Sources/BalloonCore/GeometryExtras.swift:43-53).
# Purpose: check offline whether the Swift builder would throw on a candidate tri-state. It does NOT replace
# the Swift implementation; any asset promoted out of this evidence directory must be rebuilt by Swift balloonc.
# Sample count 65 = AreaTable.sampleCount (Sources/BalloonCore/MeshAsset.swift:150).
SAMPLE_COUNT = 65
CHAMBER_TOL = 2e-3   # KeyframeGenerator.swift:409 default tolerance
THROAT_TOL = 0.1     # KeyframeGenerator.swift:409 default throatTolerance


def blend(D, N, M, s):
    """KeyframeGenerator.swift:397-404: s<=0 lerp deflated->standard with t=s+1, else standard->max with t=s."""
    s = min(max(s, -1.0), 1.0)
    if s <= 0:
        t = s + 1.0
        return [(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t) for a, b in zip(D, N)]
    return [(a[0] + (b[0] - a[0]) * s, a[1] + (b[1] - a[1]) * s) for a, b in zip(N, M)]


def signed_area(P, ids):
    """GeometryExtras.swift:43-53, same summation order."""
    n = len(ids)
    if n < 3:
        return 0.0
    a = 0.0
    for k in range(n):
        p = P[ids[k]]
        q = P[ids[(k + 1) % n]]
        a += p[0] * q[1] - q[0] * p[1]
    return 0.5 * a


def build(chambers, throats, D, N, M):
    """chambers/throats: lists of (name, vertexIDs) in asset order (KeyframeGenerator.swift:411: chambers then throats).
    D,N,M: lists of (x,y). Returns (tables, error). error is None or dict(region, index) mirroring
    MeshKitError.areaTableNotMonotonic(region:index:) (KeyframeGenerator.swift:422-424)."""
    regions = [(n, ids, CHAMBER_TOL) for n, ids in chambers] + [(n, ids, THROAT_TOL) for n, ids in throats]
    blends = []
    for k in range(SAMPLE_COUNT):
        s = -1.0 + 2.0 * float(k) / float(SAMPLE_COUNT - 1)
        blends.append(blend(D, N, M, s))
    tables = []
    for name, ids, tol in regions:
        values = [signed_area(blends[k], ids) for k in range(SAMPLE_COUNT)]
        scale = max(abs(signed_area(N, ids)), 1e-9)
        worst = 0.0
        for k in range(1, SAMPLE_COUNT):
            if values[k] < values[k - 1]:
                drop = values[k - 1] - values[k]
                worst = max(worst, drop / scale)
                if drop > tol * scale:
                    return None, dict(region=name, index=k, relDrop=drop / scale, tol=tol)
                values[k] = values[k - 1]
        tables.append(dict(regionName=name, values=values, worstRelDrop=worst))
    return tables, None
