# RD32: apply the variable-mass update on committed World before creating the atomic trial.
FILE = 'World.swift'
REPLACEMENTS = [
('        let cpuStarted = clock()\n        var trial = self\n        let t1 = time + h\n        let gasAtStart = gas.cells\n        trial.applySoftness(at: t1)',
 '        let cpuStarted = clock()\n        let gasMass = applyGasMassUpdate()\n        var trial = self\n        let t1 = time + h\n        let gasAtStart = gas.cells\n        trial.applySoftness(at: t1)'),
('        let gasPiece = trial.prepareGasPiece(from: inputTime, to: t1, committedCells: gasAtStart)\n        let gasMass = trial.applyGasMassUpdate()',
 '        let gasPiece = trial.prepareGasPiece(from: inputTime, to: t1, committedCells: gasAtStart)'),
]
