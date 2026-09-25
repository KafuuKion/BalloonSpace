# RH15 (P3-H): the E_sep an inserted window switches on is not booked. Named HD5 C16.
FILE = 'World.swift'
REPLACEMENTS = [
('            if configuration.windowSeparation { pairFilter.insertedSeparation += windowSeparationEnergy(body: b, external: k, positions: positions, frames: frames) }\n',
 ''),
]
