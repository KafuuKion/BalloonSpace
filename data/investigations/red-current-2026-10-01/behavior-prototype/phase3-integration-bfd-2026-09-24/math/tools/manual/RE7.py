# RE7 (P3-E1): kappa_knot is ignored (latex by the plain area shares, the knot triangles still counted). Named E3.
FILE = 'WorldGas.swift'
REPLACEMENTS = [
('/ 3.0 * (isKnot ? knotThickness : 1.0)', '/ 3.0 * 1.0'),
]
