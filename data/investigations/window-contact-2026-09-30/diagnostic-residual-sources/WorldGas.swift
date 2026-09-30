import Foundation

// Phase 3 batch P3-D1: single-cell gas bookkeeping of the World (design docs/handoff/v2-world-phase3-design-2026-09-23.md
// D.2, D.3 and the J row P3-D1). Pure data and functions; the World hooks live in World.swift (MARK "Phase 3 D1").
// Compiled together with Kernel.swift (Vec2) and P3GasMediumMath.swift (P3FillMap, P3ChamberResponse, P3LatexLaw).
// The donut's six legacy sectors remain material regions inside one 2.x gas cell; transfer between separate gas cells is
// not used. The types keep one cell per body but carry per-region data and vented amounts. Q80 adds species composition to the
// single cell; liquid inputs remain deferred while the liquid-volume field preserves a later coexistence path.

// MARK: Asset registration (port of 1.x MeshInstantiation.makeRegions and GasNetwork.init, with Q63 donut aggregation)

/// The fields of a `.balloonmesh` file the gas registration reads (the probe adapter does not decode chambers).
struct GasMeshFile: Decodable {
    struct Point: Decodable { let x: Double; let y: Double }
    struct Loop: Decodable { let start: Int; let count: Int }
    struct Keyframes: Decodable { let deflated: [Point]; let standard: [Point]; let max: [Point] }
    struct Chamber: Decodable {
        let name: String
        let kind: String
        let vertexIDs: [Int]
        let lambdaStd: Double
        let thicknessScale: Double?
        let maxLambdaFraction: Double?
    }
    struct Throat: Decodable {
        let name: String
        let isNozzle: Bool
        let vertexIDs: [Int]
        let lambdaStd: Double
        let thicknessScale: Double?
    }
    struct Nozzle: Decodable {
        let knot: [Int]
        let lips: [Int]
        let regionName: String
        let vertices: [Int]
    }
    let shape: String
    let vertexCount: Int
    let loops: [Loop]
    let keyframes: Keyframes
    let chambers: [Chamber]
    let throats: [Throat]
    var nozzle: Nozzle? = nil
    /// SSF-Q67 assets: the Q67 neck term of the max key frame (M_SSF = max - maxNeckDisplacement); absent in legacy and
    /// decision-274 round-2 assets.
    var maxNeckDisplacement: [Point]? = nil
}

enum WorldGasRegistrationError: Error, Equatable {
    /// Only the six equal-law donut sectors have a defined single-cell aggregation. Other multi-chamber assets are deferred.
    case multipleChambers(count: Int)
    case invalidAsset(String)
}

/// 1.x constants of the gas side (PhysicsConstants, BalloonCalibration, GasEnvironment.standardAir, SolverOptions).
enum WorldGasConstants {
    static let molarMassAir = 28.97e-3 // kg/mol
    static let latexMass = 2.8e-3 // kg, BalloonCalibration
    static let addedMassCoefficient = 0.5 // 1.x addedMassCoefficientSphere
    static let blobVolumeCoefficient = 4.0 / (3.0 * Double.pi.squareRoot()) // 1.x areaToVolumeCoefficient
    static let waterDensity = 998.21 // kg/m^3, 1.x PhysicsConstants.waterDensity (Region.liquidMass)
    static var standardAirDensity: Double {
        P3GasConstants.standardAtmosphere * molarMassAir / (P3GasConstants.gasConstant * P3GasConstants.temperature)
    }
}

/// One 1.x region (chamber or throat) of a registered body, with the constants of the 1.x construction and its signed
/// area along the author raw keyframe path (the path the Kernel inflation reference interpolates).
struct WorldGasRegion: Sendable {
    let name: String
    let isThroat: Bool
    let isNozzle: Bool
    let vertexIDs: [Int]
    /// A_std (1.x `Region.standardArea`, signed shoelace on the standard frame).
    let standardArea: Double
    let lambdaStd: Double
    let deflatedArea: Double
    /// l0 = sum of the region's own membrane edges divided by lambda_std (closing chords are not membrane).
    let perimeter0: Double
    let thicknessScale: Double
    let volumeModel: P3VolumeModel
    let area: P3KeyframeAreaCurve

    func volume(fill: Double) -> Double {
        let a = area.area(at: fill)
        switch volumeModel {
        case let .blob(coefficient): return coefficient * pow(max(a - deflatedArea, 0.0), 1.5)
        case let .tube(length):
            let d = max(a - deflatedArea, 0.0)
            return Double.pi / 2.0 * d * d / length
        }
    }
}

/// Asset nozzle indices and membrane edges. The closing chord of the throat is omitted from its perimeter, as in 1.x.
struct WorldGasNozzle: Sendable {
    let knot: (Int, Int)
    let lips: (Int, Int)
    let regionIndex: Int
    let membraneEdges: [(Int, Int)]

    func flow(cell: WorldGasCell, settings: WorldGasSettings, positions: [Vec2], h: Double) -> WorldGasNozzleFlow? {
        guard h > 0.0, !membraneEdges.isEmpty else { return nil }
        let region = cell.registration.regions[regionIndex]
        let pressure = cell.map.state(moles: cell.moles).pressure
        let dp = pressure - settings.ambientPressure
        guard dp > 0.0, pressure > 0.0 else { return nil }
        let density = pressure * cell.molarMass / settings.rt
        guard density > 0.0 else { return nil }
        let lipMid = (positions[lips.0] + positions[lips.1]) * 0.5
        let knotMid = (positions[knot.0] + positions[knot.1]) * 0.5
        let direction = lipMid - knotMid
        let axis = direction.length > 1e-12 ? direction / direction.length : Vec2(x: 0.0, y: -1.0)
        let width = (positions[lips.0] - positions[lips.1]).length
        let area = abs(PolygonArea.signed(positions, region.vertexIDs))
        let perimeter = membraneEdges.reduce(0.0) { $0 + (positions[$1.0] - positions[$1.1]).length }
        let floor = 0.1 * Double.pi * abs(region.standardArea) / max(region.perimeter0 * region.lambdaStd, 1e-9)
        let depth = max(Double.pi * max(area, 1e-9) / max(perimeter, 1e-9), floor)
        let orifice = Double.pi * width * depth / 4.0
        let speed = sqrt(2.0 * dp / density)
        let moles = cell.tied ? 0.0 : -0.6 * orifice * speed * pressure / settings.rt * h
        guard speed.isFinite, moles.isFinite else { return nil }
        return WorldGasNozzleFlow(origin: lipMid, axis: axis, speed: speed, diameter: sqrt(4.0 * orifice / Double.pi), openOutflow: moles)
    }
}

