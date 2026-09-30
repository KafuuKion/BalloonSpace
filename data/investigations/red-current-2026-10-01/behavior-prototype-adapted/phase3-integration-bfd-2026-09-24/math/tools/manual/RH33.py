# RH33 (P3-H follow-up, independent review F5): the translation rows use uniform shares 1/N instead of m_i/M (they couple
# to deformation modes of a body with non-uniform masses). Named HD7.
FILE = 'World.swift'
REPLACEMENTS = [
('        shares = free.map { p in (p, 1.0 / state.inverseMasses[p] / mass, ',
 '        shares = free.map { p in (p, 1.0 / Double(free.count), '),
]
