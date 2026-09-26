# W70: the ledger books the BFD and D_w drag only for the first body of the layout.
FILE = "World.swift"
REPLACEMENTS = [("                drag += Vec2.dot(formDrag.gradient[particle], delta) - Vec2.dot(formDrag.windGradient[particle], air)\n", "                if k == 0 { drag += Vec2.dot(formDrag.gradient[particle], delta) - Vec2.dot(formDrag.windGradient[particle], air) }\n")]
