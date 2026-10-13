import Foundation

/// 与`scripts/physics/xpbd_ring_experiment.py`（v5）逐步对应的参考试验A到E。
/// 用途：单元测试对照Python结果；`balloonctl`自检；性能基准。全部确定性，无随机数。
public enum ReferenceExperiments {
    public static let fps: Double = 60
    public static let substeps: Int = 4
    public static var dt: Double { 1.0 / (fps * Double(substeps)) }

    static let law = LatexLaw.calibrated
    static var lambdaStd: Double { BalloonCalibration.lambdaStd }
    static var derived: DerivedDefaults { DerivedDefaults.derive(law: law, lambdaStd: lambdaStd) }

    static func options(beta: Double, gravity: Bool, buoyancy: Bool, drag: Bool) -> SolverOptions {
        var o = SolverOptions()
        o.shapeMatchingBeta = beta
        o.gravityEnabled = gravity
        o.buoyancyEnabled = buoyancy
        o.dragEnabled = drag
        return o
    }

    // MARK: - A 单腔逐次充气

    public struct PuffRecord: Codable, Equatable {
        public var puff: Int
        public var moles: Double
        public var area: Double
        public var areaFree: Double
        public var lambdaEquivalent: Double
        public var lambdaEdgeMean: Double
        public var lambdaEdgeMin: Double
        public var lambdaEdgeMax: Double
        public var pressureVirial: Double
        public var pressureEquilibrium: Double
        public var pressureGasLaw: Double
        public var pressureAnalytic: Double
        public var volumeLiters: Double
    }

    public struct ResultA: Codable, Equatable {
        public var records: [PuffRecord]
        public var maxKineticEnergy: Double
        public var maxAreaOvershoot: Double
    }

