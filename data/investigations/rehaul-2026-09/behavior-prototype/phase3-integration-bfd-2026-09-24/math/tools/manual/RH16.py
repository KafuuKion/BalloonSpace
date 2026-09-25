# RH16 (P3-H): the drive cap leaves out the weights (F_d = F_sep only). Named C15.
FILE = 'World.swift'
REPLACEMENTS = [
('            let cap = drive.baseForce + drive.weightFactor * (abs(massA * gravity.length * weightRatio(body: a)) + abs(massB * gravity.length * weightRatio(body: b)))\n',
 '            let cap = drive.baseForce + 0.0 * drive.weightFactor * (abs(massA * gravity.length * weightRatio(body: a)) + abs(massB * gravity.length * weightRatio(body: b)))\n'),
]
