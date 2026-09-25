# RE12 (P3-E1, Q77): setGas accepts liquid water as a content (as a gas of its molar mass). Named EM3.
FILE = 'World.swift'
REPLACEMENTS = [
('''        guard !species.isLiquid else { throw WorldGasCommandError.liquidContentUnsupported }
        guard species.molarMass > 0.0 && species.molarMass.isFinite else { throw WorldGasCommandError.invalidMolarMass }
        guard var cell = gas.cell(body)''',
 '''        guard species.molarMass > 0.0 && species.molarMass.isFinite else { throw WorldGasCommandError.invalidMolarMass }
        guard var cell = gas.cell(body)'''),
]
