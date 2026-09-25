# R33 (P3-B, inherited): gravity without the weight ratio in the inertial target. P3-E1 moved the target into
# World.inertialTarget(body:h:gravity:), so the removed line is its uniform-path return (the fault is the same: the Kernel
# target with the unscaled gravity; the per-particle path does not occur in the named gates).
FILE = 'World.swift'
REPLACEMENTS = [
('            return bodies[b].kernel.globalInertialTarget(h: h, gravity: gravity * weightRatio(body: b))\n',
 '            return bodies[b].kernel.globalInertialTarget(h: h, gravity: gravity)\n'),
]
