# RE3 (P3-E1, design E.4): the drag C does not scale with rho_env (stays the air value in water). Named E4.
FILE = 'World.swift'
REPLACEMENTS = [
('        let c = cell.baseAirDrag * (gas.settings.ambientDensity / cell.referenceDensity)',
 '        let c = cell.baseAirDrag'),
]
