# RH6 (P3-H, design RH6): H3 expects the kinetic energy after the switch to come from releaseEnergy (at most |releaseEnergy|); the correct implementation fails it. Named HD1.
FILE = 'WorldTests.swift'
REPLACEMENTS = [
('    try expect(dropAtPeak >= peakGain && peakGain >= 10.0 * abs(releaseBooked),\n',
 '    try expect(dropAtPeak >= peakGain && peakGain <= abs(releaseBooked),\n'),
]
