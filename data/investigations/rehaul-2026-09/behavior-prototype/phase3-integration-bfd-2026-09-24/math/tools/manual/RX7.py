# RX7 (integration): the friction frames are built before the pair state transitions of the piece start. The ACD diff's two
# change groups; the first is a pure insertion, which the regen.py re-anchoring (on removed lines only) cannot place, and
# its fuzz-0 context no longer matches since 808333c (NB-I3). Changed lines identical to the ACD diff.
FILE = "World.swift"
REPLACEMENTS = [
    ("        // fixed order of `advancePairStates`, and the switched and removed energies at x0 are booked with this piece.\n"
     "        let transitions = trial.advancePairStates(x0: x0, frames: frames0)\n",
     "        // fixed order of `advancePairStates`, and the switched and removed energies at x0 are booked with this piece.\n"
     "        let friction = trial.frictionFrames(x0: x0, external: frames0)\n"
     "        let transitions = trial.advancePairStates(x0: x0, frames: frames0)\n"),
    ("        // Friction frames frozen at x0 (design A.2) enter only the Newton objective; the seed above and the acceptance below\n"
     "        // are geometric and do not see them.\n"
     "        let friction = trial.frictionFrames(x0: x0, external: frames0)\n", ""),
]
