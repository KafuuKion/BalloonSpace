# W71: removing the orientation hold books no switched energy (-E_OH(x0) left out of handWork).
FILE = "World.swift"
REPLACEMENTS = [("""                let before = hands.committedOrientation[b]?.energy(x0[b], target: hands.committedOrientationTarget[b]) ?? 0.0
                work += after - before""",
                 """                let before = hands.committedOrientation[b]?.energy(x0[b], target: hands.committedOrientationTarget[b]) ?? 0.0
                if hands.orientation[b] != nil { work += after - before }""")]
