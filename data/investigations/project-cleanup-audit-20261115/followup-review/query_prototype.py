#!/usr/bin/env python3
"""Read-only review prototype. Text matches navigate evidence, not verdicts."""
import argparse
import json
from pathlib import Path

HERE=Path(__file__).resolve().parent
ap=argparse.ArgumentParser(description=__doc__)
ap.add_argument('--query',action='append',default=[],help='Repeat to require all words/phrases')
ap.add_argument('--field',action='append',choices=['goal','method','conditions','conclusion','adoption','code','evidence'])
ap.add_argument('--category',choices=['physics','product'])
ap.add_argument('--case',help='Exact namespaced navigation ID')
ap.add_argument('--limit',type=int,default=12)
ap.add_argument('--json',action='store_true')
a=ap.parse_args()
index=json.loads((HERE/'attempt-index.candidate.json').read_text())
rows=[]
for r in index['records']:
    if a.category and r['category']!=a.category:continue
    if a.case and r['id']!=a.case:continue
    fields=a.field or ['title','topic','aliases','goal','method','conditions','conclusion','adoption','code','evidence','unknown']
    text=' '.join(json.dumps(r.get(k,''),ensure_ascii=False) for k in fields).casefold()
    if all(q.casefold() in text for q in a.query):rows.append(r)
if a.json:
    print(json.dumps({'status':'review draft','coverage':index['coverage'],'matched':len(rows),'shown':rows[:max(0,a.limit)]},ensure_ascii=False,indent=2))
else:
    print('审阅用导航原型。当前按文字匹配；结论与采用状态按各条原证据解释。')
    print(f"匹配{len(rows)}条，显示{min(len(rows),max(0,a.limit))}条。索引含汇总、计划和实际尝试，条目数不作实验数。")
    for r in rows[:max(0,a.limit)]:
        print(f"\n## {r['id']} | {r['title']}")
        for key,label in [('goal','目标'),('method','做法'),('conditions','条件'),('conclusion','观察与结论'),('adoption','阶段或采用状态'),('unknown','仍未知'),('code','代码身份'),('evidence','来源')]:
            value=r.get(key)
            if value:print(label+'：'+(value if isinstance(value,str) else json.dumps(value,ensure_ascii=False)))
        print('核查范围：'+r.get('review_scope','候选，按所列来源范围使用'))
        print('原记录：'+r['source_record'])
