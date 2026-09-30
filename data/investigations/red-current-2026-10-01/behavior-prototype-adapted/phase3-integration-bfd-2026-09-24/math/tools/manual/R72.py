FILE = "World.swift"
REPLACEMENTS = [
    ("        guard kernel.parameters.dampingRate == 0.0 else { throw WorldInputError.nonzeroDampingRate(body: index) }",
     "        guard kernel.parameters.dampingRate <= 1.0 else { throw WorldInputError.nonzeroDampingRate(body: index) }"),
]
