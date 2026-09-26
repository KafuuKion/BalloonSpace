# Apply recoil to the two nozzle lip particles instead of the whole mass. GSD4s' shape gate must reject it.
FILE = 'WorldGas.swift'
REPLACEMENTS = [
('        let free = state.inverseMasses.indices.filter { state.inverseMasses[$0] > 0.0 }\n',
 '        let free = [cell.registration.nozzle!.lips.0, cell.registration.nozzle!.lips.1].filter { state.inverseMasses[$0] > 0.0 }\n'),
]
