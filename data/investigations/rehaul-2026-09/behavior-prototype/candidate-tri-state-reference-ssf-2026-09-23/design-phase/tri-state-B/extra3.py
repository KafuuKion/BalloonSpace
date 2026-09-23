import numpy as np, json, assets
out={}
for sh in ['treble','bunny']:
    base=np.load(sh+'_base.npz')
    for tag,kw in [('steps10',dict(steps=10)),('steps40',dict(steps=40)),('repeat20',dict(steps=20))]+([('rho0.6',dict(rho=0.6)),('rho0.9',dict(rho=0.9)),('rho0.4',dict(rho=0.4))] if sh=='treble' else []):
        r=assets.run(sh,verbose=False,**kw); z=np.load(sh+'_new.npz')
        n=r['new']
        out[sh+'_'+tag]=dict(dD_mm=float(np.abs(z['D']-base['D']).max()*1000),dM_mm=float(np.abs(z['M']-base['M']).max()*1000),
            bitwise_equal=bool(np.array_equal(z['D'],base['D']) and np.array_equal(z['M'],base['M'])),
            hole_m=n.get('hole_m/n'),net_m=n['net_m/n'],Jmax_min=n['J_max_min'],chordNM=n['chordJmin_N->M'],cross=n['replay65_crossings'],gap=n['replay65_min_nonadj_gap_mm'],aniso_max=n['aniso_max_max'],secs=r['solve_seconds'])
        print(sh,tag,json.dumps(out[sh+'_'+tag]),flush=True)
json.dump(out,open('extra3.json','w'),indent=1)
