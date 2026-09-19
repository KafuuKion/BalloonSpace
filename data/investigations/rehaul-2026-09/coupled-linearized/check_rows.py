from pathlib import Path
import subprocess
import tempfile

root = Path.cwd()
source = root / 'data/investigations/rehaul-2026-09/coupled-linearized/ConstraintRows.swiftfrag'
# 用独立解析解检验惯性、柔度、接触互补；不读产品求解器输出作预期。
checks = r'''
let spring = PrototypeRow(kind: "spring", entries: [(0, Vector2(x: 1, y: 0))], c: 0.1, compliance: 0.01, unilateral: false)
var free = PrototypeRowSystem(masses: [1], rows: [spring], dt: 0.1)
for _ in 0..<16 { free.sweep() }
// x_pred=-0.1、x_rest=-0.2、m=1、dt=.1、k=100，后向欧拉解析解x=-.15。
let actual = -0.1 + free.displacement[0].x
print("free spring x=\(actual), analytic=-0.15")
if abs(actual + 0.15) > 1e-12 { exit(1) }
let wall = PrototypeRow(kind: "contact", entries: [(0, Vector2(x: -1, y: 0))], c: 0.1, compliance: 0, unilateral: true)
var contact = PrototypeRowSystem(masses: [1], rows: [spring, wall], dt: 0.1)
for _ in 0..<64 { contact.sweep() }
let contactX = -0.1 + contact.displacement[0].x
print("contact x=\(contactX), analytic=0, lambda=\(contact.multipliers[1])")
if abs(contactX) > 1e-12 || contact.multipliers[1] > 0 || contact.residuals().max > 1e-12 { exit(2) }
let releasingSpring = PrototypeRow(kind: "spring", entries: [(0, Vector2(x: 1, y: 0))], c: -0.3, compliance: 0.01, unilateral: false)
var released = PrototypeRowSystem(masses: [1], rows: [releasingSpring, wall], dt: 0.1)
for _ in 0..<64 { released.sweep() }
let releasedX = -0.1 + released.displacement[0].x
print("released x=\(releasedX), analytic=0.05, lambda=\(released.multipliers[1])")
if abs(releasedX - 0.05) > 1e-12 || abs(released.multipliers[1]) > 1e-12 { exit(3) }
print("three analytic cases passed")
'''
with tempfile.TemporaryDirectory(prefix='balloon-row-analytic-') as directory:
    p = Path(directory)
    text = (root / 'Sources/BalloonCore/Geometry.swift').read_text() + '\n' + (root / 'Sources/BalloonCore/GeometryExtras.swift').read_text() + '\n' + source.read_text() + '\n' + checks
    (p/'main.swift').write_text(text)
    subprocess.run(['swiftc', '-O', '-module-cache-path', '/private/tmp/balloon-solver-module-cache', str(p/'main.swift'), '-o', str(p/'check')], check=True)
    result = subprocess.run([str(p/'check')], check=False)
    raise SystemExit(result.returncode)
