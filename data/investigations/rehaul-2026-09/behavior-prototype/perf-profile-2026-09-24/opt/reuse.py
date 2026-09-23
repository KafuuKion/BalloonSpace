#!/usr/bin/env python3
"""Optimization prototype R (perf profile 2026-09-24): reuse the accepted line-search assembly as the next Newton system.

World.solveIsland assembles the full island system at every line-search trial and keeps only its energy; the next outer
iteration then assembles the same function at the same accepted positions again. Here the line search keeps the whole
assembly of the accepted trial and the next outer iteration uses it instead of re-assembling. assemble is a pure
function of (layout, positions, substepStart, inertialTarget, h, external), all unchanged between the two calls, so the
Newton system is bit-identical. Outputs must be bit-identical to the unchanged sources.
Usage: reuse.py <dir>
"""
import sys

directory = sys.argv[1]


def replace_once(text, old, new, label):
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"{label}: expected 1 match, found {count}")
    return text.replace(old, new)


path = f"{directory}/World.swift"
w = open(path).read()
w = replace_once(w, """        var stopReason: WorldStopReason = .completed
        for outerIteration in 0..<configuration.outerIterationBudget {
            let cpuStarted = clock()
            let (system, counts) = assemble(layout: layout, positions: positions, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external)
""", """        var stopReason: WorldStopReason = .completed
        // Full assembly of the accepted line-search trial, which is the Newton system of the next outer iteration.
        var carried: (system: GlobalEnergySystem, counts: WorldContactCounts)?
        for outerIteration in 0..<configuration.outerIterationBudget {
            let cpuStarted = clock()
            let (system, counts) = carried ?? assemble(layout: layout, positions: positions, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external)
            carried = nil
""", "outer assembly")
w = replace_once(w, """            var acceptedEnergy = system.energy
            while acceptedScale >= Double.ulpOfOne {
                let trial = zip(positions, displacements).map { $0 + $1 * acceptedScale }
                let trialEnergy = energy(trial)
                if trialEnergy.isFinite && trialEnergy < system.energy {
                    acceptedPositions = trial
                    acceptedEnergy = trialEnergy
                    break
                }
                acceptedScale *= 0.5
            }
""", """            var acceptedEnergy = system.energy
            var acceptedAssembly: (system: GlobalEnergySystem, counts: WorldContactCounts)?
            while acceptedScale >= Double.ulpOfOne {
                let trial = zip(positions, displacements).map { $0 + $1 * acceptedScale }
                let trialAssembly = assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external)
                let trialEnergy = trialAssembly.system.energy
                if trialEnergy.isFinite && trialEnergy < system.energy {
                    acceptedPositions = trial
                    acceptedEnergy = trialEnergy
                    acceptedAssembly = trialAssembly
                    break
                }
                acceptedScale *= 0.5
            }
""", "line search")
w = replace_once(w, """            positions = acceptedPositions
            record(acceptedPositions)
        }
        return finish(stopReason, outerDiagnostics)""", """            positions = acceptedPositions
            record(acceptedPositions)
            carried = acceptedAssembly
        }
        return finish(stopReason, outerDiagnostics)""", "carry")
open(path, "w").write(w)
print("reuse applied", directory)
