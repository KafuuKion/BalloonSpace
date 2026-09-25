# RH19 (P3-H, review H2): the deferred -> excluded transition of a window pair (cover retreat, layer change) does not book separationRelease = -E_sep(x0) (the transition keeps its separationSwitched). Named HD6.
FILE = 'World.swift'
REPLACEMENTS = [
('                        record.separationRelease -= separation\n'
 '                        add(.external(body: b, external: k), old, .excluded, separation: -separation)\n',
 '                        add(.external(body: b, external: k), old, .excluded, separation: -separation)\n'),
]
