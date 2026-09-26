# RA17: replace harmonic inter-body modulus by the arithmetic mean after P3-F introduced effective per-balloon modulus.
FILE = 'World.swift'
REPLACEMENTS = [
('let mu = Self.pairShearModulus(bodies[a].effectiveShearModulusMu2D, bodies[b].effectiveShearModulusMu2D)',
 'let mu = 0.5 * (bodies[a].effectiveShearModulusMu2D + bodies[b].effectiveShearModulusMu2D)'),
]
