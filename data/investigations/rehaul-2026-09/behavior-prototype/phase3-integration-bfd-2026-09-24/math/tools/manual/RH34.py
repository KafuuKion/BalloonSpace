# RH34 (P3-H follow-up, independent review F3): the hold target keeps V*'s component into the ground of a ball touching it
# (a window still descending at the retreat presses the ball into the ground for the window). Named HD7.
FILE = 'World.swift'
REPLACEMENTS = [
('                if let ground = configuration.ground, rigid.velocity.y < 0.0,\n',
 '                if let ground = configuration.ground, rigid.velocity.y < -Double.infinity,\n'),
]
