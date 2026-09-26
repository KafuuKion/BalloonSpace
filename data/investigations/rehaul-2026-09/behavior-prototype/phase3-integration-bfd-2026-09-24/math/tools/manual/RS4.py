# P3-F RS4: capture when the ramp crosses s_f, and use instantaneous k_r while descending. Killed by S3a; S3 sustained volume also targets it.
FILE = 'World.swift'
CONTEXT = 1
REPLACEMENTS = [
('            captureSoftnessSnapshot(body: body)\n', '            // Wrong: postpone the snapshot until the ramp crosses s_f.\n'),
('            let response = value(inputs.softnessResponseRatios[b])\n',
 '            let response = P3SoftnessResponse.responseTensionRatio(softnessValue)\n'),
('            softness[b].value = softnessValue\n',
 '            if softnessValue < P3SoftnessResponse.freezeThreshold && softness[b].snapshot == nil { captureSoftnessSnapshot(body: b) }\n            softness[b].value = softnessValue\n'),
]
