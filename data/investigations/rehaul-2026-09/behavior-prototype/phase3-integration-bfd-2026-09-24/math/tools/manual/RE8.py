# RE8 (P3-E1): the per-particle inertial target uses the body ratio W/M instead of m_w,i/m_i (no torque of the knot latex). Named E3.
FILE = 'World.swift'
REPLACEMENTS = [
('+ gravity * ratios[i] * (h * h)', '+ gravity * cell.weightRatio * (h * h)'),
]