/// Piece-start frozen nozzle quantities. Negative `openOutflow` is the prescribed gas input over the piece.
struct WorldGasNozzleFlow: Equatable, Sendable {
    let origin: Vec2
    let axis: Vec2
    let speed: Double
    let diameter: Double
    let openOutflow: Double
}

/// Uniform piece-start jet force. Its mass shares give every free particle the same acceleration.
struct WorldGasJetTerm: Sendable {
    let body: Int
    let force: Vec2
    let mass: Double
    let shares: [(particle: Int, share: Double)]
    let flow: WorldGasNozzleFlow

    init?(body: Int, input: WorldGasPieceInput?, cell: WorldGasCell, state: ParticleState, h: Double) {
        guard let input, let flow = input.nozzleFlow, input.vented > 0.0, flow.speed > 0.0, h > 0.0 else { return nil }
        let free = state.inverseMasses.indices.filter { state.inverseMasses[$0] > 0.0 }
        let mass = free.reduce(0.0) { $0 + 1.0 / state.inverseMasses[$1] }
        guard mass > 0.0 else { return nil }
        self.body = body
        self.flow = flow
        force = -flow.axis * (input.vented * cell.molarMass * flow.speed / h)
        self.mass = mass
        shares = free.map { ($0, 1.0 / state.inverseMasses[$0] / mass) }
    }

    func work(start: [Vec2], end: [Vec2]) -> Double {
        shares.reduce(0.0) { $0 + $1.share * Vec2.dot(force, end[$1.particle] - start[$1.particle]) }
    }

    /// 1.x half-angle cone sampled at the committed piece start, with its axial speed falling after six diameters.
    func airVelocity(at point: Vec2) -> Vec2 {
        let r = point - flow.origin
        let axial = Vec2.dot(r, flow.axis)
        guard axial > 1e-6, flow.diameter > 0.0 else { return .zero }
        let lateral = (r - flow.axis * axial).length
        guard lateral <= axial * tan(15.0 * Double.pi / 180.0) else { return .zero }
        return flow.axis * (flow.speed * min(1.0, 6.0 * flow.diameter / axial))
    }
}

/// Gas registration of one 2.x cell: the 1.x regions are retained for displaced volume, while the declared response
/// uses either its only chamber or the donut's full annulus (P3-M `P3ChamberResponse`); the cell target uses all loops.
/// and the 1.x limit moles for comparison. The fixed standard and limit moles n_std = N(0.5; s = 50, standard air,
/// V_L = 0) and n_max = N(1; same) are properties of `response` (C14), independent of the current conditions.
struct WorldGasRegistration: Sendable {
    let shape: String
    let regions: [WorldGasRegion]
    let chamberIndex: Int
    let response: P3ChamberResponse
    /// 1.x `GasNetwork.maxMolesPerChamber` (lambda = maxLambdaFraction * lambda_max), reported next to n_max = N(1).
    let limitMoles1x: Double
    let latexMass: Double
    /// Donut keeps its six legacy sector regions for displaced-volume accounting, but its 2.x gas cell is one annulus.
    var chamberLoops: [[Int]]? = nil
    /// P3-E1: nozzle vertices of the asset (empty for a fixture without a nozzle); a material triangle whose three vertices
    /// all lie in this set is a knot triangle (latex factor kappa_knot, design E.2).
    var nozzleVertices: [Int] = []
    var nozzle: WorldGasNozzle? = nil

    var chamber: WorldGasRegion { regions[chamberIndex] }
    var standardMoles: Double { response.standardMoles }
    var limitMoles: Double { response.limitMoles }
    /// V_std = V(0.5) of the chamber (1.x `targetVolume(.standard)`), the liquid part of the occupancy.
    var standardVolume: Double { response.standardVolume }
    /// V(1) of the chamber, the liquid part of the occupancy of the limit form (n_max = N(1) is on the same path).
    var limitVolume: Double { response.volume(fill: 1.0) }

    /// Total region volume at the declared fill (chamber and every throat, 1.x models): the displaced ambient volume of the
    /// 1.x mass and buoyancy (`updateMasses` adds C_a rho V of every region; gravity lifts rho V).
    func regionVolume(fill: Double) -> Double { regions.reduce(0.0) { $0 + $1.volume(fill: fill) } }

    /// 1.x inertial mass latex + n M + rho_w V_L + C_a rho V (270 construction formula) and weight mass
    /// latex + n M + rho_w V_L - rho V (1.x `updateMasses`: gas and liquid content, added mass of every region).
    func masses(moles: Double, fill: Double, molarMass: Double, ambientDensity: Double, liquidVolume: Double = 0.0) -> (inertial: Double, weight: Double) {
        let volume = regionVolume(fill: fill)
        let content = moles * molarMass + liquidVolume * WorldGasConstants.waterDensity
        return (latexMass + content + WorldGasConstants.addedMassCoefficient * ambientDensity * volume,
                latexMass + content - ambientDensity * volume)
    }

    static func load(url: URL, law: P3LatexLaw = .calibrated) throws -> WorldGasRegistration {
        try make(file: JSONDecoder().decode(GasMeshFile.self, from: Data(contentsOf: url)), law: law)
    }

