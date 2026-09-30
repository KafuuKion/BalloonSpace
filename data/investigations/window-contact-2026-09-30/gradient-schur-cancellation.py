#!/usr/bin/env python3
"""Same scalar SPD H and exact g, different algebraic Schur right-hand sides."""
import json
from decimal import Decimal,localcontext
from pathlib import Path
HERE=Path(__file__).resolve().parent
results=[]
for curvature in (1.,1e4,1e8,1e12):
 base=-1e12+1.; slope=1e12; exact_gradient=base+slope
 schur=1.+1./curvature
 old_z=base; old_lambda=(slope/curvature-old_z)/schur; old_d=-old_z-old_lambda
 new_z=exact_gradient; new_lambda=-new_z/schur; new_d=-new_z-new_lambda
 with localcontext() as context:
  context.prec=80; truth=-Decimal(1)/(Decimal(1)+Decimal(curvature))
 results.append({'baseHessian':1,'jacobian':1,'curvature':curvature,'firstDerivative':slope,'baseGradient':base,'completeGradient':exact_gradient,'completeHessian':1+curvature,'truth80Digits':str(truth),'oldDirection':old_d,'completeGradientDirection':new_d,'oldResidual':(1+curvature)*old_d+exact_gradient,'completeGradientResidual':(1+curvature)*new_d+exact_gradient})
(HERE/'gradient-schur-cancellation.json').write_text(json.dumps(results,indent=2)+'\n')
print(json.dumps(results,indent=2))
