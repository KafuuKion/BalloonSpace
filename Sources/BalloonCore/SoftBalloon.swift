import Foundation

/// 一只软体气球：顶点环 + 区域（腔与喉道区）+ XPBD子步求解。
///
/// 对应算法设计5.1、5.3、5.4、5.5与试验脚本`xpbd_ring_experiment.py`v5的`Balloon`类。
/// 约束顺序固定：接触 → 腔面积（零柔度，目标A_eq）→ 逐边均匀化到λ_eq与上限 → 分簇形状匹配（质量加权、去动量）。
/// 单位SI；只在物理线程上使用。
public final class SoftBalloon {
    public let law: LatexLaw
    public let vertexCount: Int
    /// 当前位置，m。
    public private(set) var positions: [Vector2]
    /// 速度，m/s。
    public private(set) var velocities: [Vector2]
    /// 形状匹配参考形状（标准形态）。
    public let restPositions: [Vector2]
    /// 各区域在参考形状下的多边形面积。
    public let restAreas: [Double]
    /// 区域列表（腔与喉道区）。
    public let regions: [Region]
    /// 未拉伸边长L0_e，m。
    public private(set) var restEdgeLengths: [Double]
    /// 每顶点乳胶质量，kg。
    public let latexMassPerVertex: [Double]
    /// 每顶点当前惯性质量（乳胶 + 气体份额 + 附加质量份额），kg。
    public private(set) var masses: [Double]
    /// 每条膜边所属区域编号（-1为无归属）。
    public let edgeOwner: [Int]
    /// 每个顶点所属区域编号（共享顶点取后声明的区域，与试验脚本一致）。
    public let regionOfVertex: [Int]
    /// 逐顶点外力累加器（N），每子步清零。
    public var externalForces: [Vector2]

    public init(positions: [Vector2], regions: [Region], law: LatexLaw = .calibrated,
                latexMass: Double = PhysicsConstants.latexMass) {
        self.law = law
        self.vertexCount = positions.count
        self.positions = positions
        self.velocities = Array(repeating: .zero, count: positions.count)
        self.restPositions = positions
        self.regions = regions
        self.externalForces = Array(repeating: .zero, count: positions.count)
        let n = positions.count

        var l0 = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let j = (i + 1) % n
            l0[i] = positions[i].distance(to: positions[j])
        }
        var regionOfVertex = [Int](repeating: -1, count: n)
        for (ci, region) in regions.enumerated() {
            for vid in region.vertexIDs { regionOfVertex[vid] = ci }
        }
        var edgeOwner = [Int](repeating: -1, count: n)
        for (ci, region) in regions.enumerated() {
            var edges: [Int] = []
            let ids = region.vertexIDs
            for k in 0..<ids.count {
                let i = ids[k]
                let j = ids[(k + 1) % ids.count]
                if positiveModulo(j - i, n) == 1 {
                    edges.append(i)
                    edgeOwner[i] = ci
                }
            }
            region.edgeIDs = edges
        }
        for region in regions {
            for e in region.edgeIDs {
                let j = (e + 1) % n
                l0[e] = positions[e].distance(to: positions[j]) / region.lambdaStd
            }
            region.perimeter0 = region.edgeIDs.reduce(0.0) { $0 + l0[$1] }
        }
        self.restEdgeLengths = l0
        self.edgeOwner = edgeOwner
        self.regionOfVertex = regionOfVertex

