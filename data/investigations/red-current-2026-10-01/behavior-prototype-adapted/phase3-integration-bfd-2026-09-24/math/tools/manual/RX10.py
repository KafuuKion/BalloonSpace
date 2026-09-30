# RX10: omit the kinetic energy carried out by gas from the unified input ledger.
FILE = 'World.swift'
REPLACEMENTS = [
('            + gasInputWork + softnessChangeWork + handWork + jetWork + (gas?.massOutflowKinetic ?? 0.0)',
 '            + gasInputWork + softnessChangeWork + handWork + jetWork'),
]
