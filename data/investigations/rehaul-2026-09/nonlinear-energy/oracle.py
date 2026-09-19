#!/usr/bin/env python3
"""Independent analytic and finite-difference oracle for the Swift prototype."""

import argparse
import json
import math
import subprocess
import sys


def positive_piston_root(nrt: float, outside_pressure: float) -> float:
    mass = 2.0
    dt = 0.2
    spring = 30.0
    rest = 0.4
    predicted = 0.25
    a = mass / (dt * dt) + spring
    b = outside_pressure - mass * predicted / (dt * dt) - spring * rest
    return (-b + math.sqrt(b * b + 4.0 * a * nrt)) / (2.0 * a)


def triangle_area(position: list[float]) -> float:
    x0, y0, x1, y1, x2, y2 = position
    return 0.5 * ((x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0))


def triangle_energy(position: list[float]) -> float:
    area = triangle_area(position)
    volume = 1.3 * area**1.5
    return 0.8 * volume - 0.5 * math.log(volume)


def triangle_finite_difference(position: list[float]) -> list[float]:
    epsilon = 1e-6
    gradient = []
    for index in range(len(position)):
        plus = position.copy()
        minus = position.copy()
        plus[index] += epsilon
        minus[index] -= epsilon
        gradient.append((triangle_energy(plus) - triangle_energy(minus)) / (2.0 * epsilon))
    return gradient


def close(actual: float, expected: float, tolerance: float) -> bool:
    return math.isfinite(actual) and abs(actual - expected) <= tolerance


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--binary", required=True)
    parser.add_argument("--mode", choices=("frozen", "nonlinear"), required=True)
    arguments = parser.parse_args()

    completed = subprocess.run(
        [arguments.binary, "--mode", arguments.mode],
        check=True,
        capture_output=True,
        text=True,
    )
    payload = json.loads(completed.stdout)
    by_name = {case["name"]: case for case in payload["cases"]}

    checks: list[tuple[str, bool, str]] = []

    free = by_name["free-spring"]["values"]
    checks.append(("free spring", close(free["position"], -0.15, 1e-10) and free["balance"] < 1e-8,
                   f"x={free['position']:.15g}, balance={free['balance']:.3e}"))

    pressed = by_name["grab-spring-pressing-wall"]["values"]
    checks.append(("grab spring pressing wall", close(pressed["position"], 0.0, 1e-10)
                   and close(pressed["reaction"], 30.0, 1e-8)
                   and pressed["balance"] < 1e-8 and pressed["complementarity"] < 1e-10,
                   f"x={pressed['position']:.15g}, reaction={pressed['reaction']:.15g}, balance={pressed['balance']:.3e}"))

    released = by_name["grab-spring-releasing-wall"]["values"]
    checks.append(("grab spring releases wall", close(released["position"], 0.05, 1e-10)
                   and close(released["reaction"], 0.0, 1e-10)
                   and released["gap"] > 0 and released["balance"] < 1e-8,
                   f"x={released['position']:.15g}, reaction={released['reaction']:.15g}, gap={released['gap']:.3e}"))

    piston_expected = positive_piston_root(0.3, 1.2)
    piston = by_name["dry-gas-piston"]["values"]
    checks.append(("dry gas piston nonlinear equilibrium", close(piston["position"], piston_expected, 1e-9)
                   and piston["balance"] < 1e-8,
                   f"x={piston['position']:.15g}, expected={piston_expected:.15g}, balance={piston['balance']:.3e}"))

    wall = by_name["dry-gas-piston-wall"]["values"]
    free_root = positive_piston_root(0.3, 1.2)
    wall_expected = max(free_root, 0.36)
    wall_gradient = (2.0 / 0.2**2 + 30.0) * wall_expected + 1.2 - 2.0 * 0.25 / 0.2**2 - 30.0 * 0.4 - 0.3 / wall_expected
    wall_reaction = max(0.0, wall_gradient)
    checks.append(("dry gas piston wall complementarity", close(wall["position"], wall_expected, 1e-10)
                   and close(wall["reaction"], wall_reaction, 1e-8)
                   and wall["balance"] < 1e-8 and wall["complementarity"] < 1e-10,
                   f"x={wall['position']:.15g}, reaction={wall['reaction']:.15g}, expectedReaction={wall_reaction:.15g}, balance={wall['balance']:.3e}"))

    changed_expected = positive_piston_root(0.55, 2.1)
    changed = by_name["dry-gas-rebalanced-parameters"]["values"]
    checks.append(("changed nRT and outside pressure rebalance", close(changed["position"], changed_expected, 1e-9)
                   and changed["balance"] < 1e-8,
                   f"x={changed['position']:.15g}, expected={changed_expected:.15g}, balance={changed['balance']:.3e}"))

    triangle = by_name["triangle-nonlinear-volume"]
    position = [0.0, 0.0, 1.0, 0.0, 0.2, 0.8]
    fd = triangle_finite_difference(position)
    emitted = triangle["vector"]
    gradient_error = max(abs(a - b) for a, b in zip(emitted, fd))
    values = triangle["values"]
    checks.append(("triangle V=c*A^1.5 gradient and invariance", close(values["area"], 0.4, 1e-12)
                   and gradient_error < 1e-8
                   and abs(values["netForceX"]) < 1e-12
                   and abs(values["netForceY"]) < 1e-12
                   and abs(values["torque"]) < 1e-12,
                   f"gradientError={gradient_error:.3e}, net=({values['netForceX']:.3e},{values['netForceY']:.3e}), torque={values['torque']:.3e}"))

    zero = by_name["zero-moles-no-log"]["values"]
    checks.append(("zero moles bypass logarithm", close(zero["energy"], 1.7 * 0.42, 1e-12)
                   and close(zero["u"], 1.7, 1e-12)
                   and zero["k"] == 0 and zero["finite"] == 1,
                   f"U={zero['energy']:.15g}, u={zero['u']:.15g}, k={zero['k']:.1f}, finite={zero['finite']:.0f}"))

    passed = 0
    for name, okay, detail in checks:
        print(f"{'PASS' if okay else 'FAIL'} {name}: {detail}")
        passed += int(okay)
    failed = len(checks) - passed
    print(f"SUMMARY mode={arguments.mode} passed={passed} failed={failed}")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