    static func make(file: GasMeshFile, law: P3LatexLaw = .calibrated) throws -> WorldGasRegistration {
        let donutSectors = file.shape == "donut" && file.chambers.count == 6
            && file.chambers.allSatisfy({ $0.kind == "ringSector" })
            && file.chambers.dropFirst().allSatisfy({
                $0.lambdaStd == file.chambers[0].lambdaStd
                    && ($0.thicknessScale ?? 1.0) == (file.chambers[0].thicknessScale ?? 1.0)
                    && ($0.maxLambdaFraction ?? 0.9) == (file.chambers[0].maxLambdaFraction ?? 0.9)
            })
        guard file.chambers.count == 1 || donutSectors else {
            throw WorldGasRegistrationError.multipleChambers(count: file.chambers.count)
        }
        let deflated = file.keyframes.deflated.map { Vec2(x: $0.x, y: $0.y) }
        let standard = file.keyframes.standard.map { Vec2(x: $0.x, y: $0.y) }
        let maxFrame = file.keyframes.max.map { Vec2(x: $0.x, y: $0.y) }
        guard deflated.count == file.vertexCount, standard.count == file.vertexCount, maxFrame.count == file.vertexCount else {
            throw WorldGasRegistrationError.invalidAsset("keyframe size")
        }
        // SSF-Q67 (local-fill design 2.13, gate LF0c): the pressure side reads the chamber area without the neck term
        var stretchMax: [Vec2]? = nil
        if let delta = file.maxNeckDisplacement {
            guard delta.count == file.vertexCount else { throw WorldGasRegistrationError.invalidAsset("maxNeckDisplacement size") }
            stretchMax = zip(maxFrame, delta).map { Vec2(x: $0.0.x - $0.1.x, y: $0.0.y - $0.1.y) }
        }
        // Ring successor and predecessor as 1.x SoftBalloon.init.
        var next = Array(repeating: -1, count: file.vertexCount)
        var prev = Array(repeating: -1, count: file.vertexCount)
        var loopOf = Array(repeating: -1, count: file.vertexCount)
        for (li, loop) in file.loops.enumerated() {
            for k in 0..<loop.count {
                let i = loop.start + k
                next[i] = loop.start + (k + 1) % loop.count
                prev[i] = loop.start + (k - 1 + loop.count) % loop.count
                loopOf[i] = li
            }
        }
        guard !next.contains(-1) else { throw WorldGasRegistrationError.invalidAsset("loops do not cover the vertices") }
        /// Membrane edges of a region polygon (1.x `SoftBalloon.init` edge ownership): i -> j along the ring, or the reversed
        /// traversal of a hole ring; closing chords are not membrane. Lengths on the standard frame.
        func membraneLengths(_ ids: [Int]) -> [Double] {
            var lengths: [Double] = []
            for k in 0..<ids.count {
                let i = ids[k], j = ids[(k + 1) % ids.count]
                if next[i] == j {
                    lengths.append((standard[j] - standard[i]).length)
                } else if prev[i] == j && loopOf[i] != 0 {
                    lengths.append((standard[i] - standard[j]).length)
                }
            }
            return lengths
        }
        func curve(_ ids: [Int]) -> P3KeyframeAreaCurve { P3KeyframeAreaCurve(deflated: deflated, normal: standard, max: maxFrame, loops: [ids]) }
        func perimeter0(_ lengths: [Double], lambda: Double) -> Double { lengths.map { $0 / lambda }.reduce(0.0, +) }
        func blob(standardArea: Double, deflatedArea: Double) -> P3VolumeModel {
            // 1.x Region.init: standardVolume = c A_std^1.5, volumeCoefficient = standardVolume / (A_std - A_defl)^1.5.
            let standardVolume = WorldGasConstants.blobVolumeCoefficient * pow(standardArea, 1.5)
            return .blob(coefficient: standardVolume / pow(standardArea - deflatedArea, 1.5))
        }
        let c = file.chambers[0]
        let allLoops = file.loops.map { Array($0.start..<($0.start + $0.count)) }
        let chamberCurve = donutSectors
            ? P3KeyframeAreaCurve(deflated: deflated, normal: standard, max: maxFrame, loops: allLoops)
            : curve(c.vertexIDs)
        let chamberArea = chamberCurve.area(at: 0.5)
        let chamberDeflated = chamberArea / (c.lambdaStd * c.lambdaStd)
        let chamberLengths = donutSectors
            ? file.chambers.flatMap { membraneLengths($0.vertexIDs) }
            : membraneLengths(c.vertexIDs)
        let chamberL0 = perimeter0(chamberLengths, lambda: c.lambdaStd)
        let chamberModel: P3VolumeModel = c.kind == "ringSector"
            ? .tube(standardMembraneLength: max(chamberL0 * c.lambdaStd, 1e-9))
            : blob(standardArea: chamberArea, deflatedArea: chamberDeflated)
        let chamberThickness = c.thicknessScale ?? 1.0
        var regions = file.chambers.map { sector -> WorldGasRegion in
            let sectorCurve = curve(sector.vertexIDs)
            let sectorArea = sectorCurve.area(at: 0.5)
            let sectorDeflated = sectorArea / (sector.lambdaStd * sector.lambdaStd)
            let sectorLengths = membraneLengths(sector.vertexIDs)
            let sectorL0 = perimeter0(sectorLengths, lambda: sector.lambdaStd)
            let sectorModel: P3VolumeModel = sector.kind == "ringSector"
                ? .tube(standardMembraneLength: max(sectorL0 * sector.lambdaStd, 1e-9))
                : blob(standardArea: sectorArea, deflatedArea: sectorDeflated)
            return WorldGasRegion(name: sector.name, isThroat: false, isNozzle: false, vertexIDs: sector.vertexIDs,
                                  standardArea: sectorArea, lambdaStd: sector.lambdaStd, deflatedArea: sectorDeflated,
                                  perimeter0: sectorL0, thicknessScale: sector.thicknessScale ?? 1.0,
                                  volumeModel: sectorModel, area: sectorCurve)
        }
        // Membrane pressure of the chamber at its lambda_std on the reference geometry (1.x membranePressure(atLambda:)).
        let lamStd = c.lambdaStd
        let chamberStandardPressure = lamStd <= 1 || chamberDeflated <= 0 ? 0.0
            : law.tension(lamStd) * chamberThickness * (chamberL0 * lamStd) / (chamberDeflated * lamStd * lamStd)
        for th in file.throats {
            let area = PolygonArea.signed(standard, th.vertexIDs)
            let lengths = membraneLengths(th.vertexIDs)
            var lambda = th.lambdaStd
            var thickness = th.thicknessScale ?? 1.0
            if !th.isNozzle && thickness == 1.0 && lambda > 1.0 {
                // 1.x decision 74: a non-nozzle throat (ear, foot) of thickness 1 gets the thickness that makes its
                // membrane pressure at lambda_std equal the chamber's standard pressure (it changes neither volume nor content).
                let deflatedArea = area / (lambda * lambda)
                let unit = law.tension(lambda) * (perimeter0(lengths, lambda: lambda) * lambda) / (deflatedArea * lambda * lambda)
                if unit > 0 && chamberStandardPressure > 0 { thickness = chamberStandardPressure / unit }
            }
            if th.isNozzle {
                // 1.x GasNetwork.init: the nozzle lambda_std is its equilibrium stretch at the chamber's standard pressure
                // (Region.lambdaAtStandardPressure with the current membrane length), then Region.resetLambdaStd.
                let membrane = lengths.reduce(0.0, +)
                let lam = Self.lambdaAtStandardPressure(chamberStandardPressure, standardArea: area, membraneLength: membrane,
                                                        thickness: thickness, law: law)
                if lam.isFinite && lam >= 1.0 { lambda = lam }
            }
            let deflatedArea = area / (lambda * lambda)
            regions.append(WorldGasRegion(
                name: th.name, isThroat: true, isNozzle: th.isNozzle, vertexIDs: th.vertexIDs, standardArea: area, lambdaStd: lambda,
                deflatedArea: deflatedArea, perimeter0: perimeter0(lengths, lambda: lambda), thicknessScale: thickness,
                volumeModel: blob(standardArea: area, deflatedArea: deflatedArea), area: curve(th.vertexIDs)
            ))
        }
        let response = P3ChamberResponse(
            chamberArea: chamberCurve,
            targetArea: P3KeyframeAreaCurve(deflated: deflated, normal: standard, max: maxFrame, loops: allLoops),
            deflatedArea: chamberDeflated, perimeter0: chamberL0, thicknessScale: chamberThickness, volumeModel: chamberModel, law: law,
            stretchArea: stretchMax.map { P3KeyframeAreaCurve(deflated: deflated, normal: standard, max: $0,
                                                              loops: donutSectors ? allLoops : [c.vertexIDs]) }
        )
        // 1.x maxMolesPerChamber: molesForEquilibrium at lambda = maxLambdaFraction * lambda_max on the reference geometry.
        let fraction = c.maxLambdaFraction ?? (c.kind == "ringSector" ? 0.9 : 0.985)
        let lamMax = fraction * law.lambdaMax
        let aMax = chamberDeflated * lamMax * lamMax
        let limit1x = (P3GasConstants.standardAtmosphere + response.membranePressure(area: aMax)) * response.volume(area: aMax) / P3GasConstants.rt
        var registration = WorldGasRegistration(shape: file.shape, regions: regions, chamberIndex: 0, response: response,
                                                limitMoles1x: limit1x, latexMass: WorldGasConstants.latexMass, nozzleVertices: file.nozzle?.vertices ?? [])
        registration.chamberLoops = donutSectors ? allLoops : nil
        if let raw = file.nozzle {
            guard raw.knot.count == 2, raw.lips.count == 2,
                  let regionIndex = regions.firstIndex(where: { $0.isNozzle && $0.name == raw.regionName }),
                  raw.vertices.allSatisfy({ $0 >= 0 && $0 < file.vertexCount }),
                  (raw.knot + raw.lips).allSatisfy({ $0 >= 0 && $0 < file.vertexCount }) else {
                throw WorldGasRegistrationError.invalidAsset("nozzle geometry")
            }
            let ids = regions[regionIndex].vertexIDs
            var edges: [(Int, Int)] = []
            for k in ids.indices {
                let a = ids[k], b = ids[(k + 1) % ids.count]
                if next[a] == b || (prev[a] == b && loopOf[a] != 0) { edges.append((a, b)) }
            }
            registration.nozzle = WorldGasNozzle(knot: (raw.knot[0], raw.knot[1]), lips: (raw.lips[0], raw.lips[1]),
                                                 regionIndex: regionIndex, membraneEdges: edges)
        }
        return registration
    }

