# W68: D_w ten times too strong (k_w = 6/s instead of 0.6/s in the coefficient rate I0 / h).
FILE = "Kernel.swift"
REPLACEMENTS = [("return RigidRotationDrag(jacobian: jacobian, q: q, coefficient: rate * inertia / h, inertia: inertia)",
                 "return RigidRotationDrag(jacobian: jacobian, q: q, coefficient: 10.0 * rate * inertia / h, inertia: inertia)")]
