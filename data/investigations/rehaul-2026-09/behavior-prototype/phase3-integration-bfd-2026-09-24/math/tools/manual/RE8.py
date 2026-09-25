# RE8 (P3-E1): the per-particle inertial target uses the body ratio W/M instead of m_w,i/m_i (no torque of the knot latex;
# ratios[i] stays read so the build keeps no unused value). Named E3.
FILE = 'World.swift'
REPLACEMENTS = [
('+ gravity * ratios[i] * (h * h)', '+ gravity * (0.0 * ratios[i] + cell.weightRatio) * (h * h)'),
]
