import json, sys, os
base='/private/tmp/balloon-u3/integration/data/investigations/rehaul-2026-09/single-ball'
u4=sys.argv[1] if len(sys.argv)>1 else 'u4-solver/runs'
u4s=json.load(open(f'{base}/{u4}/unified-strict-summary.json'))['scenarios']
u3s=json.load(open(f'{base}/u3b-integration/runs2/unified-strict-summary.json'))['scenarios']
leg=json.load(open(f'{base}/{u4}/legacy-summary.json'))['scenarios']
def g(d,k,kk,default=None):
    return d.get(k,{}).get(kk,default)
keys=['S1_press5N','S1_press14N','S1_press20N','S2','S3','S4','S5','S6']
print('|场景|子步|U4提交|U4收敛比例|U4残差中位|U3b残差中位|门|U4外层均值|U3b外层均值|U4拒因(line/outer/nonfinite)|U3b拒因|U4求解中位/p99 µs|U3b求解中位/p99 µs|legacy每子步中位 µs|')
print('|---|---:|---:|---:|---:|---:|---:|---:|---:|---|---|---|---|---:|')
for k in keys:
    if k not in u4s: continue
    n=g(u4s,k,'solve_substeps',0); c=g(u4s,k,'solve_committed',0)
    gate=g(u4s,k,'static_residual_gate_N') or g(u4s,k,'transient_gate_N')
    row=[k,f"{n:.0f}",f"{c:.0f}",f"{100*c/n:.1f}%" if n else '-',
         f"{g(u4s,k,'residual_median_N'):.3e}",f"{g(u3s,k,'residual_median_N'):.3e}",
         (f"{gate:.2e}" if gate else '-'),
         f"{g(u4s,k,'outer_mean'):.2f}",f"{g(u3s,k,'outer_mean'):.2f}",
         f"{g(u4s,k,'reject_line_search_exhausted'):.0f}/{g(u4s,k,'reject_max_outer_reached'):.0f}/{g(u4s,k,'reject_non_finite_state'):.0f}",
         f"{g(u3s,k,'reject_line_search_exhausted'):.0f}/{g(u3s,k,'reject_max_outer_reached'):.0f}/{g(u3s,k,'reject_non_finite_state'):.0f}",
         f"{g(u4s,k,'solve_us_median'):.0f}/{g(u4s,k,'solve_us_p99'):.0f}",
         f"{g(u3s,k,'solve_us_median'):.0f}/{g(u3s,k,'solve_us_p99'):.0f}",
         (f"{g(leg,k,'substep_us_median'):.0f}" if g(leg,k,'substep_us_median') else '-')]
    print('|'+'|'.join(row)+'|')
print()
print('--- 各场景全部字段（U4 strict / U3b strict / legacy）---')
for k in keys:
    if k not in u4s: continue
    print('==',k)
    allk=sorted(set(u4s.get(k,{}))|set(u3s.get(k,{}))|set(leg.get(k,{})))
    for kk in allk:
        print(f"   {kk}: U4={g(u4s,k,kk)}  U3b={g(u3s,k,kk)}  legacy={g(leg,k,kk)}")
