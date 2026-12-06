# timing.py <baseDir> <newDir>: per family x scenario, gas (fill/moles) identity and area deviation over toEmpty/backEmpty/puff/cpuff phases,
# frame where fill first reaches 0 in each empty phase, and area at the end of each phase.
import csv, glob, os, sys
b, n = sys.argv[1], sys.argv[2]
def load(p):
    return list(csv.DictReader(open(p)))
rows = []
for pb in sorted(glob.glob(os.path.join(b, 'g*', 'reqj-*.csv'))):
    rel = os.path.relpath(pb, b); pn = os.path.join(n, rel)
    if not os.path.exists(pn): continue
    A, B = load(pb), load(pn)
    if not A or "phase" not in A[0]: continue
    name = os.path.basename(pb)[5:-4]
    m = min(len(A), len(B))
    gas_same = all(A[i]['moles'] == B[i]['moles'] for i in range(m))
    worst = 0.0; wf = 0
    for i in range(m):
        if A[i]['phase'] in ('toEmpty', 'backEmpty', 'puff', 'cpuff', 'def'):
            a0, a1 = float(A[i]['area']), float(B[i]['area'])
            d = abs(a1 - a0) / max(a0, 1e-9)
            if d > worst: worst, wf = d, int(A[i]['frame'])
    def zero(R):
        out = []
        for i in range(1, len(R)):
            if R[i]['phase'] in ('toEmpty', 'backEmpty') and float(R[i]['fill']) == 0 and float(R[i-1]['fill']) > 0: out.append(int(R[i]['frame']))
        return out
    print(f"{name:26} frames {len(A)}/{len(B)} gas {'same' if gas_same else 'DIFF'} empty@ {zero(A)} vs {zero(B)}  max area dev {worst*100:.2f}% f{wf}")
