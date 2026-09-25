# RH27 (P3-H follow-up, Q77): the rotation row of the hold is dropped from the Newton system (its energy stays). Named HD7.
FILE = 'World.swift'
REPLACEMENTS = [
('                   GlobalLowRankRow(firstDerivative: translationCoefficient * dp.y, secondDerivative: translationCoefficient, jacobian: ty),\n'
 '                   GlobalLowRankRow(firstDerivative: rotationCoefficient * dq, secondDerivative: rotationCoefficient, jacobian: tr)]\n',
 '                   GlobalLowRankRow(firstDerivative: translationCoefficient * dp.y, secondDerivative: translationCoefficient, jacobian: ty)]\n'),
]
