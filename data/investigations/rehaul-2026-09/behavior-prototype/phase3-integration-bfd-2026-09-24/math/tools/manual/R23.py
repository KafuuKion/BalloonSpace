FILE = "World.swift"
REPLACEMENTS = [
    ("                drag += Vec2.dot(isotropic, relative)",
     "                drag += 0.0 * Vec2.dot(isotropic, relative)"),
]
