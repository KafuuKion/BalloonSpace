# Reverse the nozzle recoil direction. GSD4s must reject it.
FILE = 'WorldGas.swift'
REPLACEMENTS = [
('        force = -flow.axis * (input.vented * cell.molarMass * flow.speed / h)\n',
 '        force = flow.axis * (input.vented * cell.molarMass * flow.speed / h)\n'),
]
