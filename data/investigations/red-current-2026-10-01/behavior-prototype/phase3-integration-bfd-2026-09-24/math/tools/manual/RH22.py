# RH22 (P3-H, review H3): the admitted -> excluded transition of a window pair (squeeze retreat) does not book releaseEnergy = -E_AW(x0); the transition keeps its switched energy. Named HD1.
FILE = 'World.swift'
REPLACEMENTS = [
('                        record.releaseEnergy -= energy\n'
 '                        add(.external(body: b, external: k), old, .excluded, switched: -energy)\n',
 '                        add(.external(body: b, external: k), old, .excluded, switched: -energy)\n'),
]
