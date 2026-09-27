#!/usr/bin/env python3
"""Rebase 19 historical red mutations onto the C2/G integrated World sources."""

from difflib import unified_diff
from pathlib import Path


PROTOTYPE = Path(__file__).resolve().parents[2]
REGISTRY = PROTOTYPE / "phase3-integration-bfd-2026-09-24/math"


def replace_once(source: str, before: str, after: str, name: str) -> str:
    count = source.count(before)
    if count != 1:
        raise RuntimeError(f"{name}: expected one source anchor, found {count}: {before!r}")
    return source.replace(before, after, 1)


def scoped(source: str, start: str, end: str, before: str, after: str, name: str) -> str:
    a = source.index(start)
    b = source.index(end, a + len(start))
    section = source[a:b]
    return source[:a] + replace_once(section, before, after, name) + source[b:]


def mutation(name: str, source: str) -> str:
    if name == "R1":
        return replace_once(source, "        addDirection(second, first)\n", "", name)
    if name == "R2":
        return scoped(source, "        func addDirection(_ source: Int, _ target: Int) {",
                      "            let excludedSources =", "target: layout.bodyTargets[target],",
                      "target: BoundaryIntegratedContact.TargetGraph(rings: layout.bodyRings[source] + layout.bodyRings[target], particleCount: layout.particleCount),", name)
    if name == "R4":
        return replace_once(source,
                            "            guard let found = seed.z else { return failure(seed.reason, iterate: x0, event: seed.failingEvent) }\n            z = found\n",
                            "            guard seed.z != nil else { return failure(seed.reason, iterate: x0, event: seed.failingEvent) }\n            z = x0\n", name)
    if name == "R8":
        return replace_once(source, "            for ring in rings {\n", "            for ring in rings where ring.role == .outer {\n", name)
    if name == "R19":
        return scoped(source, "    func earliestSpaceTimeEvent(", "    func particleOwner(",
                      "includeSameOwner: configuration.selfContact != .disabled, ownerPairAllowed: ccdOwnerFilter(layout: layout),",
                      "includeSameOwner: false, ownerPairAllowed: ccdOwnerFilter(layout: layout),", name)
    if name == "R31":
        return replace_once(source, "        diagnostic.resampleEnergy = resampleEnergy\n",
                            "        diagnostic.resampleEnergy = 0.0 * resampleEnergy\n", name)
    if name == "R78":
        source = replace_once(source, "                        acceptedAssembly = trialAssembly\n", "", name)
        return replace_once(source, "                    let trialEnergy = trialAssembly.system.energy\n",
                            "                    let trialEnergy = trialAssembly.system.energy\n                    if acceptedAssembly == nil { acceptedAssembly = trialAssembly }\n", name)
    if name == "R82":
        return replace_once(source, "        var solution = z.map { -$0 }\n        var multipliers =",
                            "        var solution = z.map { -$0 }\n        if !residualCheck { return SparseSolveResult(solution: solution, residualNorm: .nan, relativeResidual: .nan) }\n        var multipliers =", name)
    if name == "RA10":
        return replace_once(source, "kappa: mu * layout.bodySourceWeights[a][local] / (2.0 * h0),",
                            "kappa: mu * layout.bodySourceWeights[a][local] / h0,", name)
    if name == "RA14":
        return replace_once(source, "let frictionInputWork = diagnostics.ledger ? trial.frictionInputWork(friction, x1: x, external: frames1, h: h) : .nan",
                            "let frictionInputWork = diagnostics.ledger ? 0.0 : .nan", name)
    if name == "RA17":
        return replace_once(source, "let mu = Self.pairShearModulus(bodies[a].effectiveShearModulusMu2D, bodies[b].effectiveShearModulusMu2D)",
                            "let mu = 0.5 * (bodies[a].effectiveShearModulusMu2D + bodies[b].effectiveShearModulusMu2D)", name)
    if name == "RA21":
        return replace_once(source, "if acceptedPositions == nil && !friction.isEmpty && bindRows.isEmpty && direction.predicted == 0 && feasibilityScale == 1.0",
                            "if Double.pi < 3.0 && acceptedPositions == nil && !friction.isEmpty && bindRows.isEmpty && direction.predicted == 0 && feasibilityScale == 1.0", name)
    if name == "RC8":
        return scoped(source, "    func endStateViolation(", "    func particleOwner(",
                      "for b in bodies.indices where b > a && pairFilter.bodyAdmitted[a][b] {",
                      "for b in bodies.indices where b > a {", name)
    if name == "RC23":
        return scoped(source, "    func bodyPairBlock(", "    func bodyPairEnergy(",
                      "        if bodyContainsNonexemptVertex(source: a, target: b, positions: positions)\n            || bodyContainsNonexemptVertex(source: b, target: a, positions: positions) {\n            return (.materialContainment, nil)\n        }\n",
                      "", name)
    if name == "RX5":
        return replace_once(source, "frictionDissipation + handDissipation + (gas?.massAccretionLoss ?? 0.0)",
                            "frictionDissipation + (gas?.massAccretionLoss ?? 0.0)", name)
    if name == "RX9":
        return replace_once(source, "handDissipation + (gas?.massAccretionLoss ?? 0.0)",
                            "handDissipation", name)
    if name == "RX17":
        return replace_once(source, "let base = dragDissipation + materialDissipation + frictionDissipation",
                            "let base = materialDissipation + frictionDissipation", name)
    if name == "RH10":
        return replace_once(source, "let withDrive = separationDrives > 0 ? input + separationDriveWork : input",
                            "let withDrive = input", name)
    if name == "RH24":
        return replace_once(source, "(retreatHolds > 0 ? retreatHoldDissipation : 0.0)",
                            "(retreatHolds > 0 ? 0.0 : 0.0)", name)
    raise RuntimeError(f"unknown mutation {name}")


def main() -> None:
    names = "R1 R2 R4 R8 R19 R31 R78 R82 RA10 RA14 RA17 RA21 RC8 RC23 RX5 RX9 RX17 RH10 RH24".split()
    for name in names:
        path = "Kernel.swift" if name == "R82" else "World.swift"
        original = (PROTOTYPE / path).read_text()
        changed = mutation(name, original)
        if changed == original:
            raise RuntimeError(f"{name}: no change")
        diff = "".join(unified_diff(original.splitlines(keepends=True), changed.splitlines(keepends=True),
                                    fromfile=f"a/{path}", tofile=f"b/{path}", n=2))
        (REGISTRY / f"red-{name}.diff").write_text(diff)
        print(f"{name}: {path}")


if __name__ == "__main__":
    main()
