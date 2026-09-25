# RH7 (P3-H): deferred window pairs carry no E_sep in the energy (their switches are still booked). Named HD5 C16.
FILE = 'World.swift'
REPLACEMENTS = [
('        return (first..<externalCount).filter { !pairAdmitted[b][$0] && externalPairFilter(body: b, external: $0, pairFilter) }\n',
 '        return (first..<externalCount).filter { _ in false }\n'),
]
