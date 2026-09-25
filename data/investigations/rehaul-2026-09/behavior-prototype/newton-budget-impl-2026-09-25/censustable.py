#!/usr/bin/env python3
"""newton-budget implementation NB-I1: census table, base rule against the implementation, one Markdown row per run or
gate. Usage: censustable.py <base-rule label> <implementation label> [--all]
Base-rule columns (label c8commit: cap 8 with commitAtCap, i.e. budget 8 committed as before, bitwise the 7ba0d24 base):
island solves (every solve, failed pieces and solves an island merge replaced included), solves that used 8 outers
(converged at the 8th or not), of those unconverged and committed, their last q min / median / max. Implementation
columns: island solves, solves past B = 8 (extended), the most outers of one solve, the extension Sum max(0, n - 8), the
failed pieces by reason@depth, the largest outer total of a 1/120 s frame and the outer total of the run (base ->
implementation, failed pieces included). Without --all only rows
where either side has a solve at or past 8 outers or a failed piece are printed; the totals cover every row."""
import glob, json, math, os, statistics, sys
from collections import Counter, defaultdict
R = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-impl", "results")
def read(path):
    solves, full, unconv, q, ext, extsum, maxo, outers = 0, 0, 0, [], 0, 0, 0, 0
    fails = Counter(); frame = defaultdict(int)
    for l in open(path):
        r = json.loads(l)
        if r["kind"] not in ("commit", "fail"): continue
        if r["kind"] == "fail": fails[f'{r["reason"]}@{r["depth"]}'] += 1
        f = math.floor(r["t0"] * 120 + 1e-6)
        for i in r["islands"]:
            n = i["outers"]; solves += 1; outers += n; maxo = max(maxo, n); frame[f] += n
            if n >= 8: full += 1
            if n > 8: ext += 1; extsum += n - 8
            if i["stop"] == "completed" and r["kind"] == "commit":
                unconv += 1
                qq = [v for v in i["q"] if v is not None]
                if qq: q.append(qq[-1])
    return dict(solves=solves, full=full, unconv=unconv, q=q, ext=ext, extsum=extsum, maxo=maxo, fails=fails, frame=max(frame.values(), default=0), outers=outers)
base, impl = sys.argv[1], sys.argv[2]
show_all = "--all" in sys.argv
print("|场景|基线求解|基线用满8次|基线未收敛提交|其末次q最小/中位/最大|实施求解|超过8次|单岛最多|延长合计|失败段（原因@深度）|每帧最多outer（基线→实施）|outer合计（基线→实施）|")
print("|---|---|---|---|---|---|---|---|---|---|---|---|")
tot = Counter()
for f in sorted(glob.glob(f"{R}/{base}/*.census.ndjson")):
    name = os.path.basename(f)[:-len(".census.ndjson")]
    g = f"{R}/{impl}/{name}.census.ndjson"
    if not os.path.exists(g): continue
    b, c = read(f), read(g)
    for k in ("solves", "full", "unconv", "outers"): tot["b" + k] += b[k]
    for k in ("solves", "ext", "extsum", "outers"): tot["c" + k] += c[k]
    tot["cfail"] += sum(c["fails"].values()); tot["bfail"] += sum(b["fails"].values())
    if not show_all and b["full"] == 0 and c["full"] == 0 and not b["fails"] and not c["fails"]: continue
    qs = "-" if not b["q"] else f'{min(b["q"]):.3g}/{statistics.median(b["q"]):.3g}/{max(b["q"]):.3g}'
    fl = ", ".join(f"{k} {v}" for k, v in sorted(c["fails"].items())) or "-"
    bf = ", ".join(f"{k} {v}" for k, v in sorted(b["fails"].items()))
    if bf: fl += f"（基线：{bf}）"
    print(f'|{name}|{b["solves"]}|{b["full"]}|{b["unconv"]}|{qs}|{c["solves"]}|{c["ext"]}|{c["maxo"]}|{c["extsum"]}|{fl}|{b["frame"]}→{c["frame"]}|{b["outers"]}→{c["outers"]}|')
print(f'|合计|{tot["bsolves"]}|{tot["bfull"]}|{tot["bunconv"]}|-|{tot["csolves"]}|{tot["cext"]}|-|{tot["cextsum"]}|{tot["cfail"]}（基线{tot["bfail"]}）|-|{tot["bouters"]}→{tot["couters"]}（{tot["couters"] / max(tot["bouters"], 1):.3f}倍）|')
