REPLACEMENTS = [
    ("""        let transitions = trial.advancePairStates(x0: x0, frames: frames0)
        let admissions = transitions.externalAdmissions
        let diagnostics = configuration.diagnostics
""", """        let diagnostics = configuration.diagnostics
"""),
    ("""            guard let found = seed.z else { return failure(seed.reason, iterate: x0, event: seed.failingEvent) }
            z = found
        }
""", """            guard let found = seed.z else { return failure(seed.reason, iterate: x0, event: seed.failingEvent) }
            z = found
        }
        let transitions = trial.advancePairStates(x0: x0, frames: frames0)
        let admissions = transitions.externalAdmissions
"""),
]
