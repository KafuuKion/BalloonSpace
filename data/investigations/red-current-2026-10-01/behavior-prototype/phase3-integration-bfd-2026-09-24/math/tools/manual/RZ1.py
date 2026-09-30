# N3: keep the wall contact implementation but omit its rows from the assembled Newton system.
FILE = 'World.swift'
REPLACEMENTS = [
('            for (wall, plane) in wallPlanes[layout.bodyIndices[body]].enumerated() where pairFilter.wallAdmitted[layout.bodyIndices[body]][wall] {\n',
 '            for (wall, plane) in wallPlanes[layout.bodyIndices[body]].enumerated() where false && pairFilter.wallAdmitted[layout.bodyIndices[body]][wall] {\n'),
]
