# P3-E1 review: registering after a medium change mistakes the current density for Kernel's standard-air drag reference. Named E4.
FILE = 'World.swift'
REPLACEMENTS = [
('        gas.cells[body]!.referenceDensity = WorldGasConstants.standardAirDensity',
 '        gas.cells[body]!.referenceDensity = gas.settings.ambientDensity'),
]
