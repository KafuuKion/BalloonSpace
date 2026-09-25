# RE9 (P3-E1): mediumChangeWork is not added to the piece's gasInputWork (the medium record still carries it). Named EM1.
FILE = 'World.swift'
REPLACEMENTS = [
('        if let work = medium?.mediumChangeWork, work != 0.0 { diagnostic.gasInputWork += work }\n', ''),
]
