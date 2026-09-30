# RH13 (P3-H): the controller writes the committed layer at once instead of a command taking effect at the next piece start (a failed piece then leaves the layer changed). Named H2.
FILE = 'World.swift'
REPLACEMENTS = [
('            if result.layer != readings.layer { setLayer(WorldLayer(result.layer), body: b) }\n',
 '            if result.layer != readings.layer { pairFilter.layers[b] = WorldLayer(result.layer) }\n'),
]
