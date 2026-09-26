# RE11 (P3-E1, Q20 and Q21): the environment ramp uses the raw transition setting instead of max(0.5 s, setting). Named EM3.
FILE = 'World.swift'
REPLACEMENTS = [
('        let duration = gas.settings.effectiveTransitionDuration\n        if let density { channels.density.ramp',
 '        let duration = gas.settings.majorChangeTransitionDuration\n        if let density { channels.density.ramp'),
]
