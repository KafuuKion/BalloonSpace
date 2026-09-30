#!/usr/bin/env python3
"""Scalar Double arithmetic counterexamples, not compiled backend measurements.
Matches production outer-product operation order C*J_i*J_j. Exact row-wise
operator I+C*J^T*J has solution -g for g=[tangent,-1], J=[1,tangent].
"""
import json, math
from pathlib import Path
HERE=Path(__file__).resolve().parent
rows=[]
for tangent in (.2,.7):
 for curvature in (1e4,1e8,1e10,1e12,1e15,1e20):
  a=1+curvature*1.*1.; b=curvature*tangent*1.; d=1+curvature*tangent*tangent
  ulps=[math.ulp(a),math.ulp(d)]; l00=math.sqrt(a); l10=b/l00; pivot=d-l10*l10
  row={'label':'uncompiled scalar Double counterexample; not actual portable/Accelerate backend result','curvature':curvature,'tangent':tangent,'assembledLowerTriangle':[a,b,d],'diagonalULPs':ulps,'looseEligibility':all(u<1 for u in ulps),'sqrtEpsilonEligibility':all(u<=math.sqrt(2.220446049250313e-16) for u in ulps),'scalarSecondPivot':pivot,'exactSolution':[-tangent,1.]}
  if pivot>0:
   l11=math.sqrt(pivot); y0=-tangent/l00; y1=(1-l10*y0)/l11; x1=y1/l11; x0=(y0-l10*x1)/l00
   projection=x0+tangent*x1; residual=[x0+curvature*projection+tangent,x1+curvature*tangent*projection-1]
   row.update(scalarFactorizationSucceeded=True,scalarSolution=[x0,x1],absoluteSolutionError=[abs(x0+tangent),abs(x1-1)],originalOperatorResidual=residual)
  else: row.update(scalarFactorizationSucceeded=False)
  rows.append(row)
(HERE/'local-curvature-arithmetic-review.json').write_text(json.dumps(rows,indent=2)+'\n')
for row in rows:
 if row['tangent']==.7 and row['curvature']>=1e12: print(json.dumps(row))
