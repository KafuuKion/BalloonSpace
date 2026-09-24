REPLACEMENTS = [("        diagnostic.frictionDissipation = frictionDissipation\n", "        diagnostic.frictionDissipation = transitions.transitions.isEmpty ? frictionDissipation : 0.0\n")]