    /// 1.x Region.lambdaAtStandardPressure: T(lambda) k_t = dp A_std / l_std by 48 bisection steps on [1, 0.98 lambda_max].
    static func lambdaAtStandardPressure(_ dp: Double, standardArea: Double, membraneLength: Double, thickness: Double, law: P3LatexLaw) -> Double {
        guard dp > 0, membraneLength > 0, thickness > 0 else { return 1.0 }
        let target = dp * standardArea / (membraneLength * thickness)
        var lo = 1.0, hi = law.lambdaMax * 0.98
        if law.tension(hi) <= target { return hi }
        for _ in 0..<48 {
            let mid = 0.5 * (lo + hi)
            if law.tension(mid) < target { lo = mid } else { hi = mid }
        }
        return 0.5 * (lo + hi)
    }
}

enum PolygonArea {
    /// 1.x PolygonMath.signedArea(of:indices:) in the same summation order.
    static func signed(_ positions: [Vec2], _ ids: [Int]) -> Double {
        if ids.count < 3 { return 0 }
        var a = 0.0
        for k in 0..<ids.count {
            let p = positions[ids[k]], q = positions[ids[(k + 1) % ids.count]]
            a += p.x * q.y - q.x * p.y
        }
        return 0.5 * a
    }
}

// MARK: Settings and rate channel

/// 1.x `PhysicsSettings` gas fields (defaults as in 1.x) and the ambient of this batch (standard air; the environment
/// channels are P3-E1).
struct WorldGasSettings: Equatable, Sendable {
    var singleInflateVolume = 771.12e-6 // m^3 at ambient pressure (Q2)
    var singleDeflateVolume = 771.12e-6
    var singlePuffSmoothingDuration = 0.1 // s (Q20)
    var majorChangeTransitionDuration = 0.5 // s; effective max(0.5, value) (1.x effectiveTransitionDuration)
    var allowOverInflation = true
    /// 1.x slider: the recovery rate is slider/100 (n_max - n_std)/0.2 per second while n > n_std.
    var overInflationRecoverySlider = 100.0 * 0.2 / 60.0
    /// 1.x `overInflationRecoveryLocation == .nozzle`: the recovered gas leaves through the nozzle (thrust in P3-D3).
    var overInflationRecoveryAtNozzle = false
    var skinLeakEnabled = false
    var skinLeakRate = 4.28e-6 // m^3/s at ambient pressure
    var nozzleLeakEnabled = false
    var nozzleLeakRate = 4.28e-6
    var autoInflateRate = 514.08e-6 // m^3/s at ambient pressure
    var autoTieOnInflate = true
    /// 1.x `deflatePlacement == .nozzleVent`: a deflation leaves through the nozzle (thrust in P3-D3).
    var deflateThroughNozzle = false
    var ambientPressure = P3GasConstants.standardAtmosphere
    var ambientDensity = WorldGasConstants.standardAirDensity
    /// 1.x `PhysicsWorld.inflateHoldPeriod`: holding inflates one single volume per this period.
    static let inflateHoldPeriod = 0.5
    /// Q24: an empty body (moles and liquid below this fraction of the standard amounts) unties once.
    static let untieFraction = 0.01
    /// Design D.2: a piece removes at most this fraction of the moles at its start (input shaping, 1.x protection).
    static let removalCap = 0.95

