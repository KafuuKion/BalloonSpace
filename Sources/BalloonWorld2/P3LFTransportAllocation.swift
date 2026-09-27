import Foundation

/// Q82 one-step diagnostic. It couples the existing nonlinear region laws to independent conservative graph flux.
/// It does not replace P3LocalFillMap.allocate, its multi-substep protocol, or the production default.
struct P3LFTransportAllocation {
    struct Solution {
        let fill: [Double]
        let transport: P3LFTransportNetwork.Solution
        let sourcePressure: Double
        let iterations: Int
        let maximumStationarityResidual: Double
        let relativeAreaResidual: Double
    }

    let map: P3LocalFillMap
    let network: P3LFTransportNetwork

    /// All edges have the caller's diagnostic conductance. Physical geometry and viscosity calibration remains open.
    init(map: P3LocalFillMap, edgeConductance: Double) {
        self.map = map
        let edges = (0..<map.regionCount).flatMap { a in
            map.partition.adjacency[a].filter { $0 > a }.map {
                P3LFTransportNetwork.Edge(a: a, b: $0, conductance: edgeConductance)
            }
        }
        network = P3LFTransportNetwork(regionCount: map.regionCount, edges: edges)
    }

    /// Fixed deflated reference lumen: slit conductance is proportional to width cubed / length. It remains positive
    /// while the visible shape is closed, and uses the same Q82 transport equations without an unmeasured time switch.
    init(map: P3LocalFillMap, referenceSlitScale: Double) {
        self.map = map
        let widthReference = map.partition.referenceWidth
        let widths = (0..<map.regionCount).map {
            P3LocalFillMap.regionWidth(map.laws[$0], widthStd: map.partition.widthStd[$0], fill: 0)
        }
        let edges = (0..<map.regionCount).flatMap { a in
            map.partition.adjacency[a].filter { $0 > a }.map { b in
                let relativeWidth = min(widths[a], widths[b]) / widthReference
                let relativeLength = max((map.partition.centroid[a] - map.partition.centroid[b]).length / widthReference, 0.01)
                return P3LFTransportNetwork.Edge(a: a, b: b,
                    conductance: referenceSlitScale * pow(relativeWidth, 3) / relativeLength)
            }
        }
        network = P3LFTransportNetwork(regionCount: map.regionCount, edges: edges)
    }

