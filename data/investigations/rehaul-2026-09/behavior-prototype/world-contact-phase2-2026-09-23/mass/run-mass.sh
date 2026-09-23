#!/bin/bash
# I2 masses: 1.x standard-state construction of round and donut (standard keyframe = 2.x normal) and of the disc
# fixture by calculate-normal-mass.py, checked against a read-only 1.x oracle compiled from Sources/BalloonCore
# (unchanged) plus Oracle1xMass.swift. The deflated and max keyframes are compared too but not kept (not used by any run).
# I3 adds the standard keyframe of treble, notes, bunny, heart and rabbit-cookie.
set -euo pipefail

MASS="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(git -C "$MASS" rev-parse --show-toplevel)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-world-phase2/mass"
mkdir -p "$SCRATCH/module-cache"
swiftc -swift-version 5 -Onone -parse-as-library "$ROOT"/Sources/BalloonCore/*.swift "$MASS/Oracle1xMass.swift" \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/oracle" 2> "$SCRATCH/oracle-build.log"

compare() {  # python json, oracle json
  python3 - "$1" "$2" <<'PY'
import json, sys
p = json.load(open(sys.argv[1]))
o = json.load(open(sys.argv[2]))
pairs = [
    ("inertial_mass_kg", o["inertial_mass_kg"]),
    ("weight_mass_kg", o["latex_mass_kg"] + o["content_mass_kg"] - o["displaced_air_mass_kg"]),
    ("content_mass_kg", o["content_mass_kg"]),
    ("displaced_ambient_mass_kg", o["displaced_air_mass_kg"]),
    ("ambient_added_mass_kg", o["added_mass_kg"]),
    # The ratio that scales gravity (W34 and the runners read it from this file) against the oracle's weight/inertia.
    ("weight_to_inertia_ratio", (o["latex_mass_kg"] + o["content_mass_kg"] - o["displaced_air_mass_kg"]) / o["inertial_mass_kg"]),
]
worst = max(abs(p[k] - v) / abs(v) for k, v in pairs)
fields = " ".join(f"{k}={p[k]:.12e}/{v:.12e}" for k, v in pairs)
print(f"{p['source']} keyframe={p['keyframe']} ratio={p['weight_to_inertia_ratio']:.12f} worstRelative={worst:.2e} {fields}"
      f" oracleVertexGravityMass={o['vertex_gravity_mass_kg']:.12e} oracleVertexBuoyancyMass={o['vertex_buoyancy_mass_kg']:.12e}")
if worst > 1e-12:
    sys.exit(f"python and 1.x oracle differ: {worst}")
PY
}

LOG="$MASS/oracle-compare.log"
: > "$LOG"
for shape in round donut; do
  for keyframe in standard deflated max; do
    out="$MASS/$shape-$keyframe-mass.json"
    [ "$keyframe" = standard ] || out="$SCRATCH/$shape-$keyframe-mass.json"
    python3 "$MASS/calculate-normal-mass.py" "$shape" --keyframe "$keyframe" --out "$out" > /dev/null
    "$SCRATCH/oracle" "$ROOT/Resources/meshes/$shape.balloonmesh" "$keyframe" > "$SCRATCH/oracle-$shape-$keyframe.json"
    compare "$out" "$SCRATCH/oracle-$shape-$keyframe.json" >> "$LOG"
  done
done
# I3: the standard keyframe of the other five shapes (used by the seven-shape runs).
for shape in treble notes bunny heart rabbit-cookie; do
  out="$MASS/$shape-standard-mass.json"
  python3 "$MASS/calculate-normal-mass.py" "$shape" --out "$out" > /dev/null
  "$SCRATCH/oracle" "$ROOT/Resources/meshes/$shape.balloonmesh" standard > "$SCRATCH/oracle-$shape-standard.json"
  compare "$out" "$SCRATCH/oracle-$shape-standard.json" >> "$LOG"
done
python3 "$MASS/calculate-normal-mass.py" disc --radius 0.018 --count 24 > /dev/null
"$SCRATCH/oracle" disc 0.018 24 > "$SCRATCH/oracle-disc.json"
compare "$MASS/disc-0.018-24-mass.json" "$SCRATCH/oracle-disc.json" >> "$LOG"
cat "$LOG"
