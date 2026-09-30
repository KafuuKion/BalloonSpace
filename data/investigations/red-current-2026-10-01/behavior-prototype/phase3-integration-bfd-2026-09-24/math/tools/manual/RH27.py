# RH27 (P3-H follow-up, Q77): the rotation row of the hold is dropped from the Newton system (its energy stays). Named HD7.
FILE = 'World.swift'
REPLACEMENTS = [
('        rows.append(GlobalLowRankRow(firstDerivative: rotationCoefficient * dq, secondDerivative: rotationCoefficient, jacobian: tr))\n',
 ''),
]
