REPLACEMENTS = [
    ("""        let transitions = trial.advancePairStates(x0: x0, frames: frames0)
""", """        let friction = trial.frictionFrames(x0: x0, external: frames0)
        let transitions = trial.advancePairStates(x0: x0, frames: frames0)
"""),
    ("""        // Friction frames frozen at x0 (design A.2) enter only the Newton objective; the seed above and the acceptance below
        // are geometric and do not see them.
        let friction = trial.frictionFrames(x0: x0, external: frames0)
""", ""),
]