    var effectiveTransitionDuration: Double { max(0.5, majorChangeTransitionDuration) }
    var rt: Double { P3GasConstants.rt }
}

/// Rate channel of one cell (design 0.3 rate class): additive pieces with a constant rate on [start, end) (mol/s) and
/// impulses (a zero-length smoothing: the whole amount enters the piece that contains `start`, no infinite rate). The
/// input of a piece [t0, t1] is the exact integral. Commands add pieces from the committed input time, like the 1.x
/// ramps that accumulate (`GasNetwork.ramps`).
struct GasRateChannel: Sendable {
    private(set) var pieces: [(start: Double, end: Double, rate: Double, species: WorldGasSpecies?, order: Int)] = []
    private(set) var impulses: [(time: Double, amount: Double, species: WorldGasSpecies?, order: Int)] = []
    private var nextOrder = 0

    var isEmpty: Bool { pieces.isEmpty && impulses.isEmpty }

    mutating func add(amount: Double, from start: Double, duration: Double, species: WorldGasSpecies? = nil) {
        if amount == 0 { return }
        precondition(amount < 0 || species != nil, "positive gas input needs a species")
        if duration > 0 { pieces.append((start, start + duration, amount / duration, species, nextOrder)) }
        else { impulses.append((start, amount, species, nextOrder)) }
        nextOrder += 1
    }

    func integral(from t0: Double, to t1: Double) -> Double {
        var sum = 0.0
        for p in pieces { sum += p.rate * max(0.0, min(p.end, t1) - max(p.start, t0)) }
        for i in impulses where i.time >= t0 && i.time < t1 { sum += i.amount }
        return sum
    }

    /// Preserve command order and the species chosen by each positive input. A later setNextGas cannot recolor it.
    func transfers(from t0: Double, to t1: Double) -> [WorldGasTransfer] {
        var ordered: [(order: Int, transfer: WorldGasTransfer)] = []
        for p in pieces {
            let amount = p.rate * max(0.0, min(p.end, t1) - max(p.start, t0))
            if amount != 0 { ordered.append((p.order, .init(species: p.species, moles: amount))) }
        }
        for i in impulses where i.time >= t0 && i.time < t1 {
            ordered.append((i.order, .init(species: i.species, moles: i.amount)))
        }
        return ordered.sorted { $0.order < $1.order }.map(\.transfer)
    }

    /// Scheduled input after `time` (1.x `pendingMoles`).
    func remaining(after time: Double) -> Double {
        var sum = 0.0
        for p in pieces { sum += p.rate * max(0.0, p.end - max(p.start, time)) }
        for i in impulses where i.time >= time { sum += i.amount }
        return sum
    }

    /// Drops what lies entirely before the committed input time.
    mutating func prune(before time: Double) {
        pieces.removeAll { $0.end <= time }
        impulses.removeAll { $0.time < time }
    }

    /// Q73: pending gas amounts stay at the same fraction of the new standard capacity.
    mutating func scaleAmounts(by factor: Double) {
        pieces = pieces.map { ($0.start, $0.end, $0.rate * factor, $0.species, $0.order) }
        impulses = impulses.map { ($0.time, $0.amount * factor, $0.species, $0.order) }
    }
}

// MARK: Cell state, piece input and readings

enum WorldGasTarget: Equatable, Sendable {
    case standard
    case maximum
    case empty
}

struct WorldGasSpeciesAmount: Equatable, Sendable {
    var species: WorldGasSpecies
    var moles: Double
}

struct WorldGasTransfer: Equatable, Sendable {
    /// Nil is valid only for proportional removal.
    var species: WorldGasSpecies?
    var moles: Double
}

/// One chamber's gas composition. Liquid volume remains a separate cell field so a later content-water path can coexist.
struct WorldGasMixture: Sendable {
    private(set) var components: [WorldGasSpeciesAmount] = []

    init(species: WorldGasSpecies, moles: Double) {
        components = [.init(species: species, moles: moles)]
    }

    var totalMoles: Double { components.reduce(0.0) { $0 + $1.moles } }
    var contentMass: Double { components.reduce(0.0) { $0 + $1.moles * $1.species.molarMass } }
    var meanMolarMass: Double {
        let total = totalMoles
        return total > 0 ? contentMass / total : WorldGasConstants.molarMassAir
    }
    var dominantSpecies: WorldGasSpecies {
        guard let first = components.first else { return .air }
        return components.dropFirst().reduce(first) { $1.moles > $0.moles ? $1 : $0 }.species
    }

    mutating func replace(with species: WorldGasSpecies, moles: Double) {
        components = [.init(species: species, moles: moles)]
    }

    mutating func add(_ species: WorldGasSpecies, moles: Double) {
        guard moles > 0 else { return }
        if let index = components.firstIndex(where: { $0.species.id == species.id }) {
            components[index].moles += moles
        } else {
            components.append(.init(species: species, moles: moles))
        }
    }

    mutating func removeProportionally(_ amount: Double) {
        guard amount > 0 else { return }
        let total = totalMoles
        guard total > 0 else { return }
        let factor = max(0.0, 1.0 - min(amount, total) / total)
        for index in components.indices { components[index].moles *= factor }
    }

    mutating func scale(to total: Double) {
        let before = totalMoles
        guard before > 0 else { return }
        let factor = total / before
        for index in components.indices { components[index].moles *= factor }
    }

    mutating func apply(_ transfer: WorldGasTransfer) {
        if transfer.moles > 0 {
            guard let species = transfer.species else { preconditionFailure("positive gas transfer needs a species") }
            add(species, moles: transfer.moles)
        } else if transfer.moles < 0 {
            removeProportionally(-transfer.moles)
        }
    }
}

