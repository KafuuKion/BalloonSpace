# W71: the orientation hold's damping is not booked in handDissipation.
FILE = "World.swift"
REPLACEMENTS = [("            dissipation -= torque.damping * (turn - piece.targetStep)\n", "            dissipation -= 0.0 * torque.damping * (turn - piece.targetStep)\n")]
