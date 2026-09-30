from pathlib import Path
import re,json
p=Path('data/investigations/cohort-assembly-abba-2026-10-01/native-profile-8730537/raw.txt')
lines=p.read_text().splitlines()
patterns={'assembly':'World.assemble(', 'global_material':'Kernel.makeGlobalEnergySystem(', 'boundary_contact':'BoundaryIntegratedContact.evaluate(', 'linear_solve':'Kernel.solveSparsePositiveDefinite(', 'ccd_broadphase':'BoundaryCCD.broadPhasePairs(', 'compression':'TriangleShapeConstraint.compressionResistantEvaluation(', 'frozen_strain':'TriangleShapeConstraint.frozenStrainRateComponents('}
rows={k:[] for k in patterns}
stack=[]
for num,line in enumerate(lines,1):
 if line.startswith('Total number in stack'): break
 m=re.match(r'^([ +!:|]*)(\d+) (.*?)  \(in ',line)
 if not m: continue
 depth=len(m[1]);count=int(m[2]);symbol=m[3]
 while stack and stack[-1][0]>=depth:stack.pop()
 for key,pattern in patterns.items():
  if pattern in symbol and not any(pattern in ancestor for _,ancestor in stack):rows[key].append({'line':num,'samples':count,'symbol':symbol})
 stack.append((depth,symbol))
result={'source':str(p),'scope':'inclusive across separate call sites and threads; repeated same-symbol descendants excluded; no wall-time percentage or invocation counts','totals':{k:sum(r['samples'] for r in v) for k,v in rows.items()},'call_sites':rows}
Path('data/investigations/cohort-assembly-abba-2026-10-01/native-profile-8730537/sample-inclusive-call-sites.json').write_text(json.dumps(result,indent=2)+'\n')
print(json.dumps(result['totals']))
