# RH23 (P3-H follow-up, Q77): the rigid-mode hold never builds a term (the hold state is still started and committed). Named HD7.
FILE = 'World.swift'
REPLACEMENTS = [
('            if let term = WorldRetreatHoldTerm(body: b, state: bodies[b].kernel.state, x0: x0[b], hold: state, weight: weight, rate: hold.rate, h: h, deadzoneSpeed: hold.deadzoneSpeed) { terms.append(term) }\n',
 '            if let term = WorldRetreatHoldTerm(body: b, state: bodies[b].kernel.state, x0: x0[b], hold: state, weight: weight, rate: hold.rate, h: h, deadzoneSpeed: hold.deadzoneSpeed), Double.pi < 3.0 { terms.append(term) }\n'),
]
