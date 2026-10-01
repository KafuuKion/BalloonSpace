def rows(nv, nrow, k):
    return [k, nv - 1 - k]

def set_max(a, X):
    a['keyframes']['max'] = NA.pts(X)

def c_no_headroom(a, ctx):
    X = NA.kf(a, 'max')
    kn = 0.5 * (X[1] + X[ctx['n'] - 2])
    set_max(a, kn + (X - kn) / NA.MAX_SCALE)

def c_delta_v3(a, ctx):
    a['maxNeckDisplacement'] = ctx['v3delta']

def c_closing_v3(a, ctx):
    X = ctx['v3max']
    kn = 0.5 * (X[1] + X[ctx['n'] - 2])
    set_max(a, kn + NA.MAX_SCALE * (X - kn))

def dome_full(ctx, **kw):
    n = ctx['n']
    X, _ = CN.dome(dict(deflated=ctx['D'][:n], max=ctx['v3max'][:n]), nrow=ctx['nrow'], **kw)
    kn = 0.5 * (X[1] + X[n - 2])
    return np.vstack([X, kn + NA.MAX_SCALE * (ctx['v3max'][n:] - kn)])

def c_funnel(a, ctx):
    set_max(a, dome_full(ctx, theta0=45.0, q=1.0, k_e=19, W_rule='top'))

def c_kink(a, ctx):
    X = NA.kf(a, 'max')
    nv = ctx['n']
    for i, sg in ((10, 1), (nv - 11, -1)):
        X[i, 0] += sg * 0.0015
    set_max(a, X)

def c_knot_scale(a, ctx):
    X = NA.kf(a, 'max')
    nv = ctx['n']
    ids = [nv - 2, nv - 1, 0, 1]
    kn = 0.5 * (X[1] + X[nv - 2])
    X[ids] = kn + 1.01 * (X[ids] - kn)
    set_max(a, X)

def c_thin_tube(a, ctx):
    X = NA.kf(a, 'max')
    nv = ctx['n']
    kn = 0.5 * (X[1] + X[nv - 2])
    for k in range(17, 25):
        for i in rows(nv, ctx['nrow'], k):
            X[i, 0] = kn[0] + 0.85 * (X[i, 0] - kn[0])
    set_max(a, X)

def c_gathered(a, ctx):
    set_max(a, dome_full(ctx, theta0=80.0, q=0.9, k_e=18, W_rule='top'))

def c_top_ear(a, ctx):
    D, N = NA.kf(a, 'deflated'), NA.kf(a, 'standard')
    pts, wts, rowpts, tris = MESH.ladder(D, N, ctx['nrow'], top_fix=False)
    a['interior']['triangles'] = tris

def c_tube_dip(a, ctx):
    X = NA.kf(a, 'max')
    nv = ctx['n']
    kn = 0.5 * (X[1] + X[nv - 2])
    for i in rows(nv, ctx['nrow'], 21):
        X[i, 0] = kn[0] + 0.99 * (X[i, 0] - kn[0])
    set_max(a, X)