        let totalL0 = l0.reduce(0.0, +)
        var latexMasses = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let prev = l0[positiveModulo(i - 1, n)]
            latexMasses[i] = latexMass * (prev + l0[i]) / (2.0 * totalL0)
        }
        self.latexMassPerVertex = latexMasses
        self.masses = latexMasses

        var restAreas: [Double] = []
        for region in regions {
            let a = PolygonMath.signedArea(of: positions, indices: region.vertexIDs)
            region.area = a
            restAreas.append(a)
        }
        self.restAreas = restAreas
    }

    // MARK: - 几何与质量

    public func updateRegionGeometry() {
        for region in regions {
            region.area = PolygonMath.signedArea(of: positions, indices: region.vertexIDs)
        }
    }

    /// 乳胶 + 内含气体 + 附加质量，按区域顶点均分。
    public func updateMasses(env: GasEnvironment, options: SolverOptions) {
        masses = latexMassPerVertex
        for region in regions {
            let gasMass = region.moles * PhysicsConstants.molarMassAir
            let addedMass = options.addedMassCoefficient * env.density * region.volume()
            let share = (gasMass + addedMass) / Double(region.vertexIDs.count)
            for vid in region.vertexIDs { masses[vid] += share }
        }
    }

    public func edgeLength(_ i: Int) -> Double {
        positions[i].distance(to: positions[(i + 1) % vertexCount])
    }

    public func regionPerimeter(_ region: Region) -> Double {
        var p = 0.0
        for e in region.edgeIDs { p += edgeLength(e) }
        return p
    }

    /// 每条边的拉伸比。
    public func edgeLambdas() -> [Double] {
        (0..<vertexCount).map { edgeLength($0) / restEdgeLengths[$0] }
    }

    public func kineticEnergy() -> Double {
        var e = 0.0
        for i in 0..<vertexCount { e += 0.5 * masses[i] * velocities[i].lengthSquared }
        return e
    }

    public func maxSpeed() -> Double {
        velocities.reduce(0.0) { max($0, $1.length) }
    }

    /// 顶点位置的算术中心。
    public var centroid: Vector2 {
        var c = Vector2.zero
        for p in positions { c += p }
        return c * (1.0 / Double(vertexCount))
    }

    /// 张力（含柔软程度缩放）。
    @inline(__always)
    func tension(_ lambda: Double, options: SolverOptions) -> Double {
        law.tension(lambda) * options.tensionScale
    }

    // MARK: - 状态设置

    public func setPositions(_ newPositions: [Vector2], resetVelocity: Bool) {
        positions = newPositions
        if resetVelocity { velocities = Array(repeating: .zero, count: vertexCount) }
        updateRegionGeometry()
    }

    /// 整体绕质心均匀缩放，使总面积等于各区域自由面积之和（生成与气量一致的初始状态）。
    public func rescaleToGas(env: GasEnvironment, options: SolverOptions) {
        updateRegionGeometry()
        let aNow = regions.reduce(0.0) { $0 + $1.area }
        let aTarget = regions.reduce(0.0) { $0 + max($1.freeArea(env: env), $1.deflatedArea) }
        let s = (aTarget / aNow).squareRoot()
        let c = centroid
        for i in 0..<vertexCount { positions[i] = c + (positions[i] - c) * s }
        velocities = Array(repeating: .zero, count: vertexCount)
        updateRegionGeometry()
        updateVirialPressure(options: options)
    }

    /// 整体平移。
    public func translate(by delta: Vector2) {
        for i in 0..<vertexCount { positions[i] += delta }
        updateRegionGeometry()
    }

    // MARK: - 子步

    /// 一个XPBD子步。`walls`为半平面接触；窗口等其他接触由调用方在`contactProjection`回调中投影。
    public func substep(dt: Double, env: GasEnvironment, options: SolverOptions, walls: [HalfPlaneWall] = [],
                        contactProjection: ((SoftBalloon, Double) -> Void)? = nil) {
        updateMasses(env: env, options: options)
        let previous = positions
        // 1. 预测
        for i in 0..<vertexCount {
            let m = masses[i]
            var f = externalForces[i]
            let ri = regionOfVertex[i]
            if options.gravityEnabled {
                var mGrav = latexMassPerVertex[i]
                if ri >= 0 {
                    let region = regions[ri]
                    mGrav += region.moles * PhysicsConstants.molarMassAir / Double(region.vertexIDs.count)
                }
                f += env.gravity * mGrav
            }
            if options.buoyancyEnabled && ri >= 0 {
                let region = regions[ri]
                f -= env.gravity * (env.density * region.volume() / Double(region.vertexIDs.count))
            }
            velocities[i] += f * (dt / m)
            externalForces[i] = .zero
        }
        if options.dragEnabled { applyDragImplicit(dt: dt, env: env, options: options) }
        for i in 0..<vertexCount { positions[i] += velocities[i] * dt }

        // 2. 约束投影：接触 → 面积 → 逐边 → 形状匹配
        updateRegionGeometry()
        for wall in walls { projectWall(wall, dt: dt) }
        contactProjection?(self, dt)
        projectGasArea(dt: dt, env: env, options: options)
        projectEdges(dt: dt, options: options)
        if options.shapeMatchingBeta > 0 { projectShapeMatching(beta: options.shapeMatchingBeta, env: env, options: options) }

        // 3. 速度更新
        let invDt = 1.0 / dt
        for i in 0..<vertexCount { velocities[i] = (positions[i] - previous[i]) * invDt }
        updateRegionGeometry()
        updateVirialPressure(options: options)
    }

    /// 逐边迎风二次阻力，隐式更新v_n ← v_n/(1 + c|v_n|dt)。
    func applyDragImplicit(dt: Double, env: GasEnvironment, options: SolverOptions) {
        let cd = options.dragCoefficient
        for i in 0..<vertexCount {
            let j = (i + 1) % vertexCount
            let e = positions[j] - positions[i]
            let len = e.length
            if len < 1e-9 { continue }
            let normal = Vector2(x: e.y / len, y: -e.x / len)  // 逆时针多边形外法向
            let owner = edgeOwner[i]
            let depth = owner >= 0 ? regions[owner].depth() : 0.05
            for vid in [i, j] {
                let vn = velocities[vid].dot(normal)
                if vn <= 0 { continue }
                let c = 0.5 * env.density * cd * (0.5 * len) * depth / masses[vid]
                let vnNew = vn / (1.0 + c * vn * dt)
                velocities[vid] += normal * (vnNew - vn)
            }
        }
    }

    /// 半平面接触，含库仑摩擦。
    func projectWall(_ wall: HalfPlaneWall, dt: Double) {
        let n = wall.normal
        let t = Vector2(x: -n.y, y: n.x)
        for i in 0..<vertexCount {
            let d = positions[i].dot(n) - wall.offset
            if d >= 0 { continue }
            positions[i] -= n * d
            let relT = (velocities[i] - wall.velocity).dot(t)
            let slide = relT * dt
            let maxSlide = wall.friction * abs(d)
            let corr: Double
            if wall.friction.isInfinite || abs(slide) <= maxSlide {
                corr = -slide
            } else {
                corr = slide > 0 ? -maxSlide : maxSlide
            }
            positions[i] += t * corr
        }
    }

    /// 通用接触投影：给定顶点、穿透深度（负）、外法向与接触体速度，做法向修正加库仑摩擦。
    public func resolveContact(vertex i: Int, penetration d: Double, normal n: Vector2, bodyVelocity: Vector2,
                               friction: Double, dt: Double) {
        if d >= 0 { return }
        positions[i] -= n * d
        let t = Vector2(x: -n.y, y: n.x)
        let relT = (velocities[i] - bodyVelocity).dot(t)
        let slide = relT * dt
        let maxSlide = friction * abs(d)
        let corr: Double
        if friction.isInfinite || abs(slide) <= maxSlide {
            corr = -slide
        } else {
            corr = slide > 0 ? -maxSlide : maxSlide
        }
        positions[i] += t * corr
    }

    /// 腔面积零柔度硬约束，目标A_eq；喉道区只更新目标面积。
    func projectGasArea(dt: Double, env: GasEnvironment, options: SolverOptions) {
        for region in regions {
            let ids = region.vertexIDs
            let count = ids.count
            let a = PolygonMath.signedArea(of: positions, indices: ids)
            region.area = a
            let p = regionPerimeter(region)
            region.perimeter = p
            if region.isThroat {
                region.targetArea = region.area(atPressure: region.imposedPressure, law: law, tensionScale: options.tensionScale)
                continue
            }
            let aTarget = region.equilibriumArea(perimeterNow: p, areaNow: max(a, 1e-9), env: env, law: law,
                                                 tensionScale: options.tensionScale)
            region.targetArea = aTarget
            let c = a - aTarget
            if c > 0 && aTarget <= region.deflatedArea * (1.0 + 1e-5) { continue }
            var grads = [Vector2](repeating: .zero, count: count)
            var wsum = 0.0
            for idx in 0..<count {
                let pPrev = positions[ids[positiveModulo(idx - 1, count)]]
                let pNext = positions[ids[(idx + 1) % count]]
                let g = Vector2(x: 0.5 * (pNext.y - pPrev.y), y: -0.5 * (pNext.x - pPrev.x))
                grads[idx] = g
                wsum += g.lengthSquared / masses[ids[idx]]
            }
            if wsum < 1e-18 { continue }
            let dl = -c / wsum
            for idx in 0..<count {
                let vid = ids[idx]
                positions[vid] += grads[idx] * (dl / masses[vid])
            }
        }
    }

    /// 逐边：拉伸均匀化到平衡拉伸比λ_eq + 极限硬上限。
    func projectEdges(dt: Double, options: SolverOptions) {
        let dt2 = dt * dt
        for i in 0..<vertexCount {
            let j = (i + 1) % vertexCount
            let d = positions[j] - positions[i]
            let len = d.length
            if len < 1e-12 { continue }
            let l0 = restEdgeLengths[i]
            let owner = edgeOwner[i]
            var lamTarget = 1.0
            var depth = 0.05
            if owner >= 0 {
                let region = regions[owner]
                depth = region.depth()
                if region.perimeter0 > 0 {
                    if region.isThroat {
                        let aT = max(region.targetArea ?? region.deflatedArea, region.deflatedArea)
                        lamTarget = (aT / region.deflatedArea).squareRoot()
                    } else if let aT = region.targetArea, region.area > 0 {
                        lamTarget = region.perimeter * (aT / region.area).squareRoot() / region.perimeter0
                    } else {
                        lamTarget = region.perimeter / region.perimeter0
                    }
                }
            }
            let wi = 1.0 / masses[i]
            let wj = 1.0 / masses[j]
            let cap = law.lambdaMax * l0 * 0.999
            let c: Double
            let alpha: Double
            if len > cap {
                c = len - cap
                alpha = 0.0
            } else {
                let lamBase = max(lamTarget, 1.0)
                c = len - l0 * lamBase
                let slope = law.tensionSlope(at: lamBase) * options.tensionScale
                let k = max(2.0 * slope * depth / l0, 1e-3)
                alpha = 1.0 / k
            }
            let denom = wi + wj + alpha / dt2
            let dl = -c / denom
            let g = d * (1.0 / len)
            positions[i] -= g * (wi * dl)
            positions[j] += g * (wj * dl)
        }
    }

    /// 分簇形状匹配：目标 = 参考形状按√(A_target/A_rest)缩放的刚体拟合；质量加权、共享顶点取平均、去整体动量。
    func projectShapeMatching(beta: Double, env: GasEnvironment, options: SolverOptions) {
        var goalSum = [Vector2](repeating: .zero, count: vertexCount)
        var goalCount = [Int](repeating: 0, count: vertexCount)
        for (ci, region) in regions.enumerated() {
            let ids = region.clusterIDs
            let aGoal: Double
            if let t = region.targetArea {
                aGoal = t
            } else if region.isThroat {
                aGoal = region.deflatedArea
            } else {
                aGoal = region.equilibriumArea(perimeterNow: max(region.perimeter, 1e-9), areaNow: max(region.area, 1e-9),
                                               env: env, law: law, tensionScale: options.tensionScale)
            }
            let scale = (max(aGoal, region.deflatedArea) / restAreas[ci]).squareRoot()
            var mSum = 0.0
            var c = Vector2.zero
            var q0 = Vector2.zero
            for i in ids {
                let m = masses[i]
                mSum += m
                c += positions[i] * m
                q0 += restPositions[i] * m
            }
            c *= 1.0 / mSum
            q0 *= 1.0 / mSum
            var a11 = 0.0, a12 = 0.0, a21 = 0.0, a22 = 0.0
            for i in ids {
                let p = positions[i] - c
                let q = (restPositions[i] - q0) * scale
                let m = masses[i]
                a11 += m * p.x * q.x
                a12 += m * p.x * q.y
                a21 += m * p.y * q.x
                a22 += m * p.y * q.y
            }
            let ang = atan2(a21 - a12, a11 + a22)
            let cs = cos(ang)
            let sn = sin(ang)
            for i in ids {
                let q = (restPositions[i] - q0) * scale
                let g = Vector2(x: c.x + cs * q.x - sn * q.y, y: c.y + sn * q.x + cs * q.y)
                goalSum[i] += g
                goalCount[i] += 1
            }
        }
        var disp = [Vector2](repeating: .zero, count: vertexCount)
        var momentum = Vector2.zero
        var mTotal = 0.0
        for i in 0..<vertexCount where goalCount[i] > 0 {
            let goal = goalSum[i] * (1.0 / Double(goalCount[i]))
            let d = (goal - positions[i]) * beta
            disp[i] = d
            momentum += d * masses[i]
            mTotal += masses[i]
        }
        if mTotal <= 0 { return }
        let shift = momentum * (1.0 / mTotal)
        for i in 0..<vertexCount where goalCount[i] > 0 {
            positions[i] += disp[i] - shift
        }
    }

    /// 均匀张力virial压差读数与腔平均拉伸比。
    func updateVirialPressure(options: SolverOptions) {
        for region in regions {
            let p = regionPerimeter(region)
            region.perimeter = p
            let lam = region.perimeter0 > 0 ? p / region.perimeter0 : 1.0
            region.lambdaMean = lam
            region.virialPressure = lam > 1.0 ? tension(lam, options: options) * p / max(region.area, 1e-9) : 0.0
        }
    }
}
