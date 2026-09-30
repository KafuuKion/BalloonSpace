# RH17 (P3-H): the drive pushes with its cap whatever the predicted progress. Named C15.
FILE = 'World.swift'
REPLACEMENTS = [
('            term.force = min(max(reduced * lag / (h * h), 0.0), cap)\n',
 '            term.force = min(max(reduced * lag / (h * h), cap), cap)\n'),
]
