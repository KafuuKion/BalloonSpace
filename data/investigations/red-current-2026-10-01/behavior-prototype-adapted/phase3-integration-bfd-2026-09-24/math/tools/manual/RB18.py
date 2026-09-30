FILE = "Kernel.swift"
REPLACEMENTS = [
    ("                viscousNormal: p.viscousNormalSpeed, viscousTangential: p.viscousTangentialSpeed, h: h\n            )\n            energy += term.energy\n            gradient[vertex] += term.gradient",
     "                viscousNormal: 0.0, viscousTangential: 0.0, h: h\n            )\n            energy += term.energy\n            gradient[vertex] += term.gradient"),
]
