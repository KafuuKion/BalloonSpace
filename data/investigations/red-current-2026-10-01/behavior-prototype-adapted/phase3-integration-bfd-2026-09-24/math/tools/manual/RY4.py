# W69: D_w lever arms from the origin instead of the x0 mass centroid (the torque drag gets a net force).
FILE = "Kernel.swift"
REPLACEMENTS = [("            let r = substepStart[p] - centroid\n", "            let r = substepStart[p]\n")]
