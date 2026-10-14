"""Parse/compile code objects without importing or executing candidate/history."""
from pathlib import Path
import ast, hashlib, json
BASE=Path('data/investigations/svg-import-preview-2026-10-01/standard-ssf-port-preparation-v1')
manifest=json.loads((BASE/'audit/source-sha256.json').read_text())
checks=[]
for p in sorted((BASE/'package').rglob('*.py')):
 tree=ast.parse(p.read_text(),filename=str(p))
 compile(tree,str(p),'exec')  # compile only, no exec, no pyc
 bad=[]
 for n in ast.walk(tree):
  if isinstance(n,ast.Call) and isinstance(n.func,ast.Name) and n.func.id in ('open','exec','eval','__import__'):
   bad.append(n.func.id)
  if isinstance(n,ast.Import) and any(a.name in ('sys','os','pathlib','subprocess') for a in n.names):
   bad.append('filesystem/process import')
  if isinstance(n,ast.ImportFrom) and n.module in ('sys','os','pathlib','subprocess'):
   bad.append('filesystem/process import')
 assert not bad,(p,bad)
 checks.append(dict(file=str(p),syntax='pass',filesystemOrExecutionDependencies=bad))
original=ast.parse(Path(manifest[0]['source']).read_text())
candidate=ast.parse(Path(manifest[0]['candidate']).read_text())
old={n.name:n for n in original.body if isinstance(n,(ast.FunctionDef,ast.ClassDef))}
new={n.name:n for n in candidate.body if isinstance(n,(ast.FunctionDef,ast.ClassDef))}
unchanged=[]
for name in new:
 if name not in ('generate','NormalInput'):
  assert ast.dump(new[name],include_attributes=False)==ast.dump(old[name],include_attributes=False),name
  unchanged.append(name)
assert set(old)-set(new)=={'passive_report','write_asset','write_sidecar'}
old_init=old['NormalInput'].body[1]; new_init=new['NormalInput'].body[1]
assert old_init.name==new_init.name=='__init__'
assert [ast.dump(n) for n in old_init.body[2:]]==[ast.dump(n) for n in new_init.body[2:]]
for row in manifest[1:]:
 assert Path(row['source']).read_bytes()==Path(row['candidate']).read_bytes()
input_path=Path('data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/assets/round-v3/round.balloonmesh')
raw=input_path.read_bytes(); d=json.loads(raw)
# Report real persisted fields; do not create an invented original normal.
input_report=dict(path=str(input_path),sha256=hashlib.sha256(raw).hexdigest(),classification='post-generated mesh used as standard-state regression input',originalNormalBytes=False,byteCount=len(raw),vertexCount=d['vertexCount'],standardCount=len(d['keyframes']['standard']),outer=d['loops'][0],holes=[L for L in d['loops'] if L['kind']=='hole'],interiorVertices=len(d['interior']['meanValueWeights']),triangles=len(d['interior']['triangles']),denseWeightCells=d['vertexCount']*len(d['interior']['meanValueWeights']),weightEntries=sum(len(m['indices']) for m in d['interior']['meanValueWeights']),areaTableNames=[a['regionName'] for a in d['areaTables']],compiledRestEdgeCount=len(d['unstretchedEdgeLength']),lambdaMax=d['lambdaMax'],chamberLambdaStd=[c['lambdaStd'] for c in d['chambers']],nozzle=d['nozzle'],nozzleThroats=[t for t in d['throats'] if t['isNozzle']],missingRequiredFields=[])
(BASE/'audit/persisted-input-inspection.json').write_text(json.dumps(input_report,indent=2)+'\n')
(BASE/'audit/static-checks.json').write_text(json.dumps(dict(scope='AST/syntax only; no candidate/history imports or generation',syntax=checks,unchangedFunctionOrClassAST=unchanged,NormalInputTailAST='identical after path I/O replacement',dependencyFiles='byte-identical',removedFunctions=sorted(set(old)-set(new)),generationExecuted=False,certificationExecuted=False),indent=2)+'\n')
print(json.dumps(dict(status='syntax/AST pass',unchangedASTCount=len(unchanged),originalNormalBytes=False)))
