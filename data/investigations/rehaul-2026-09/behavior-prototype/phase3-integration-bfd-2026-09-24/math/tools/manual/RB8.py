FILE = "World.swift"
REPLACEMENTS = [
    ("                drag += Vec2.dot(formDrag.gradient[particle], delta) - Vec2.dot(formDrag.windGradient[particle], air)",
     "                drag += 0.0 * (Vec2.dot(formDrag.gradient[particle], delta) - Vec2.dot(formDrag.windGradient[particle], air))"),
]
