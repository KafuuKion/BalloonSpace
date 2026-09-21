import Foundation

struct CheckRecord: Codable {
    let name: String
    let passed: Bool
    let observed: Double
    let threshold: Double
    let detects: String
    let failureAction: String
}

struct AssetBaseline: Codable {
    let shape: String
    let vertices: Int
    let loops: Int
    let holes: Int
    let totalMassKg: Double
    let materialVertices: Int
    let materialTriangles: Int
    let materialTotalMassKg: Double
    let areasSquareMeters: [String: Double]
    let initialTrueCrossings: [String: Int]
    let rootIndices: [Int]
    let lipIndices: [Int]
    let knotIndices: [Int]
}

struct SelfCheckReport: Codable {
    let checks: [CheckRecord]
    let assets: [AssetBaseline]
    let passed: Bool
}

@main
enum SelfCheckMain {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard let assetsIndex = arguments.firstIndex(of: "--assets"), assetsIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count else {
            fputs("usage: metric-self-check --assets <Resources/meshes> --output <report.json>\n", stderr)
            exit(2)
        }
        let assetsDirectory = URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1])
        let assets = try ["round", "treble"].map {
            try AssetAdapter.load(assetsDirectory.appendingPathComponent("\($0).balloonmesh"))
        }
        var checks: [CheckRecord] = []

        for asset in assets {
            let massError = abs(asset.masses.reduce(0, +) - ProbeMaterial.latexMassKg)
            checks.append(CheckRecord(
                name: "\(asset.shape)-mass-preservation",
                passed: massError <= 1e-12,
                observed: massError,
                threshold: 1e-12,
                detects: "节点质量分配改变2.8g乳胶总质量",
                failureAction: "停止场景运行并修正按真实材料边长分配的质量"
            ))
            let materialMassError = abs(asset.materialMasses.reduce(0, +) - ProbeMaterial.latexMassKg)
            checks.append(CheckRecord(
                name: "\(asset.shape)-material-mass-preservation",
                passed: materialMassError <= 1e-12,
                observed: materialMassError,
                threshold: 1e-12,
                detects: "三角单元质量集总改变2.8g乳胶总质量",
                failureAction: "停止局部形态场景并修正normal三角面积的三节点质量集总"
            ))
            let triangleArea = asset.materialTriangles.reduce(0.0) {
                $0 + abs(ProbeGeometry.signedArea(asset.materialNormal, indices: $1))
            }
            let triangleAreaError = abs(triangleArea - asset.netArea(for: .normal))
            checks.append(CheckRecord(
                name: "\(asset.shape)-material-triangle-area",
                passed: triangleAreaError <= 1e-10,
                observed: triangleAreaError,
                threshold: 1e-10,
                detects: "真实三角网格没有覆盖外环减孔的normal材料域",
                failureAction: "停止局部形态场景并核对资产triangles与MVC内点，不生成替代三角网"
            ))
        }

        if let treble = assets.first(where: { $0.shape == "treble" }) {
            let trueArea = treble.netArea(for: .normal)
            let outerOnly = ProbeGeometry.netArea(treble.normal, loops: treble.rings.filter { $0.kind == "outer" })
            let ignoredHoleError = outerOnly - trueArea
            checks.append(CheckRecord(
                name: "negative-control-ignore-real-hole",
                passed: ignoredHoleError > 1e-4,
                observed: ignoredHoleError,
                threshold: 1e-4,
                detects: "坏实现忽略treble真实孔后把孔面积计入材料面积",
                failureAction: "禁止接入并恢复outer减hole的净面积与面积梯度"
            ))
        }

        let bowtie = [Vec2(x: 0, y: 0), Vec2(x: 1, y: 1), Vec2(x: 0, y: 1), Vec2(x: 1, y: 0)]
        let bowtieLoop = [AssetLoop(start: 0, count: 4, kind: "outer")]
        let bowtieCrossings = ProbeGeometry.trueCrossings(bowtie, loops: bowtieLoop).count
        checks.append(CheckRecord(
            name: "negative-control-crossed-boundary",
            passed: bowtieCrossings == 1,
            observed: Double(bowtieCrossings),
            threshold: 1,
            detects: "坏实现关闭非邻边真交叉检查后会漏过的蝴蝶结轮廓",
            failureAction: "停止轨迹并修正非邻边线段相交判定，不放宽门限"
        ))

        let reference = [Vec2(x: -1, y: -1), Vec2(x: 1, y: -1), Vec2(x: 1, y: 1), Vec2(x: -1, y: 1)]
        let angle = 0.61
        let transformed = reference.map { point in
            Vec2(x: cos(angle) * point.x - sin(angle) * point.y + 3.2,
                 y: sin(angle) * point.x + cos(angle) * point.y - 1.7)
        }
        let equalMass = [Double](repeating: 1, count: reference.count)
        let aligned = ProbeGeometry.rigidRemovedRMS(current: transformed, reference: reference, masses: equalMass)
        let raw = sqrt(zip(transformed, reference).reduce(0.0) {
            let dx = $1.0.x - $1.1.x
            let dy = $1.0.y - $1.1.y
            return $0 + dx * dx + dy * dy
        } / Double(reference.count))
        checks.append(CheckRecord(
            name: "negative-control-raw-displacement-as-deformation",
            passed: aligned < 1e-12 && raw > 1,
            observed: aligned,
            threshold: 1e-12,
            detects: "坏实现把整球平移旋转误报成局部形变",
            failureAction: "修正质量加权刚体对齐后再解释局部形变"
        ))

        var deformed = transformed
        deformed[0] = Vec2(x: deformed[0].x + 0.02, y: deformed[0].y)
        let localDeformation = ProbeGeometry.rigidRemovedRMS(current: deformed, reference: reference, masses: equalMass)
        checks.append(CheckRecord(
            name: "negative-control-local-deformation",
            passed: localDeformation > 0.005,
            observed: localDeformation,
            threshold: 0.005,
            detects: "坏实现过度去除形变后把单点20mm位移吞掉",
            failureAction: "修正对齐只含一个平移与一个旋转，不允许逐点拟合"
        ))

        let rigidVelocity = [Vec2](repeating: Vec2(x: 0.4, y: -0.2), count: reference.count)
        let rigidResidual = ProbeGeometry.residualSpeedRMS(positions: reference, velocities: rigidVelocity, masses: equalMass)
        var localVelocity = rigidVelocity
        localVelocity[0] = Vec2(x: 1.4, y: -0.2)
        let localResidual = ProbeGeometry.residualSpeedRMS(positions: reference, velocities: localVelocity, masses: equalMass)
        checks.append(CheckRecord(
            name: "negative-control-motion-decay",
            passed: rigidResidual < 1e-12 && localResidual > 0.2,
            observed: localResidual,
            threshold: 0.2,
            detects: "坏实现只看质心速度而漏掉局部持续振动",
            failureAction: "保留去平移和转动后的节点速度RMS时序"
        ))

        let baselines = assets.map { asset -> AssetBaseline in
            var areas: [String: Double] = [:]
            var crossings: [String: Int] = [:]
            for frame in AssetFrame.allCases {
                let positions = asset.positions(for: frame)
                areas[frame.rawValue] = ProbeGeometry.netArea(positions, loops: asset.rings)
                crossings[frame.rawValue] = ProbeGeometry.trueCrossings(positions, loops: asset.rings).count
            }
            return AssetBaseline(
                shape: asset.shape,
                vertices: asset.raw.vertexCount,
                loops: asset.rings.count,
                holes: asset.rings.filter { $0.kind == "hole" }.count,
                totalMassKg: asset.masses.reduce(0, +),
                materialVertices: asset.materialNormal.count,
                materialTriangles: asset.materialTriangles.count,
                materialTotalMassKg: asset.materialMasses.reduce(0, +),
                areasSquareMeters: areas,
                initialTrueCrossings: crossings,
                rootIndices: [asset.rootPair.0, asset.rootPair.1],
                lipIndices: [asset.lipPair.0, asset.lipPair.1],
                knotIndices: [asset.knotPair.0, asset.knotPair.1]
            )
        }
        let report = SelfCheckReport(checks: checks, assets: baselines, passed: checks.allSatisfy(\.passed))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(report).write(to: outputURL)
        for check in checks {
            print("\(check.passed ? "PASS" : "FAIL") \(check.name) observed=\(check.observed) threshold=\(check.threshold)")
        }
        if !report.passed { exit(1) }
    }
}