/// Committed gas state of one body (design D.3): moles n (the state), liquid volume (0 in this batch; the occupancy and
/// the fill map already take it), the nozzle knot and the Q24 untie arm, the automatic inflation and hold switches, and the
/// inertial mass the Kernel masses currently carry. `onMolePath` is false while the body has never had a gas input: the
/// World then keeps the committed fill as it is (bypass, design GS1a); the first gas input switches it on for good.
struct WorldGasCell: Sendable {
    var registration: WorldGasRegistration
    /// Declared fill response for the current conditions (softness 50, the committed ambient pressure, the liquid volume;
    /// P3-E1 rebuilds it when the environment pressure channel moves, committed with the piece).
    var map: P3FillMap
    var moles: Double
    /// Liquid volume V_L (m^3), fixed at registration in this batch (liquid inputs are P3-E): it enters the map (the gas
    /// fills V(f) - V_L), the occupancy, the gas goals of the commands and the masses.
    let liquidVolume: Double
    var mixture = WorldGasMixture(species: .air, moles: 0)
    var molarMass: Double { mixture.meanMolarMass }
    var tied: Bool
    var untieArmed: Bool
    var autoInflating = false
    /// 1.x captures the selected gas when automatic inflation is enabled; manual and held input use the current choice.
    var autoInflateSpecies = WorldGasSpecies.air
    /// +1 while an inflate hold is down, -1 for a deflate hold (1.x inflateHold), nil otherwise.
    var hold: Int?
    var onMolePath: Bool
    /// Total inertial mass of the Kernel particle masses and the weight / inertia ratio that goes with it.
    var inertialMass: Double
    var weightRatio: Double
    /// P3-E1 per-particle masses (design E.2): the latex and volume shares (nil keeps the uniform 270 scaling of the
    /// masses by r = M(n0)/M, the bypass of gate E1) and the per-particle weight / inertia m_w,i / m_i of the committed
    /// masses (nil on the uniform path, where every particle has `weightRatio`).
    var distribution: WorldMassDistribution? = nil
    var weightRatios: [Double]? = nil
    /// P3-E1: the Kernel's whole-body drag C is constructed for standard air, even when registration takes place after
    /// an environment change; C scales with rho_env / referenceDensity.
    var baseAirDrag = 0.0
    var referenceDensity = WorldGasConstants.standardAirDensity
    var speciesID: String { mixture.dominantSpecies.id }
    /// Committed input totals since registration (design D.3 conservation: n = n_initial + input - output).
    var initialMoles: Double
    var totalInput = 0.0
    var totalOutput = 0.0
    /// Moles that left through the nozzle (vented deflation, nozzle leak, recovery at the nozzle): the source of the
    /// thrust of P3-D3, only counted here.
    var totalVented = 0.0

    var standardMoles: Double { registration.standardMoles }
    var limitMoles: Double { registration.limitMoles }
    /// Gas moles that complete one standard (limit) capacity next to the liquid: (1 - V_L/V_goal) n_goal (1.x
    /// `rampTotal` and `addPuff` price gas and liquid as one capacity; without liquid exactly n_std and n_max).
    var standardGasGoal: Double { max(1.0 - liquidVolume / registration.standardVolume, 0.0) * standardMoles }
    var limitGasGoal: Double { max(1.0 - liquidVolume / registration.limitVolume, 0.0) * limitMoles }

    /// Declared fill Phi(n) with the three branches (f_L below N(f_L), 1 above N(1)); it drives the Kernel area target
    /// and material reference.
    func fill(moles n: Double) -> Double { map.fill(forMoles: n) }

    /// 1.x occupancy of the standard form: n / n_std + V_L / V_std.
    func occupancy(moles n: Double) -> Double {
        (standardMoles > 0 ? n / standardMoles : 0) + (registration.standardVolume > 0 ? liquidVolume / registration.standardVolume : 0)
    }

    func masses(moles n: Double, ambientDensity: Double, frozenMix: Double = 0.0, snapshotRegionVolume: Double? = nil) -> (inertial: Double, weight: Double) {
        let ordinary = registration.regionVolume(fill: fill(moles: n))
        let volume = snapshotRegionVolume.map { (1.0 - frozenMix) * ordinary + frozenMix * $0 } ?? ordinary
        let content = n * molarMass + liquidVolume * WorldGasConstants.waterDensity
        return (registration.latexMass + content + WorldGasConstants.addedMassCoefficient * ambientDensity * volume,
                registration.latexMass + content - ambientDensity * volume)
    }

    /// The frozen chamber uses the ideal-gas pressure of the command-time volume; mixing the chemical potential itself
    /// preserves the transfer driving force when P3-D2 later connects cells.
    func state(moles n: Double, frozenMix: Double, snapshotGasVolume: Double?, snapshotArea: Double?) -> P3CellGasState {
        var state = map.state(moles: n)
        guard frozenMix > 0.0, let volume = snapshotGasVolume, let snapArea = snapshotArea else { return state }
        let rt = P3GasConstants.rt
        let pressure = n * rt / volume
        let frozenPotential = P3FillMap.idealGasPotential(moles: n, gasVolume: volume)
        state.pressure = (1.0 - frozenMix) * state.pressure + frozenMix * pressure
        state.chemicalPotential = (1.0 - frozenMix) * state.chemicalPotential
            + frozenMix * rt * log(pressure / P3GasConstants.referencePressure)
        state.chemicalPotentialDerivative = (1.0 - frozenMix) * state.chemicalPotentialDerivative + frozenMix * rt / n
        state.targetArea = (1.0 - frozenMix) * state.targetArea + frozenMix * snapArea
        state.targetAreaDerivative *= 1.0 - frozenMix
        state.potential = (1.0 - frozenMix) * state.potential + frozenMix * frozenPotential
        return state
    }
}

/// Prescribed gas input of one cell over one piece, by source (mol; negative removes). `total` is what the piece adds to n.
struct WorldGasPieceInput: Sendable, Equatable {
    var scheduled = 0.0
    var automatic = 0.0
    var hold = 0.0
    var skinLeak = 0.0
    var nozzleLeak = 0.0
    /// Open nozzle flow, prescribed from the committed piece start (negative mol).
    var openOutflow = 0.0
    var recovery = 0.0
    /// Factor applied to every removal when the removals of the piece exceed the 95% cap (1 otherwise).
    var removalScale = 1.0
    var vented = 0.0
    var total = 0.0
    var nozzleFlow: WorldGasNozzleFlow?
    /// Scheduled transfers in command order, then automatic and held input are applied at commit.
    var scheduledTransfers: [WorldGasTransfer] = []

