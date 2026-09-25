# RH11 (P3-H): the drive direction points from b to a (it pushes the pair together). Named C13 C14 C15.
FILE = 'World.swift'
REPLACEMENTS = [
('            let direction = delta.length > drive.coincidence ? delta / delta.length : Vec2(x: 0.0, y: 1.0)\n',
 '            let direction = delta.length > drive.coincidence ? delta / -delta.length : Vec2(x: 0.0, y: 1.0)\n'),
]
