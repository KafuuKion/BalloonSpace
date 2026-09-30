# RD31 (P3-D1, inherited): the inertial target takes the body's constant weight ratio instead of the gas one. P3-E1 moved
# the target into World.inertialTarget(body:h:gravity:), so the changed line is its uniform-path return (same fault).
FILE = 'World.swift'
REPLACEMENTS = [
('            return bodies[b].kernel.globalInertialTarget(h: h, gravity: gravity * weightRatio(body: b))\n',
 '            return bodies[b].kernel.globalInertialTarget(h: h, gravity: gravity * bodies[b].weightRatio)\n'),
]