    public static func experimentA(puffs: Int = 28, settleFrames: Int = 90) throws -> ResultA {
        let env = GasEnvironment.standardAir
        let n = 64
        let rStd = 0.1524
        let pts = ShapeBuilders.circle(vertexCount: n, radius: rStd)
        let aStd = PolygonMath.signedArea(pts)
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(0..<n), standardArea: aStd, lambdaStd: lambdaStd)
        let balloon = SoftBalloon(positions: pts, regions: [region], law: law)
        let opts = options(beta: 0.02, gravity: false, buoyancy: false, drag: true)
        let puffMoles = DerivedDefaults.moles(ambientVolume: derived.singleInflateVolume, pressure: env.pressure)
        region.moles = puffMoles
        try balloon.beginExplicitRebuild(reason: "reference_experiment_setup")
        balloon.rescaleToGas(env: env, options: opts)
        try balloon.sealColdProvenance(reason: "reference_experiment_setup")
        let r0 = rStd / lambdaStd
        var records: [PuffRecord] = []
        var maxKE = 0.0
        var maxOvershoot = 0.0
        for puff in 1...puffs {
            region.moles = puffMoles * Double(puff)
            var prevArea = region.area
            for _ in 0..<settleFrames {
                for _ in 0..<substeps { try balloon.substep(dt: dt, env: env, options: opts) }
                maxKE = max(maxKE, balloon.kineticEnergy())
                if region.area < prevArea - 1e-12 { maxOvershoot = max(maxOvershoot, prevArea - region.area) }
                prevArea = region.area
            }
            let lams = balloon.edgeLambdas()
            let lamEq = (region.area / region.deflatedArea).squareRoot()
            records.append(PuffRecord(
                puff: puff,
                moles: region.moles,
                area: region.area,
                areaFree: region.freeArea(env: env),
                lambdaEquivalent: lamEq,
                lambdaEdgeMean: region.lambdaMean,
                lambdaEdgeMin: lams.min() ?? 0,
                lambdaEdgeMax: lams.max() ?? 0,
                pressureVirial: region.virialPressure,
                pressureEquilibrium: region.equilibriumPressure(env: env, law: law, tensionScale: 1.0),
                pressureGasLaw: region.gasLawPressure(env: env),
                pressureAnalytic: law.sphereOverpressure(lambda: lamEq, r0: r0),
                volumeLiters: region.volume() * 1e3
            ))
        }
        return ResultA(records: records, maxKineticEnergy: maxKE, maxAreaOvershoot: maxOvershoot)
    }

    // MARK: - B 双腔顺序充气（两叶腔 + 喉道区）

    public struct ResultB: Codable, Equatable {
        public var timeLeftReaches60Percent: Double?
        public var timeNeckLambdaExceeds2: Double?
        public var timeRightReaches60Percent: Double?
        public var sequentialInflationObserved: Bool
        public var finalAreaLeftCm2: Double
        public var finalAreaNeckCm2: Double
        public var finalAreaRightCm2: Double
        public var finalPressureLeft: Double
        public var finalPressureNeck: Double
        public var finalPressureRight: Double
        public var peakPressureLeftAfter1s: Double
        public var maxLambdaNeck: Double
        public var sharedThroatVertices: [Int]
        public var conductance: Double
    }

    public static func experimentB(duration: Double = 60) throws -> ResultB {
        let env = GasEnvironment.standardAir
        let rt = env.rt
        let d = ShapeBuilders.dumbbell(verticesPerLobe: 30, radius: 0.09, neckHalfWidth: 0.025, gap: 0.05)
        let aLeft = PolygonMath.signedArea(of: d.points, indices: d.leftIDs)
        let aNeck = PolygonMath.signedArea(of: d.points, indices: d.neckIDs)
        let aRight = PolygonMath.signedArea(of: d.points, indices: d.rightIDs)
        let left = Region(name: "left", kind: .chamber, vertexIDs: d.leftIDs, standardArea: aLeft, lambdaStd: lambdaStd)
        let neck = Region(name: "neck", kind: .throat, vertexIDs: d.neckIDs, standardArea: aNeck, lambdaStd: lambdaStd)
        let right = Region(name: "right", kind: .chamber, vertexIDs: d.rightIDs, standardArea: aRight, lambdaStd: lambdaStd)
        left.clusterIDs = ShapeBuilders.mergedCluster(d.leftIDs, d.neckIDs)
        right.clusterIDs = ShapeBuilders.mergedCluster(d.rightIDs, d.neckIDs)
        let balloon = SoftBalloon(positions: d.points, regions: [left, neck, right], law: law)
        let opts = options(beta: 0.05, gravity: false, buoyancy: false, drag: true)
        left.moles = 0.005 * env.pressure * left.standardVolume / rt
        right.moles = 0.005 * env.pressure * right.standardVolume / rt
        try balloon.beginExplicitRebuild(reason: "reference_experiment_setup")
        balloon.rescaleToGas(env: env, options: opts)
        try balloon.sealColdProvenance(reason: "reference_experiment_setup")

        let inflow = DerivedDefaults.moles(ambientVolume: derived.autoInflateRate, pressure: env.pressure) * 0.5
        let nQuarter = 0.25 * env.pressure * left.standardVolume / rt
        let conductance = nQuarter / 500.0

        func flowStep(_ dt: Double) {
            let pa = left.equilibriumPressure(moles: left.moles, env: env, law: law, tensionScale: 1.0)
            let pc = right.equilibriumPressure(moles: right.moles, env: env, law: law, tensionScale: 1.0)
            neck.imposedPressure = 0.5 * (pa + pc)
            let epsA = max(1e-3 * left.moles, 1e-7)
            let epsC = max(1e-3 * right.moles, 1e-7)
            let sa = (left.equilibriumPressure(moles: left.moles + epsA, env: env, law: law, tensionScale: 1.0) - pa) / epsA
            let sc = (right.equilibriumPressure(moles: right.moles + epsC, env: env, law: law, tensionScale: 1.0) - pc) / epsC
            var dn = conductance * dt * (pa - pc) / (1.0 + conductance * dt * max(sa + sc, 0.0))
            dn = max(-0.95 * right.moles, min(0.95 * left.moles, dn))
            left.moles -= dn
            right.moles += dn
        }

        // 预热2 s：只做流动与施加压差，不进气
        for _ in 0..<Int(fps * 2) {
            for _ in 0..<substeps {
                flowStep(dt)
                try balloon.substep(dt: dt, env: env, options: opts)
            }
        }
        let frames = Int(duration * fps)
        let nTotalTarget = 1.02 * env.pressure * (left.standardVolume + right.standardVolume) / rt
        var tLeft: Double?
        var tNeck: Double?
        var tRight: Double?
        var peakLeft = 0.0
        var maxLamNeck = 0.0
        var pL = 0.0, pN = 0.0, pR = 0.0
        for f in 0..<frames {
            let t = Double(f) / fps
            for _ in 0..<substeps {
                if left.moles + right.moles < nTotalTarget { left.moles += inflow * dt }
                flowStep(dt)
                try balloon.substep(dt: dt, env: env, options: opts)
            }
            pL = left.equilibriumPressure(env: env, law: law, tensionScale: 1.0)
            pN = neck.equilibriumPressure(env: env, law: law, tensionScale: 1.0)
            pR = right.equilibriumPressure(env: env, law: law, tensionScale: 1.0)
            if tLeft == nil && left.area >= 0.6 * aLeft { tLeft = t }
            if tNeck == nil && neck.lambdaMean >= 2.0 { tNeck = t }
            if tRight == nil && right.area >= 0.6 * aRight { tRight = t }
            if t >= 1.0 { peakLeft = max(peakLeft, pL) }
            maxLamNeck = max(maxLamNeck, neck.lambdaMean)
        }
        let shared = Array(Set(d.leftIDs + d.rightIDs).intersection(Set(d.neckIDs))).sorted()
        return ResultB(
            timeLeftReaches60Percent: tLeft,
            timeNeckLambdaExceeds2: tNeck,
            timeRightReaches60Percent: tRight,
            sequentialInflationObserved: tLeft != nil && tRight != nil && tLeft! < tRight!,
            finalAreaLeftCm2: left.area * 1e4,
            finalAreaNeckCm2: neck.area * 1e4,
            finalAreaRightCm2: right.area * 1e4,
            finalPressureLeft: pL,
            finalPressureNeck: pN,
            finalPressureRight: pR,
            peakPressureLeftAfter1s: peakLeft,
            maxLambdaNeck: maxLamNeck,
            sharedThroatVertices: shared,
            conductance: conductance
        )
    }

    // MARK: - C 双墙挤压

    public struct ResultC: Codable, Equatable {
        public var minAreaRatio: Double
        public var maxAreaRatio: Double
        public var maxSqueezeMetric: Double
        public var finalGap: Double
        public var finalTopY: Double
        public var maxKineticEnergy: Double
        public var maxWallPenetrationMm: Double
        public var finalPressureVirial: Double
        public var finalPressureEquilibrium: Double
        public var finalPressureGasLaw: Double
        public var edgeLambdaMaxOverRun: Double
        public var edgeLambdaRangeFinal: [Double]
    }

    public static func experimentC(duration: Double = 6) throws -> ResultC {
        let env = GasEnvironment.standardAir
        let n = 64
        let rStd = 0.1524
        let pts = ShapeBuilders.circle(vertexCount: n, radius: rStd, center: Vector2(x: 0, y: rStd + 0.002))
        let aStd = PolygonMath.signedArea(pts)
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(0..<n), standardArea: aStd, lambdaStd: lambdaStd)
        region.moles = env.pressure * region.standardVolume / env.rt
        let balloon = SoftBalloon(positions: pts, regions: [region], law: law)
        let opts = options(beta: 0.05, gravity: true, buoyancy: true, drag: true)
        try balloon.beginExplicitRebuild(reason: "reference_experiment_setup")
        balloon.rescaleToGas(env: env, options: opts)
        try balloon.sealColdProvenance(reason: "reference_experiment_setup")
        let floor = HalfPlaneWall(normal: Vector2(x: 0, y: 1), offset: 0, friction: 0.6)
        let fixed = HalfPlaneWall(normal: Vector2(x: -1, y: 0), offset: -0.20, friction: 0.6)
        let wallSpeed = 0.085
        let frames = Int(duration * fps)
        var aRef: Double?
        var minRatio = Double.infinity
        var maxRatio = 0.0
        var maxSqueeze = 0.0
        var maxKE = 0.0
        var maxPen = 0.0
        var maxLamE = 0.0
        var gap = 0.0
        var topY = 0.0
        var lamRange: [Double] = [0, 0]
        for f in 0..<frames {
            let t = Double(f) / fps
            let wallX = -0.45 + wallSpeed * t
            let moving = HalfPlaneWall(normal: Vector2(x: 1, y: 0), offset: wallX, velocity: Vector2(x: wallSpeed, y: 0), friction: 0.6)
            for _ in 0..<substeps {
                try balloon.substep(dt: dt, env: env, options: opts, walls: [floor, fixed, moving])
            }
            if aRef == nil && t > 1.0 { aRef = region.area }
            let xs = balloon.positions.map { $0.x }
            let ys = balloon.positions.map { $0.y }
            let width = (xs.max() ?? 0) - (xs.min() ?? 0)
            gap = 0.20 - wallX
            let squeeze = 1.0 - width / (2.0 * (region.freeArea(env: env) / Double.pi).squareRoot())
            // 与Python一致：参考面积确定前比值记为1
            let ratio = aRef.map { region.area / $0 } ?? 1.0
            minRatio = min(minRatio, ratio)
            maxRatio = max(maxRatio, ratio)
            maxSqueeze = max(maxSqueeze, max(0.0, squeeze))
            maxKE = max(maxKE, balloon.kineticEnergy())
            topY = ys.max() ?? 0
            let pen = 1000.0 * max(0.0, max(wallX - (xs.min() ?? 0), (xs.max() ?? 0) - 0.20))
            maxPen = max(maxPen, pen)
            let lams = balloon.edgeLambdas()
            lamRange = [lams.min() ?? 0, lams.max() ?? 0]
            maxLamE = max(maxLamE, lamRange[1])
        }
        return ResultC(
            minAreaRatio: minRatio,
            maxAreaRatio: maxRatio,
            maxSqueezeMetric: maxSqueeze,
            finalGap: gap,
            finalTopY: topY,
            maxKineticEnergy: maxKE,
            maxWallPenetrationMm: maxPen,
            finalPressureVirial: region.virialPressure,
            finalPressureEquilibrium: region.equilibriumPressure(env: env, law: law, tensionScale: 1.0),
            finalPressureGasLaw: region.gasLawPressure(env: env),
            edgeLambdaMaxOverRun: maxLamE,
            edgeLambdaRangeFinal: lamRange
        )
    }

    // MARK: - D 环境气压下降 / E 气量一步到位对比过渡

    static func standardRound(env: GasEnvironment, beta: Double = 0.05) throws -> (SoftBalloon, Region, SolverOptions) {
        let n = 64
        let rStd = 0.1524
        let pts = ShapeBuilders.circle(vertexCount: n, radius: rStd)
        let aStd = PolygonMath.signedArea(pts)
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(0..<n), standardArea: aStd, lambdaStd: lambdaStd)
        region.moles = env.pressure * region.standardVolume / env.rt
        let balloon = SoftBalloon(positions: pts, regions: [region], law: law)
        let opts = options(beta: beta, gravity: false, buoyancy: false, drag: true)
        try balloon.beginExplicitRebuild(reason: "reference_experiment_setup")
        balloon.rescaleToGas(env: env, options: opts)
        try balloon.sealColdProvenance(reason: "reference_experiment_setup")
        for _ in 0..<Int(fps) {
            for _ in 0..<substeps { try balloon.substep(dt: dt, env: env, options: opts) }
        }
        return (balloon, region, opts)
    }

    public struct ResultD: Codable, Equatable {
        public var targetPressure: Double
        public var rampSeconds: Double
        public var finalLambdaMean: Double
        public var maxEdgeLambda: Double
        public var maxVertexSpeed: Double
        public var finalPressureVirial: Double
        public var stable: Bool
    }

    public static func experimentD() throws -> [ResultD] {
        let pAtm = PhysicsConstants.standardAtmosphere
        let rhoAtm = PhysicsConstants.airDensityStandard
        var out: [ResultD] = []
        for (target, ramp) in [(50e3, 1.0), (10e3, 1.0), (1e3, 1.0), (0.0, 1.0), (10e3, 0.0)] {
            var env = GasEnvironment.standardAir
            let (balloon, region, opts) = try standardRound(env: env)
            let framesRamp = max(1, Int(ramp * fps))
            var maxLamE = 0.0
            var maxV = 0.0
            for f in 0..<(framesRamp + Int(fps)) {
                let frac = ramp > 0 ? min(1.0, Double(f + 1) / Double(framesRamp)) : 1.0
                env.pressure = pAtm + (target - pAtm) * frac
                env.density = rhoAtm * env.pressure / pAtm
                for _ in 0..<substeps { try balloon.substep(dt: dt, env: env, options: opts) }
                maxLamE = max(maxLamE, balloon.edgeLambdas().max() ?? 0)
                maxV = max(maxV, balloon.maxSpeed())
            }
            out.append(ResultD(
                targetPressure: target,
                rampSeconds: ramp,
                finalLambdaMean: region.lambdaMean,
                maxEdgeLambda: maxLamE,
                maxVertexSpeed: maxV,
                finalPressureVirial: region.virialPressure,
                stable: maxLamE < law.lambdaMax * 1.01 && maxV < 5.0
            ))
        }
        return out
    }

    public struct ResultE: Codable, Equatable {
        public var caseName: String
        public var rampSeconds: Double
        public var maxVertexSpeed: Double
        public var maxEdgeLambda: Double
        public var maxKineticEnergy: Double
        public var areaOverTargetAfter2s: Double
        public var lambdaMeanAfter2s: Double
    }

    public static func experimentE() throws -> [ResultE] {
        let env = GasEnvironment.standardAir
        let puff = DerivedDefaults.moles(ambientVolume: derived.singleInflateVolume, pressure: env.pressure)
        let rStd = 0.1524
        let nStd = env.pressure * (4.0 / 3.0 * Double.pi * rStd * rStd * rStd) / env.rt
        let nMax = derived.maxMoles
        let cases: [(String, Double, Double)] = [
            ("standard_to_max", nStd, nMax),
            ("one_puff_to_standard", puff, nStd),
            ("standard_to_empty", nStd, 1e-3 * puff),
        ]
        var out: [ResultE] = []
        for (name, nFrom, nTo) in cases {
            for ramp in [0.0, 0.2, 0.5] {
                let (balloon, region, opts) = try standardRound(env: env)
                region.moles = nFrom
                try balloon.beginExplicitRebuild(reason: "reference_experiment_setup")
                balloon.rescaleToGas(env: env, options: opts)
                try balloon.sealColdProvenance(reason: "reference_experiment_setup")
                for _ in 0..<Int(fps) {
                    for _ in 0..<substeps { try balloon.substep(dt: dt, env: env, options: opts) }
                }
                let framesRamp = max(1, Int(ramp * fps))
                var maxV = 0.0
                var maxLamE = 0.0
                var maxKE = 0.0
                for f in 0..<(framesRamp + 2 * Int(fps)) {
                    let frac = ramp > 0 ? min(1.0, Double(f + 1) / Double(framesRamp)) : 1.0
                    region.moles = nFrom + (nTo - nFrom) * frac
                    for _ in 0..<substeps { try balloon.substep(dt: dt, env: env, options: opts) }
                    maxV = max(maxV, balloon.maxSpeed())
                    maxLamE = max(maxLamE, balloon.edgeLambdas().max() ?? 0)
                    maxKE = max(maxKE, balloon.kineticEnergy())
                }
                let target = max(region.targetArea ?? region.area, 1e-12)
                out.append(ResultE(
                    caseName: name,
                    rampSeconds: ramp,
                    maxVertexSpeed: maxV,
                    maxEdgeLambda: maxLamE,
                    maxKineticEnergy: maxKE,
                    areaOverTargetAfter2s: region.area / target,
                    lambdaMeanAfter2s: region.lambdaMean
                ))
            }
        }
        return out
    }
}
