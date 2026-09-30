# RX6: defer variable-mass update until after the solve, retaining the P3-F softness work branch.
FILE = 'World.swift'
REPLACEMENTS = [
('        let gasPiece = trial.prepareGasPiece(from: inputTime, to: t1, committedCells: gasAtStart)\n        let gasMass = trial.applyGasMassUpdate()',
 '        let gasPiece = trial.prepareGasPiece(from: inputTime, to: t1, committedCells: gasAtStart)'),
('        let jetWork = diagnostics.ledger ? jetTerms.reduce(ledger.jetAir) { $0 + $1.work(start: x0[$1.body], end: x[$1.body]) } : .nan\n        let ledgerCPU',
 '        let jetWork = diagnostics.ledger ? jetTerms.reduce(ledger.jetAir) { $0 + $1.work(start: x0[$1.body], end: x[$1.body]) } : .nan\n        let gasMass = trial.applyGasMassUpdate()\n        let ledgerCPU'),
]
