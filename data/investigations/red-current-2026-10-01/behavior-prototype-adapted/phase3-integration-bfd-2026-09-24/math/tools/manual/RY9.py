# W72: World.setBoundaryDrag validates but never hands the parameters to the Kernels.
FILE = "World.swift"
REPLACEMENTS = [("        for b in bodies.indices { bodies[b].kernel = kernels[b] }\n", "")]
