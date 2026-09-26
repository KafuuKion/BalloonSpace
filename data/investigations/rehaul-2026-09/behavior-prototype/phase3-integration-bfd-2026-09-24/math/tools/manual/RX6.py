# RX6: defer variable-mass update until after the solve, retaining the P3-F softness work branch.
FILE = 'World.swift'
REPLACEMENTS = [
('        let gasPiece = trial.prepareGasPiece(from: inputTime, to: t1)\n        let gasMass = trial.applyGasMassUpdate()',
 '        let gasPiece = trial.prepareGasPiece(from: inputTime, to: t1)'),
('            softnessWork = trial.storedEnergy(positions: x, external: frames1) - previous.storedEnergy(positions: x, external: frames1)\n        }\n        let ledgerCPU',
 '            softnessWork = trial.storedEnergy(positions: x, external: frames1) - previous.storedEnergy(positions: x, external: frames1)\n        }\n        let gasMass = trial.applyGasMassUpdate()\n        let ledgerCPU'),
]
