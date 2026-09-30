# P3-E1 review: an accreting particle loses the right momentum, but only half its kinetic loss is booked. Named E5.
FILE = 'World.swift'
REPLACEMENTS = [
('                loss += kinetic * (1.0 - m0 / m1)',
 '                loss += 0.5 * kinetic * (1.0 - m0 / m1)'),
]
