# RH8 (P3-H, Q64 reversed): the cover retreat also needs the squeeze threshold, as in 1.x. Named HD6.
FILE = 'P3RetreatController.swift'
REPLACEMENTS = [
('            let covered = engulfer != nil\n',
 '            let covered = engulfer != nil && s.lastSqueeze >= settings.squeezeThreshold\n'),
]
