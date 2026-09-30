FILE = "World.swift"
REPLACEMENTS = [
    ("        return (external, path, drag, total - drag + jetAir, jetAir)",
     "        return (external, path, drag, -(total - drag + jetAir), jetAir)"),
]
