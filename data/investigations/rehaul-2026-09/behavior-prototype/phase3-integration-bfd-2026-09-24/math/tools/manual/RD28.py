# RD28: omit liquid mass on both the uniform and per-particle P3-E1 paths.
FILE = 'WorldGas.swift'
REPLACEMENTS = [
('let content = n * molarMass + liquidVolume * WorldGasConstants.waterDensity', 'let content = n * molarMass'),
('return (registration.latexMass, n * molarMass + liquidVolume * WorldGasConstants.waterDensity, rho * volume,',
 'return (registration.latexMass, n * molarMass, rho * volume,'),
]