    /// Input of `cell` over [t0, t1] (h = t1 - t0) from its committed moles: the scheduled channel (in hold mode the whole
    /// frame of the channel enters the piece that holds the frame start), then in the 1.x order automatic inflation (to the
    /// standard gas goal), the hold rate, skin and nozzle leaks and the over-inflation recovery (to the standard amount),
    /// each against the running total; then the 95% removal cap. Pure input shaping: every term is prescribed from the
    /// committed state, none depends on the piece's unknowns.
    static func make(cell: WorldGasCell, channel: GasRateChannel, pendingAfter: Double, settings: WorldGasSettings,
                     from t0: Double, to t1: Double, holdFrame: (start: Double, end: Double)?,
                     nozzleFlow: WorldGasNozzleFlow? = nil) -> WorldGasPieceInput {
        var input = WorldGasPieceInput()
        input.nozzleFlow = nozzleFlow
        input.openOutflow = nozzleFlow?.openOutflow ?? 0.0
        let h = t1 - t0
        let p = settings.ambientPressure
        let rt = settings.rt
        let nStd = cell.standardMoles
        let goal = cell.standardGasGoal
        if let frame = holdFrame {
            input.scheduled = frame.start >= t0 && frame.start < t1 ? channel.integral(from: frame.start, to: frame.end) : 0.0
        } else {
            input.scheduled = channel.integral(from: t0, to: t1)
        }
        var running = cell.moles + input.scheduled
        if cell.autoInflating && p > 0 && running < goal {
            input.automatic = min(p * settings.autoInflateRate / rt * h, goal - running)
            running += input.automatic
        }
        if let direction = cell.hold, p > 0 {
            if direction > 0 {
                var dn = p * settings.singleInflateVolume / (rt * WorldGasSettings.inflateHoldPeriod) * h
                if !settings.allowOverInflation { dn = min(dn, max(goal - (running + pendingAfter), 0.0)) }
                input.hold = dn
            } else {
                input.hold = -p * settings.singleDeflateVolume / (rt * WorldGasSettings.inflateHoldPeriod) * h
            }
            running += input.hold
        }
        if settings.skinLeakEnabled && p > 0 {
            input.skinLeak = -p * settings.skinLeakRate / rt * h
            running += input.skinLeak
        }
        if settings.nozzleLeakEnabled && p > 0 {
            input.nozzleLeak = -p * settings.nozzleLeakRate / rt * h
            running += input.nozzleLeak
        }
        if settings.overInflationRecoverySlider > 0 && running > nStd {
            let rate = settings.overInflationRecoverySlider / 100.0 * (cell.limitMoles - nStd) / 0.2
            input.recovery = -min(rate * h, running - nStd)
        }
        let removals = [input.scheduled, input.automatic, input.hold, input.skinLeak, input.nozzleLeak, input.recovery, input.openOutflow].filter { $0 < 0 }.reduce(0.0, +)
        let additions = [input.scheduled, input.automatic, input.hold].filter { $0 > 0 }.reduce(0.0, +)
        let cap = WorldGasSettings.removalCap * cell.moles
        if -removals > cap + additions {
            input.removalScale = removals < 0 ? -(cap + additions) / removals : 1.0
            if input.scheduled < 0 { input.scheduled *= input.removalScale }
            if input.hold < 0 { input.hold *= input.removalScale }
            input.skinLeak *= input.removalScale
            input.nozzleLeak *= input.removalScale
            input.recovery *= input.removalScale
            input.openOutflow *= input.removalScale
        }
        let deflationVented = settings.deflateThroughNozzle ? min(input.scheduled, 0.0) + min(input.hold, 0.0) : 0.0
        input.vented = -(deflationVented + input.nozzleLeak + input.openOutflow + (settings.overInflationRecoveryAtNozzle ? input.recovery : 0.0))
        input.total = input.scheduled + input.automatic + input.hold + input.skinLeak + input.nozzleLeak + input.recovery + input.openOutflow
        return input
    }
}

enum WorldGasEventKind: String, Sendable {
    /// `setNozzleTied(true)`.
    case tie
    /// `setNozzleTied(false)` (1.x openNozzle).
    case open
    /// An inflating command on an open nozzle with `autoTieOnInflate` (1.x `PhysicsWorld.inflate`); it disarms the untie.
    case autoTie
    /// Q24: the committed moles (and liquid) fell below 1% of the standard amounts while armed; exactly once per descent.
    case autoUntie
}

struct WorldGasEvent: Sendable {
    var time: Double
    var body: Int
    var kind: WorldGasEventKind
    var moles: Double
}

/// Readings of one gas body at the committed end of a piece (1.x snapshot口径 where one exists).
struct WorldGasReading: Sendable {
    var body: Int
    var moles: Double
    var input: WorldGasPieceInput
    var branch: P3GasBranch
    var fill: Double
    /// P_k(n) (Pa) and the 1.x `pressureDeltaPa`: the equilibrium pressure of the nozzle cell minus p_env.
    var pressure: Double
    var pressureDelta: Double
    var chemicalPotential: Double
    /// 1.x occupancy n/n_std + V_L/V_std, `fillRatio` n/n_std and the limit ratio n/n_max.
    var occupancy: Double
    var standardRatio: Double
    var limitRatio: Double
    var tied: Bool
    var inertialMass: Double
    var weightRatio: Double
}

/// Gas ledger and readings of one committed piece.
struct WorldGasRecord: Sendable {
    /// Momentum-conserving accretion loss at the piece start (>= 0, a dissipation) and the kinetic energy the outflow
    /// carried away (<= 0, booked as an input row), both from the mass update before the inertial target.
    var massAccretionLoss = 0.0
    var massOutflowKinetic = 0.0
    /// Part of `gasInputWork` from the gas bodies ((dE/dn)(x1; n1) (n1 - n0)); NaN with the ledger off.
    var gasInputWork = 0.0
    var readings: [WorldGasReading] = []
    var events: [WorldGasEvent] = []
}

/// Gas state of the World: one optional cell per body (empty until a body is registered), the rate channels, the
/// settings, the committed event log and the hold-mode frame. Written only together with the body state.
struct WorldGas: Sendable {
    var cells: [WorldGasCell?] = []
    var channels: [GasRateChannel] = []
    var settings = WorldGasSettings()
    var events: [WorldGasEvent] = []
    /// Zero-order hold (decision 273 semantics, `WorldConfiguration.inputHoldMode`): the frame laid out last.
    var holdFrame: (start: Double, end: Double)?
    /// Q80 `setNextGas`: the species of later registrations and manual or held positive input.
    var nextSpecies = WorldGasSpecies.air

    var isEmpty: Bool { cells.allSatisfy { $0 == nil } }

    func cell(_ body: Int) -> WorldGasCell? { body < cells.count ? cells[body] : nil }
}

// MARK: Phase 3 E1 environment medium, species and per-particle masses (design E.2, E.3; phase3-p3e1-medium-2026-09-26)

