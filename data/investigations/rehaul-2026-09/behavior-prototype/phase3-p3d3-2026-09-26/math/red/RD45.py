# Suppress the sampled air velocity field. GSD5s must reject it.
FILE = 'WorldGas.swift'
REPLACEMENTS = [
('        return flow.axis * (flow.speed * min(1.0, 6.0 * flow.diameter / axial))\n',
 '        return .zero\n'),
]
