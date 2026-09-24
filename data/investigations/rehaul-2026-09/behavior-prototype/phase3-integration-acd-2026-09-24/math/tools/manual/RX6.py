REPLACEMENTS = [
    ("""        let gasPiece = trial.prepareGasPiece(from: inputTime, to: t1)
        let gasMass = trial.applyGasMassUpdate()
""", """        let gasPiece = trial.prepareGasPiece(from: inputTime, to: t1)
"""),
    ("""        let ledgerCPU = diagnostics.ledger ? Kernel.cpuSeconds(since: ledgerStarted) : 0.0
""", """        let ledgerCPU = diagnostics.ledger ? Kernel.cpuSeconds(since: ledgerStarted) : 0.0
        let gasMass = trial.applyGasMassUpdate()
"""),
]
