# RH12 (P3-H): the work of a moving window through the E_sep of a deferred pair is not in the external rate. Named C16.
FILE = 'World.swift'
REPLACEMENTS = [
('        if !translated && configuration.windowSeparation && k >= configuration.obstacles.count {\n            rate += windowSeparationRate(layout: layout, positions: positions, obstacle: k, frame: frames[k], nodeChange: nodeChange)\n        }\n',
 ''),
]
