FILE = "World.swift"
REPLACEMENTS = [
    ("        let transitions = trial.advancePairStates(x0: x0, frames: frames0)\n        let admissions = transitions.externalAdmissions\n", ""),
    ("            z = found\n        }\n        // Friction frames frozen at x0",
     "            z = found\n        }\n        let transitions = trial.advancePairStates(x0: x0, frames: frames0)\n        let admissions = transitions.externalAdmissions\n        // Friction frames frozen at x0"),
]
