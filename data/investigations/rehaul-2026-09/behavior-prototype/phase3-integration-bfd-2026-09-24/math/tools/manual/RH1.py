# RH1 (P3-H, design RH1): the 0.35 s minimum dwell of the squeeze, crush and cover returns is gone. Named HD1 HD6.
FILE = 'P3RetreatController.swift'
REPLACEMENTS = [
('        let dwell = s.retreatedDuration >= P3RetreatTiming.minimumDwell\n',
 '        let dwell = s.retreatedDuration >= 0.0\n'),
]