/// Content species (1.x `GasDefinition`: id and molar mass; the built-in five plus custom gases, whose molar mass the 1.x
/// `molarMassOverride` also covers by value). Liquid water is outside 2.0.0 content scope (Q77), while Q80 requires its
/// later coexistence with gas; for now `setGas` and `setNextGas` reject it. As an environment medium it stays.
struct WorldGasSpecies: Equatable, Sendable {
    let id: String
    let molarMass: Double
    let isLiquid: Bool

    init(id: String, molarMass: Double, isLiquid: Bool = false) {
        self.id = id
        self.molarMass = molarMass
        self.isLiquid = isLiquid
    }

    static let air = WorldGasSpecies(id: "air", molarMass: WorldGasConstants.molarMassAir)
    static let helium = WorldGasSpecies(id: "helium", molarMass: 4.0026e-3)
    static let hydrogen = WorldGasSpecies(id: "hydrogen", molarMass: 2.016e-3)
    static let carbonDioxide = WorldGasSpecies(id: "carbonDioxide", molarMass: 44.01e-3)
    static let liquidWater = WorldGasSpecies(id: "liquidWater", molarMass: 18.015e-3, isLiquid: true)

    /// 1.x `GasSpecies.environmentDensity`: a liquid medium has the water density, a gas p M / (R T).
    func environmentDensity(pressure: Double) -> Double {
        isLiquid ? WorldGasConstants.waterDensity : pressure * molarMass / (P3GasConstants.gasConstant * P3GasConstants.temperature)
    }
}

enum WorldGasCommandError: Error, Equatable {
    /// Q77: liquid water content is deferred beyond 2.0.0; the command changes nothing while the menu item is hidden.
    case liquidContentUnsupported
    case invalidMolarMass
    case invalidEnvironment
    case invalidRestoredMixture
}

/// Target values of the environment (design E.2: rho_env, p_env and g are target channels of `InputSchedule`).
struct WorldEnvironmentValue: Equatable, Sendable {
    var density: Double
    var pressure: Double
    var gravity: Vec2
}

/// Environment channels of the World (design 0.3 target class): a command ramps every channel it names from its value at
/// the committed input time to the new value over the effective transition duration (>= 0.5 s, Q20, Q21), all in one
/// command, so the three channels move together and advance only with the committed input time (a failed piece leaves
/// them where they were). Implicit Euler: the masses and the drag of a piece use rho_env(t0) (frozen at the piece start,
/// design 0.2), the fill map p_env(t1) and the inertial target g(t1).
struct WorldEnvironment {
    var density: PiecewiseLinearInput<Double>
    var pressure: PiecewiseLinearInput<Double>
    var gravity: PiecewiseLinearInput<Vec2>

    init(_ value: WorldEnvironmentValue, at time: Double) {
        density = PiecewiseLinearInput(value.density, at: time)
        pressure = PiecewiseLinearInput(value.pressure, at: time)
        gravity = PiecewiseLinearInput(value.gravity, at: time)
    }

    func value(at time: Double) -> WorldEnvironmentValue {
        WorldEnvironmentValue(density: density.value(at: time), pressure: pressure.value(at: time), gravity: gravity.value(at: time))
    }
}

/// Per-particle latex and volume shares of one body (design E.2): the latex share lambda_i is the normal material area
/// share with every knot triangle (all three vertices nozzle vertices) weighted by kappa_knot, normalized; the volume share
/// a_i (content, added mass and displaced volume) is the plain normal material area share, normalized. With kappa_knot = 1
/// both are the 270 area shares, so m_w,i / m_i is the same for every particle (gate E1).
struct WorldMassDistribution: Sendable {
    /// Product default kappa_knot (README of phase3-p3e1-medium-2026-09-26: chosen by gate E3). The World registration
    /// default stays 1 (every earlier gate keeps the uniform 270 masses); the product facade passes this value.
    static let productKnotThickness = 4.0
    let knotThickness: Double
    let latexShares: [Double]
    let volumeShares: [Double]
    let knotTriangles: Int

    init(kernel: Kernel, nozzleVertices: [Int], knotThickness: Double) {
        precondition(knotThickness > 0.0 && knotThickness.isFinite, "kappa_knot must be positive and finite")
        let nozzle = Set(nozzleVertices)
        let rest = kernel.reference.restPositions
        var latex = Array(repeating: 0.0, count: rest.count)
        var knot = 0
        for triangle in kernel.materialTriangles {
            let isKnot = !nozzle.isEmpty && triangle.indices.allSatisfy { nozzle.contains($0) }
            if isKnot { knot += 1 }
            let share = abs(Geometry.signedArea(positions: rest, indices: triangle.indices)) / 3.0 * (isKnot ? knotThickness : 1.0)
            for vertex in triangle.indices { latex[vertex] += share }
        }
        let area = kernel.materialAreaShares
        let latexTotal = latex.reduce(0.0, +), areaTotal = area.reduce(0.0, +)
        self.knotThickness = knotThickness
        latexShares = latex.map { $0 / latexTotal }
        volumeShares = area.map { $0 / areaTotal }
        knotTriangles = knot
    }

    /// m_i = L lambda_i + (content + C_a rho V) a_i and m_w,i = L lambda_i + (content - rho V) a_i. The liquid volume of a
    /// registered wet body stays in the content of both (the 1.x and P3-D1 weight: without the static liquid potential of
    /// the cancelled P3-E2 nothing else carries the liquid weight).
    func masses(latex: Double, content: Double, displaced: Double, added: Double) -> (inertial: [Double], weight: [Double]) {
        var inertial = latexShares, weight = latexShares
        for i in latexShares.indices {
            let l = latex * latexShares[i]
            inertial[i] = l + (content + added) * volumeShares[i]
            weight[i] = l + (content - displaced) * volumeShares[i]
        }
        return (inertial, weight)
    }
}

extension WorldGasCell {
    /// Content, displaced and added mass of the committed state at moles n and ambient density rho (the 1.x formula of
    /// `WorldGasRegistration.masses`, split for the per-particle shares).
    func massParts(moles n: Double, ambientDensity rho: Double, frozenMix: Double = 0.0, snapshotRegionVolume: Double? = nil) -> (latex: Double, content: Double, displaced: Double, added: Double) {
        let ordinary = registration.regionVolume(fill: fill(moles: n))
        let volume = snapshotRegionVolume.map { (1.0 - frozenMix) * ordinary + frozenMix * $0 } ?? ordinary
        return (registration.latexMass, n * molarMass + liquidVolume * WorldGasConstants.waterDensity, rho * volume,
                WorldGasConstants.addedMassCoefficient * rho * volume)
    }
}