    /// Minimize the existing region energy, one-step implicit-area term and symmetric static-friction kink, plus
    /// graph transport dissipation, at a prescribed total area. This isolated trial omits legacy distance/front/trap
    /// premiums. An optional visible-shell front cost can be studied separately from the gas-flow graph.
    func solveOneInflationStep(from f0: [Double], targetArea: Double, source: P3LFSource,
                               h: Double = 1.0 / 240.0, shellFrontStep: Double = 0,
                               shellProgressRelay: Bool = false,
                               diagnosticMaterialAreaPressure: [Double]? = nil,
                               diagnosticFillBounds: [ClosedRange<Double>]? = nil,
                               diagnosticWarmStart: Solution? = nil) -> Solution? {
        let n = map.regionCount
        guard n > 1, f0.count == n, f0.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1 }),
              targetArea.isFinite, h.isFinite, h > 0 else { return nil }
        if let diagnosticMaterialAreaPressure {
            guard diagnosticMaterialAreaPressure.count == n,
                  diagnosticMaterialAreaPressure.allSatisfy(\.isFinite) else { return nil }
        }
        if let diagnosticFillBounds {
            guard diagnosticFillBounds.count == n,
                  diagnosticFillBounds.allSatisfy({ $0.lowerBound.isFinite && $0.upperBound.isFinite
                      && $0.lowerBound >= 0 && $0.upperBound <= 1 }) else { return nil }
        }
        if let diagnosticWarmStart {
            guard diagnosticWarmStart.transport.pressure.count == n,
                  diagnosticWarmStart.transport.pressure.allSatisfy(\.isFinite),
                  diagnosticWarmStart.sourcePressure.isFinite else { return nil }
        }
        // The graph solver's q is an area increment over this substep. A physical conductance C acting for h seconds
        // contributes q²/(2 C h), so its discrete conductance is C h. Keep the previously measured 1/240 s path as
        // the reference and opt into time scaling only for the Q82 refinement experiment.
        let activeNetwork: P3LFTransportNetwork
        if map.variant.q82TimeScaledTransport {
            let factor = h * 240.0
            guard factor.isFinite, factor > 0,
                  network.edges.allSatisfy({ ($0.conductance * factor).isFinite && $0.conductance * factor > 0 }) else {
                return nil
            }
            activeNetwork = P3LFTransportNetwork(regionCount: network.regionCount, edges: network.edges.map {
                .init(a: $0.a, b: $0.b, conductance: $0.conductance * factor)
            })
        } else { activeNetwork = network }
        let initialArea = map.allocatedArea(f0)
        let areaDifference = targetArea - initialArea
        guard areaDifference >= -1e-12 * max(1, abs(targetArea)) else { return nil }
        // A zero-supply rest can still redistribute area through the graph. Clamp only roundoff from the previous step.
        let supply = max(areaDifference, 0)
        let rawSource = map.sourceWeights(source)
        let sourceSum = rawSource.reduce(0, +)
        guard sourceSum > 0, sourceSum.isFinite else { return nil }
        let weights = rawSource.map { $0 / sourceSum }
        let F = map.globalFill(area: targetArea)
        let laws = map.laws(atGlobalFill: F)
        // Diagnostic only: +dE_material/dA raises the local area pressure. The production call passes nil.
        let originalOffset = map.returnOffsets(fills: f0, F: F, laws: laws)
        let offset = (0..<n).map { originalOffset[$0] - (diagnosticMaterialAreaPressure?[$0] ?? 0) }
        let friction = [Double](repeating: map.parameters.staticFriction, count: n)
        var risingCost = friction
        if shellFrontStep > 0 {
            // This is a frozen per-step skin-opening cost, separate from the gas flux. Closed narrow connectors can pass
            // gas, while the visible body front still pays for unopened upstream body material. The diagnostic step 0.08
            // is the previously tested body-front value, not a newly fitted transport parameter.
            let openness = (0..<n).map { laws[$0].openness(f0[$0]) }
            let strength = map.sourceStrength(source)
            var distance = [Double](repeating: .infinity, count: n)
            for k in 0..<n where rawSource[k] > 0 { distance[k] = -shellFrontStep * log(rawSource[k]) }
            var seen = [Bool](repeating: false, count: n)
            for _ in 0..<n {
                guard let u = (0..<n).filter({ !seen[$0] }).min(by: { distance[$0] < distance[$1] }),
                      distance[u].isFinite else { break }
                seen[u] = true
                let visibleProgress = shellProgressRelay ?
                    lfSmoothstep(laws[u].lambdaLinearFill(f0[u]), map.parameters.bodyProgressLow,
                                 map.parameters.bodyProgressHigh) : 0
                let passage = map.partition.isNeck[u] || map.partition.isWaist[u] ? 0 :
                    shellFrontStep * (1 - max(openness[u], strength[u], visibleProgress))
                for v in map.partition.adjacency[u] where distance[u] + passage < distance[v] {
                    distance[v] = distance[u] + passage
                }
            }
            let fade = map.fade(F)
            for k in 0..<n where !map.partition.isNeck[k] && !map.partition.isWaist[k] && distance[k].isFinite {
                risingCost[k] += fade * distance[k] * (1 - openness[k])
            }
        }
        let lower = [Double](repeating: 0, count: n)
        let upper = [Double](repeating: 1, count: n)
        let muh = map.mu.map { $0 * h }
        guard muh.allSatisfy({ $0.isFinite && $0 > 0 }),
              let baseline = map.solve(laws: laws, offset: offset, f0: f0, target: targetArea,
                                       cP: risingCost, cM: friction, lower: lower, upper: upper, muh: muh) else { return nil }
        let a0 = (0..<n).map { laws[$0].area.area(at: f0[$0]) }
        let baselineChange = (0..<n).map { laws[$0].area.area(at: baseline.0[$0]) - a0[$0] }
        guard let initialTransport = activeNetwork.solve(deltaArea: baselineChange, sourceWeights: weights) else { return nil }
        var laplacian = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        for edge in activeNetwork.edges {
            let g = edge.conductance
            laplacian[edge.a][edge.a] += g; laplacian[edge.b][edge.b] += g
            laplacian[edge.a][edge.b] -= g; laplacian[edge.b][edge.a] -= g
        }
        var unknown = diagnosticWarmStart.map {
            Array($0.transport.pressure.dropFirst()) + [$0.sourcePressure]
        } ?? (Array(initialTransport.pressure.dropFirst()) + [baseline.1])
        let scale = max(1, abs(supply), abs(targetArea))

        func response(_ k: Int, _ commonPressure: Double) -> (fill: Double, area: Double, derivative: Double) {
            let law = laws[k]
            let loBound = diagnosticFillBounds?[k].lowerBound ?? 0
            let hiBound = diagnosticFillBounds?[k].upperBound ?? 1
            let startPressure = law.pressure(f0[k]) - offset[k]
            let forcedRising = f0[k] < loBound
            let forcedFalling = f0[k] > hiBound
            let rising = forcedRising || (!forcedFalling && commonPressure > startPressure + risingCost[k] && f0[k] < hiBound)
            let falling = forcedFalling || (!forcedRising && commonPressure < startPressure - friction[k] && f0[k] > loBound)
            if !rising && !falling { return (f0[k], a0[k], 0) }
            let plus = rising
            let threshold = commonPressure + (plus ? -risingCost[k] : friction[k])
            func residual(_ fill: Double) -> Double {
                law.pressure(fill) - offset[k] + (law.area.area(at: fill) - a0[k]) / muh[k] - threshold
            }
            if residual(loBound) >= 0 { return (loBound, law.area.area(at: loBound), 0) }
            if residual(hiBound) <= 0 { return (hiBound, law.area.area(at: hiBound), 0) }
            var lo = loBound
            var hi = hiBound
            for _ in 0..<80 {
                let mid = 0.5 * (lo + hi)
                if mid <= lo || mid >= hi { break }
                if residual(mid) < 0 { lo = mid } else { hi = mid }
            }
            let fill = 0.5 * (lo + hi)
            let area = law.area.area(at: fill)
            let stiffness = law.pressureDerivative(fill) / law.area.derivative(at: fill) + 1 / muh[k]
            return (fill, area, stiffness > 0 ? 1 / stiffness : 0)
        }

        func evaluate(_ y: [Double]) -> (fill: [Double], area: [Double], slopes: [Double], residual: [Double], norm: Double) {
            let values = (0..<n).map { k in response(k, y[n - 1] + (k == 0 ? 0 : y[k - 1])) }
            let area = values.map(\.area)
            var residual = [Double](repeating: 0, count: n)
            for i in 1..<n {
                var flow = 0.0
                for j in 1..<n { flow += laplacian[i][j] * y[j - 1] }
                residual[i - 1] = flow + area[i] - a0[i] - weights[i] * supply
            }
            residual[n - 1] = area.reduce(0, +) - targetArea
            return (values.map(\.fill), area, values.map(\.derivative), residual,
                    residual.map(abs).max() ?? 0)
        }

        func linearStep(_ value: (fill: [Double], area: [Double], slopes: [Double], residual: [Double], norm: Double)) -> [Double]? {
            var rows = [[Double]](repeating: [Double](repeating: 0, count: n + 1), count: n)
            for i in 1..<n {
                for j in 1..<n { rows[i - 1][j - 1] = laplacian[i][j] + (i == j ? value.slopes[i] : 0) }
                rows[i - 1][n - 1] = value.slopes[i]
                rows[i - 1][n] = -value.residual[i - 1]
            }
            for j in 1..<n { rows[n - 1][j - 1] = value.slopes[j] }
            rows[n - 1][n - 1] = value.slopes.reduce(0, +)
            rows[n - 1][n] = -value.residual[n - 1]
            for column in 0..<n {
                guard let pivot = (column..<n).max(by: { abs(rows[$0][column]) < abs(rows[$1][column]) }),
                      abs(rows[pivot][column]) > 1e-15 else { return nil }
                if pivot != column { rows.swapAt(pivot, column) }
                let diagonal = rows[column][column]
                for row in (column + 1)..<n {
                    let factor = rows[row][column] / diagonal
                    rows[row][column] = 0
                    for c in (column + 1)...n { rows[row][c] -= factor * rows[column][c] }
                }
            }
            var step = [Double](repeating: 0, count: n)
            for column in (0..<n).reversed() {
                let sum = ((column + 1)..<n).reduce(rows[column][n]) { $0 - rows[column][$1] * step[$1] }
                step[column] = sum / rows[column][column]
            }
            return step.allSatisfy(\.isFinite) ? step : nil
        }

        var value = evaluate(unknown)
        if value.norm > 1e-12 * scale && value.slopes.allSatisfy({ $0 == 0 })
            && supply <= 1e-12 * scale {
            // At zero net input the old state may lie outside every shared static-friction band. The baseline graph
            // pressures can place every region on a flat response branch, leaving the Newton area row singular.
            // Start at the midpoint of the incompatible static bands with zero graph pressure: at least one region
            // must rise and one must fall, while the equations and the acceptance tolerance remain unchanged.
            let low = (0..<n).filter { f0[$0] > 0 }.map {
                laws[$0].pressure(f0[$0]) - offset[$0] - friction[$0]
            }.max() ?? -.infinity
            let high = (0..<n).filter { f0[$0] < 1 }.map {
                laws[$0].pressure(f0[$0]) - offset[$0] + risingCost[$0]
            }.min() ?? .infinity
            if low.isFinite && high.isFinite && low > high {
                unknown = [Double](repeating: 0, count: n - 1) + [0.5 * (low + high)]
                value = evaluate(unknown)
            }
        }
        var iteration = 0
        for index in 0..<50 {
            if value.norm <= 1e-12 * scale { break }
            guard let direction = linearStep(value) else {
                if ProcessInfo.processInfo.environment["P3LF_Q82_DEBUG"] == "1" {
                    let staticLow = (0..<n).filter { f0[$0] > 0 }.map { laws[$0].pressure(f0[$0]) - offset[$0] - friction[$0] }.max() ?? -.infinity
                    let staticHigh = (0..<n).filter { f0[$0] < 1 }.map { laws[$0].pressure(f0[$0]) - offset[$0] + risingCost[$0] }.min() ?? .infinity
                    print("Q82 solve failure: singular Newton system F=\(F) iteration=\(index) residual=\(value.norm) active=\(value.slopes.filter { $0 > 0 }.count) slopeSum=\(value.slopes.reduce(0,+)) supply=\(supply) staticBand=\(staticLow)..\(staticHigh)")
                }
                return nil
            }
            var fraction = 1.0
            var accepted = false
            while fraction >= 1.0 / 4096.0 {
                let trial = zip(unknown, direction).map { $0 + fraction * $1 }
                let next = evaluate(trial)
                // A strictly smaller residual can still land with every region stuck at its friction kink. Then the
                // area row has zero derivative and the next Newton system is singular although nearby active trials exist.
                if next.norm.isFinite && next.norm < value.norm
                    && (next.norm <= 1e-12 * scale || next.slopes.contains(where: { $0 > 0 })) {
                    unknown = trial; value = next; accepted = true; break
                }
                fraction *= 0.5
            }
            if !accepted {
                if ProcessInfo.processInfo.environment["P3LF_Q82_DEBUG"] == "1" {
                    print("Q82 solve failure: no decreasing Newton trial F=\(F) iteration=\(index) residual=\(value.norm) stepMax=\(direction.map(abs).max() ?? 0)")
                }
                return nil
            }
            iteration = index + 1
        }
        guard value.norm <= 1e-12 * scale else {
            if ProcessInfo.processInfo.environment["P3LF_Q82_DEBUG"] == "1" {
                print("Q82 solve failure: iteration cap F=\(F) residual=\(value.norm)")
            }
            return nil
        }
        let change = (0..<n).map { value.area[$0] - a0[$0] }
        guard let transport = activeNetwork.solve(deltaArea: change, sourceWeights: weights) else { return nil }
        return Solution(fill: value.fill, transport: transport, sourcePressure: unknown[n - 1],
                        iterations: iteration, maximumStationarityResidual: value.norm,
                        relativeAreaResidual: abs(value.residual[n - 1]) / targetArea)
    }
}
