# RH25 (P3-H follow-up, Q77): the hold's dissipation row books the potential difference E_hold(x1) - E_hold(x0) instead
# of grad E_hold(x1).(x1 - x0) (half of it for a target near zero). Named HD7.
FILE = 'World.swift'
REPLACEMENTS = [
('        let holdDissipation = diagnostics.ledger ? holdTerms.reduce(0.0) { $0 + $1.dissipation(x[$1.body]) } : .nan\n',
 '        let holdDissipation = diagnostics.ledger ? holdTerms.reduce(0.0) { $0 + $1.energy(x[$1.body]) - $1.energy(x0[$1.body]) } : .nan\n'),
]
