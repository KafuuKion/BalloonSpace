# Let a nozzle blow on targets in other layers. GSD5s must reject it.
FILE = 'World.swift'
REPLACEMENTS = [
('            for b in trial.bodies.indices where b != jet.body && trial.pairFilter.layers[b] == trial.pairFilter.layers[jet.body] {\n',
 '            for b in trial.bodies.indices where b != jet.body {\n'),
]
