# Omit the jet momentum cap on target drag. GSD5s must reject it.
FILE = 'World.swift'
REPLACEMENTS = [
('            if forceMagnitude(1.0) > jet.force.length {\n',
 '            if false && forceMagnitude(1.0) > jet.force.length {\n'),
]
