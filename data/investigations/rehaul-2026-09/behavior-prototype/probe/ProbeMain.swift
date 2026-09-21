import Foundation

struct SceneControl {
    let fill: Double
    let targetFrame: AssetFrame
    let grab: GrabConstraint?
}

enum ProbeParticleDomain {
    case boundary
    case materialTriangles
}

struct ExecutedScene {
    let records: [FrameRecord]
    let positions: [[Vec2]]
    let grabVertex: Int?
    let grabInitialPosition: Vec2?
}

struct AssetInputReport: Codable {
    let shape: String
    let source: String
    let units: String
    let vertexCount: Int
    let outerLoops: Int
    let holeLoops: Int
    let totalLatexMassKg: Double
    let massSource: String
    let frameAreasSquareMeters: [String: Double]
    let frameNeckAxisMeters: [String: Double]
    let frameNeckRootWidthMeters: [String: Double]
    let frameNeckLipWidthMeters: [String: Double]
    let frameKnotWidthMeters: [String: Double]
    let frameInitialTrueCrossings: [String: Int]
    let rootIndices: [Int]
    let lipIndices: [Int]
    let knotIndices: [Int]
    let grabVertex: Int
    let minimumMaterialRestLengthMeters: Double
    let knotRestLengthMeters: Double
    let minimumAngleDualLengthMeters: Double
}

struct ProbeManifest: Codable {
    let date: String
    let commit: String
    let budget: [String: Double]
    let summaries: [SceneSummary]
    let completedScenes: Int
    let failedScenes: Int
    let interpretation: String
}

enum ProbeFailure: Error, CustomStringConvertible {
    case usage
    case scene(String)

    var description: String {
        switch self {
        case .usage: return "usage: behavior-probe --assets <Resources/meshes> --output <results> [--commit <revision>]"
        case let .scene(message): return message
        }
    }
}

enum ProbeProgram {
    static let dt = PrototypeDefaults.timeStep
    static let substeps = PrototypeDefaults.substeps
    static let iterations = PrototypeDefaults.iterations

    static func main(domain: ProbeParticleDomain = .boundary, referenceFactory: (ProbeAsset) throws -> ReferenceShape) throws {
        let args = CommandLine.arguments
        guard let assetsIndex = args.firstIndex(of: "--assets"), assetsIndex + 1 < args.count,
              let outputIndex = args.firstIndex(of: "--output"), outputIndex + 1 < args.count else {
            throw ProbeFailure.usage
        }
        let assetsURL = URL(fileURLWithPath: args[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: args[outputIndex + 1], isDirectory: true)
        let commit = args.firstIndex(of: "--commit").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "unrecorded"
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
        let assets = try ["round", "treble"].map {
            try AssetAdapter.load(assetsURL.appendingPathComponent("\($0).balloonmesh"))
        }

        let inputs = assets.map(makeInputReport)
        try ProbeOutput.writeJSON(inputs, to: outputURL.appendingPathComponent("asset-inputs.json"))
        var summaries: [SceneSummary] = []
        for asset in assets {
            for frame in AssetFrame.allCases {
                let fill = fillValue(frame)
                let name = "static-\(frame.rawValue)"
                let run = try execute(
                    asset: asset,
                    scene: name,
                    initialFrame: frame,
                    steps: 60,
                    gravity: .zero,
                    ground: nil,
                    grabVertex: nil,
                    reference: try referenceFactory(asset),
                    domain: domain
                ) { _, _ in SceneControl(fill: fill, targetFrame: frame, grab: nil) }
                let summary = baseSummary(run: run, asset: asset, scene: name, additional: [
                    ProbeCheck(
                        name: "contour-time-series-recorded",
                        status: "measured",
                        observed: run.records.map(\.rigidRemovedDeformationRMSMeters).max(),
                        threshold: nil,
                        detects: "三态短持有期间轮廓是否持续漂离真实输入，而不是只看末帧",
                        failureAction: "若漂移影响形状辨识，先核对固定参考转角与材料目标是否矛盾"
                    )
                ])
                try save(run: run, summary: summary, asset: asset, output: outputURL, svgFrames: [0, run.records.count - 1])
                summaries.append(summary)
            }

            let cycle = try execute(
                asset: asset,
                scene: "inflation-cycle",
                initialFrame: .deflated,
                steps: 270,
                gravity: .zero,
                ground: nil,
                grabVertex: nil,
                reference: try referenceFactory(asset),
                domain: domain
            ) { frame, _ in
                if frame <= 60 { return SceneControl(fill: 0.5 * Double(frame) / 60.0, targetFrame: frame < 30 ? .deflated : .normal, grab: nil) }
                if frame <= 90 { return SceneControl(fill: 0.5, targetFrame: .normal, grab: nil) }
                if frame <= 150 { return SceneControl(fill: 0.5 + 0.5 * Double(frame - 90) / 60.0, targetFrame: frame < 120 ? .normal : .max, grab: nil) }
                if frame <= 180 { return SceneControl(fill: 1.0, targetFrame: .max, grab: nil) }
                if frame <= 240 { return SceneControl(fill: 1.0 - Double(frame - 180) / 60.0, targetFrame: frame < 210 ? .max : .deflated, grab: nil) }
                return SceneControl(fill: 0.0, targetFrame: .deflated, grab: nil)
            }
            let normalNeck = cycle.records[min(90, cycle.records.count - 1)]
            let maxNeck = cycle.records[min(180, cycle.records.count - 1)]
            let axisGrowth = ratioGrowth(from: normalNeck.neckAxialLengthMeters, to: maxNeck.neckAxialLengthMeters)
            let widthGrowth = ratioGrowth(from: normalNeck.neckRootWidthMeters, to: maxNeck.neckRootWidthMeters)
            let cycleReachedMax = cycle.records.count > 180
            let cycleChecks = [
                ProbeCheck(name: "normal-to-max-neck-axis-growth", status: cycleReachedMax ? (axisGrowth >= 0.01 ? "pass" : "fail") : "not-measured", observed: cycleReachedMax ? axisGrowth : nil, threshold: 0.01, detects: "normal到max只有面积变化但颈没有同时轴向伸长", failureAction: "不通过则重新定义颈材料区或同源充盈耦合，不补播放动画"),
                ProbeCheck(name: "normal-to-max-neck-width-growth", status: cycleReachedMax ? (widthGrowth >= 0.01 ? "pass" : "fail") : "not-measured", observed: cycleReachedMax ? widthGrowth : nil, threshold: 0.01, detects: "normal到max颈根没有同时横向变宽", failureAction: "不通过则修正真实对边材料约束，不用拟合半径代替")
            ]
            let cycleSummary = baseSummary(run: cycle, asset: asset, scene: "inflation-cycle", additional: cycleChecks)
            try save(run: cycle, summary: cycleSummary, asset: asset, output: outputURL, svgFrames: [0, min(90, cycle.records.count - 1), min(180, cycle.records.count - 1), cycle.records.count - 1])
            summaries.append(cycleSummary)

            let groundY = 0.0
            let normalMinY = asset.normal.map(\.y).min() ?? 0
            let translation = Vec2(x: 0, y: groundY - normalMinY)
            let grabVertex = asset.apexOppositeNozzle()
            let initialGrab = asset.normal[grabVertex] + translation
            let axis = Vec2(x: asset.raw.nozzle.axis.x, y: asset.raw.nozzle.axis.y)
            let dragDirection = Vec2(x: -axis.y, y: axis.x)
            let drag = try execute(
                asset: asset,
                scene: "ground-drag-release",
                initialFrame: .normal,
                translation: translation,
                steps: 270,
                gravity: Vec2(x: 0, y: -9.80665),
                ground: Ground(y: groundY),
                grabVertex: grabVertex,
                reference: try referenceFactory(asset),
                domain: domain
            ) { frame, kernel in
                if frame <= 60 { return SceneControl(fill: 0.5, targetFrame: .normal, grab: nil) }
                if frame <= 120 {
                    let fraction = Double(frame - 60) / 60.0
                    let target = initialGrab + dragDirection * (0.08 * fraction)
                    return SceneControl(fill: 0.5, targetFrame: .normal, grab: GrabConstraint(vertex: grabVertex, target: target))
                }
                if frame <= 150 {
                    let target = initialGrab + dragDirection * 0.08
                    return SceneControl(fill: 0.5, targetFrame: .normal, grab: GrabConstraint(vertex: grabVertex, target: target))
                }
                return SceneControl(fill: 0.5, targetFrame: .normal, grab: nil)
            }
            let dragged = Array(drag.records.dropFirst(min(60, drag.records.count)).prefix(90))
            let released = drag.records.count > 151 ? Array(drag.records.dropFirst(151)) : []
            let quarter = max(released.count / 4, 1)
            let releaseFirst = mean(released.prefix(quarter).map(\.residualSpeedRMSMetersPerSecond))
            let releaseLast = mean(released.suffix(quarter).map(\.residualSpeedRMSMetersPerSecond))
            let peakLocal = dragged.map(\.rigidRemovedDeformationRMSMeters).max() ?? 0
            let dragReached = drag.records.count > 120
            let releaseReached = drag.records.count > 240
            let dragChecks = [
                ProbeCheck(name: "drag-local-deformation", status: dragReached ? (peakLocal >= 0.001 ? "pass" : "fail") : "not-measured", observed: dragReached ? peakLocal : nil, threshold: 0.001, detects: "受限拖拽只搬动整球而没有至少1mm局部软形变", failureAction: "不通过则调整抓取与局部材料约束的同循环耦合"),
                ProbeCheck(name: "release-motion-decay", status: releaseReached ? (releaseLast < releaseFirst ? "pass" : "fail") : "not-measured", observed: releaseReached && releaseFirst > 0 ? releaseLast / releaseFirst : nil, threshold: 1.0, detects: "松手后去刚体局部运动没有衰减", failureAction: "不通过则检查阻尼、约束注能与接触循环，不用末帧截图替代")
            ]
            let dragSummary = baseSummary(run: drag, asset: asset, scene: "ground-drag-release", additional: dragChecks)
            let peakIndex = drag.records.enumerated().max(by: { $0.element.rigidRemovedDeformationRMSMeters < $1.element.rigidRemovedDeformationRMSMeters })?.offset ?? 0
            try save(run: drag, summary: dragSummary, asset: asset, output: outputURL, svgFrames: [0, peakIndex, drag.records.count - 1])
            summaries.append(dragSummary)

            let deflatedMinY = asset.deflated.map(\.y).min() ?? 0
            let idleTranslation = Vec2(x: 0, y: groundY - deflatedMinY)
            let idle = try execute(
                asset: asset,
                scene: "deflated-ground-idle",
                initialFrame: .deflated,
                translation: idleTranslation,
                steps: 240,
                gravity: Vec2(x: 0, y: -9.80665),
                ground: Ground(y: groundY),
                grabVertex: nil,
                reference: try referenceFactory(asset),
                domain: domain
            ) { _, _ in SceneControl(fill: 0, targetFrame: .deflated, grab: nil) }
            let idleQuarter = max(idle.records.count / 4, 1)
            let idleFirst = mean(idle.records.prefix(idleQuarter).map(\.residualSpeedRMSMetersPerSecond))
            let idleLast = mean(idle.records.suffix(idleQuarter).map(\.residualSpeedRMSMetersPerSecond))
            let idleReached = idle.records.count > 180
            let idleChecks = [ProbeCheck(name: "idle-motion-decay", status: idleReached ? (idleLast < idleFirst ? "pass" : "fail") : "not-measured", observed: idleReached && idleFirst > 0 ? idleLast / idleFirst : nil, threshold: 1.0, detects: "放气态落地后局部运动未衰减", failureAction: "不通过则定位材料、面积或接触约束的持续注能")]
            let idleSummary = baseSummary(run: idle, asset: asset, scene: "deflated-ground-idle", additional: idleChecks)
            try save(run: idle, summary: idleSummary, asset: asset, output: outputURL, svgFrames: [0, idle.records.count - 1])
            summaries.append(idleSummary)
        }

        let manifest = ProbeManifest(
            date: "2026-09-21",
            commit: commit,
            budget: ["dt_s": dt, "substeps": Double(substeps), "iterations": Double(iterations)],
            summaries: summaries,
            completedScenes: summaries.filter { $0.status == "ran-to-end" }.count,
            failedScenes: summaries.filter { $0.status == "failed" }.count,
            interpretation: "ran-to-end只表示执行到末帧，不表示行为通过。measured和not-measured均不构成通过。"
        )
        try ProbeOutput.writeJSON(manifest, to: outputURL.appendingPathComponent("manifest.json"))
        print("RESULT scenes=\(summaries.count) complete=\(manifest.completedScenes) failed=\(manifest.failedScenes)")
    }

    static func execute(
        asset: ProbeAsset,
        scene: String,
        initialFrame: AssetFrame,
        translation: Vec2 = .zero,
        steps: Int,
        gravity: Vec2,
        ground: Ground?,
        grabVertex: Int?,
        reference: ReferenceShape,
        domain: ProbeParticleDomain = .boundary,
        fixedVertices: [Int] = [],
        control: (Int, Kernel) -> SceneControl
    ) throws -> ExecutedScene {
        var initialState: ParticleState
        switch domain {
        case .boundary: initialState = asset.makeState(frame: initialFrame, translation: translation)
        case .materialTriangles: initialState = asset.makeMaterialState(frame: initialFrame, translation: translation)
        }
        for vertex in fixedVertices {
            guard initialState.inverseMasses.indices.contains(vertex) else {
                throw ProbeFailure.scene("\(asset.shape): fixed vertex \(vertex) outside particle state")
            }
            initialState.inverseMasses[vertex] = 0
        }
        var kernel = try Kernel(state: initialState, reference: reference)
        let initialPositions = kernel.state.positions
        let initialCrossingSet = Set(ProbeGeometry.trueCrossings(initialPositions, loops: asset.rings))
        var records: [FrameRecord] = []
        var states: [[Vec2]] = []
        let grabInitial: Vec2? = grabVertex.map { initialPositions[$0] }

        for frame in 0...steps {
            let input = control(frame, kernel)
            kernel.setFill(input.fill)
            kernel.setGrab(input.grab)
            let result: StepResult?
            if frame == 0 {
                result = nil
            } else {
                result = kernel.step(dt: dt, substeps: substeps, iterations: iterations, gravity: gravity, ground: ground)
            }
            let diagnostics = result?.diagnostics ?? kernel.currentDiagnostics(ground: ground)
            let current = result?.positions ?? kernel.state.positions
            let velocities = result?.velocities ?? kernel.state.velocities
            let target: [Vec2]
            let measurementMasses: [Double]
            let triangleMeasurement: TriangleMeasurement?
            let boundaryDeformation: Double?
            let boundaryResidualSpeed: Double?
            switch domain {
            case .boundary:
                target = asset.positions(for: input.targetFrame)
                measurementMasses = asset.masses
                triangleMeasurement = nil
                boundaryDeformation = nil
                boundaryResidualSpeed = nil
            case .materialTriangles:
                target = asset.materialPositions(for: input.targetFrame)
                measurementMasses = asset.materialMasses
                triangleMeasurement = ProbeGeometry.triangleMeasurement(current: current, reference: asset.materialNormal, triangles: asset.materialTriangles)
                boundaryDeformation = ProbeGeometry.rigidRemovedRMS(
                    current: Array(current.prefix(asset.raw.vertexCount)),
                    reference: asset.positions(for: input.targetFrame),
                    masses: asset.masses
                )
                boundaryResidualSpeed = ProbeGeometry.residualSpeedRMS(
                    positions: Array(current.prefix(asset.raw.vertexCount)),
                    velocities: Array(velocities.prefix(asset.raw.vertexCount)),
                    masses: asset.masses
                )
            }
            let measurement = ProbeGeometry.measurement(current: current, reference: target, velocities: velocities, masses: measurementMasses, loops: asset.rings)
            let crossingSet = Set(measurement.trueCrossings)
            let newCrossings = crossingSet.subtracting(initialCrossingSet).count
            let followError = input.grab.map { ProbeGeometry.distance(current[$0.vertex], $0.target) }
            records.append(FrameRecord(
                shape: asset.shape,
                scene: scene,
                frame: frame,
                timeSeconds: Double(frame) * dt,
                fill: input.fill,
                targetState: input.targetFrame.rawValue,
                actualNetAreaSquareMeters: diagnostics.actualNetArea,
                holeAreaSquareMeters: measurement.holeAreaSquareMeters,
                areaGoalSquareMeters: diagnostics.areaGoal,
                areaResidualSquareMeters: diagnostics.areaResidual,
                constitutivePressureNewtonsPerMeter: diagnostics.constitutivePressure2D,
                solverPressureNewtonsPerMeter: diagnostics.solverAreaPressure,
                neckAxialLengthMeters: diagnostics.neck?.axialLength,
                neckRootWidthMeters: diagnostics.neck?.rootWidth,
                neckLipWidthMeters: diagnostics.neck?.tipWidth,
                rigidRemovedDeformationRMSMeters: measurement.rigidRemovedRMSMeters,
                boundaryRigidRemovedDeformationRMSMeters: boundaryDeformation,
                grabFollowingErrorMeters: followError,
                residualSpeedRMSMetersPerSecond: measurement.residualSpeedRMSMetersPerSecond,
                boundaryResidualSpeedRMSMetersPerSecond: boundaryResidualSpeed,
                initialTrueCrossings: initialCrossingSet.count,
                trueCrossings: crossingSet.count,
                newTrueCrossings: newCrossings,
                invertedTriangleCount: triangleMeasurement?.invertedCount,
                minimumTriangleSignedAreaRatio: triangleMeasurement?.minimumSignedAreaRatio,
                maxEdgeStrain: diagnostics.maxEdgeStrain,
                maxGroundPenetrationMeters: diagnostics.maxGroundPenetration,
                stateFinite: diagnostics.isFinite,
                ringOrientationValid: diagnostics.ringOrientationValid,
                topologyValid: diagnostics.topologyValid,
                substepsCompleted: diagnostics.substepsCompleted,
                stepCostSeconds: result?.elapsedSeconds ?? 0,
                substepCostSeconds: diagnostics.substepsCompleted > 0 ? (result?.elapsedSeconds ?? 0) / Double(diagnostics.substepsCompleted) : nil,
                failure: result?.failure?.rawValue
            ))
            states.append(current)
            if result?.failure != nil { break }
        }
        return ExecutedScene(records: records, positions: states, grabVertex: grabVertex, grabInitialPosition: grabInitial)
    }

    static func baseSummary(run: ExecutedScene, asset: ProbeAsset, scene: String, additional: [ProbeCheck]) -> SceneSummary {
        let finite = run.records.allSatisfy(\.stateFinite)
        let orientation = run.records.allSatisfy(\.ringOrientationValid)
        let topology = run.records.allSatisfy(\.topologyValid)
        let peakNewCrossings = run.records.map(\.newTrueCrossings).max() ?? 0
        let peakPenetration = run.records.map(\.maxGroundPenetrationMeters).max() ?? 0
        let kernelFailure = run.records.compactMap(\.failure).first
        var standardChecks = [
            ProbeCheck(name: "finite-state", status: finite ? "pass" : "fail", observed: finite ? 1 : 0, threshold: 1, detects: "位置、速度或乘子出现非有限值", failureAction: "立即停止候选，不用限幅遮盖"),
            ProbeCheck(name: "ring-orientation", status: orientation ? "pass" : "fail", observed: orientation ? 1 : 0, threshold: 1, detects: "外环或孔环相对输入发生翻转", failureAction: "停止轨迹并修正材料、面积或接触约束"),
            ProbeCheck(name: "topology", status: topology && peakNewCrossings == 0 ? "pass" : "fail", observed: Double(peakNewCrossings), threshold: 0, detects: "非邻边新增真交叉", failureAction: "停止轨迹；本内核没有CCD，不得把该场景写成通过"),
            ProbeCheck(name: "ground-penetration", status: peakPenetration <= 1e-5 ? "pass" : "fail", observed: peakPenetration, threshold: 1e-5, detects: "子步结束仍穿过地面超过0.01mm", failureAction: "修正接触循环或报告失败，不放宽门限"),
            ProbeCheck(name: "kernel-step-failure", status: kernelFailure == nil ? "pass" : "fail", observed: kernelFailure == nil ? 0 : 1, threshold: 0, detects: "内核明确返回整个积分步失败", failureAction: "保留已写时序并停止该场景")
        ]
        let invertedTriangles = run.records.compactMap(\.invertedTriangleCount)
        let minimumTriangleRatio = run.records.compactMap(\.minimumTriangleSignedAreaRatio).min()
        if let peakInverted = invertedTriangles.max() {
            standardChecks.append(ProbeCheck(
                name: "triangle-orientation",
                status: peakInverted == 0 ? "pass" : "fail",
                observed: Double(peakInverted),
                threshold: 0,
                detects: "局部二维形态单元相对normal参考发生反向",
                failureAction: "停止轨迹并保留首个反向单元，不调门限掩盖"
            ))
        }
        let checks = standardChecks + additional
        let failed = checks.contains { $0.status == "fail" }
        let costs = run.records.dropFirst().compactMap(\.substepCostSeconds)
        let firstFailureIndex = run.records.firstIndex { $0.failure != nil }
        let firstFailureCrossings: [CrossingEvidence]
        if let firstFailureIndex {
            let positions = run.positions[firstFailureIndex]
            firstFailureCrossings = ProbeGeometry.trueCrossings(positions, loops: asset.rings).prefix(12).map { crossing in
                CrossingEvidence(
                    edgeA: [crossing.edgeA0, crossing.edgeA1],
                    edgeB: [crossing.edgeB0, crossing.edgeB1],
                    edgeAEndpointsMeters: [[positions[crossing.edgeA0].x, positions[crossing.edgeA0].y], [positions[crossing.edgeA1].x, positions[crossing.edgeA1].y]],
                    edgeBEndpointsMeters: [[positions[crossing.edgeB0].x, positions[crossing.edgeB0].y], [positions[crossing.edgeB1].x, positions[crossing.edgeB1].y]]
                )
            }
        } else {
            firstFailureCrossings = []
        }
        return SceneSummary(
            shape: asset.shape,
            scene: scene,
            status: failed ? "failed" : "ran-to-end",
            frameCount: run.records.count,
            grabVertex: run.grabVertex,
            grabInitialPositionMeters: run.grabInitialPosition.map { [$0.x, $0.y] },
            checks: checks,
            peakRigidRemovedDeformationMeters: run.records.map(\.rigidRemovedDeformationRMSMeters).max() ?? 0,
            peakBoundaryRigidRemovedDeformationMeters: run.records.compactMap(\.boundaryRigidRemovedDeformationRMSMeters).max(),
            peakFollowingErrorMeters: run.records.compactMap(\.grabFollowingErrorMeters).max(),
            peakResidualSpeedMetersPerSecond: run.records.map(\.residualSpeedRMSMetersPerSecond).max() ?? 0,
            peakNewTrueCrossings: peakNewCrossings,
            peakInvertedTriangles: invertedTriangles.max(),
            minimumTriangleSignedAreaRatio: minimumTriangleRatio,
            peakGroundPenetrationMeters: peakPenetration,
            medianSubstepCostSeconds: ProbeOutput.percentile(Array(costs), fraction: 0.5),
            p99SubstepCostSeconds: ProbeOutput.percentile(Array(costs), fraction: 0.99),
            failure: kernelFailure,
            firstFailureFrame: firstFailureIndex.map { run.records[$0].frame },
            firstFailureCrossings: firstFailureCrossings
        )
    }

    static func save(run: ExecutedScene, summary: SceneSummary, asset: ProbeAsset, output: URL, svgFrames: [Int]) throws {
        let prefix = "\(asset.shape)-\(summary.scene)"
        try ProbeOutput.writeCSV(run.records, to: output.appendingPathComponent("\(prefix).csv"))
        try ProbeOutput.writeJSON(summary, to: output.appendingPathComponent("\(prefix)-summary.json"))
        for index in Set(svgFrames).sorted() where run.positions.indices.contains(index) {
            try ProbeOutput.writeSVG(
                positions: run.positions[index],
                loops: asset.rings,
                asset: asset,
                title: "\(asset.shape) \(summary.scene) frame \(run.records[index].frame)",
                grabVertex: run.grabVertex,
                to: output.appendingPathComponent("\(prefix)-f\(run.records[index].frame).svg")
            )
        }
        print("SCENE shape=\(asset.shape) scene=\(summary.scene) status=\(summary.status) frames=\(summary.frameCount)")
    }

    static func makeInputReport(_ asset: ProbeAsset) -> AssetInputReport {
        var areas: [String: Double] = [:]
        var axis: [String: Double] = [:]
        var root: [String: Double] = [:]
        var lip: [String: Double] = [:]
        var knot: [String: Double] = [:]
        var crossings: [String: Int] = [:]
        for frame in AssetFrame.allCases {
            let positions = asset.positions(for: frame)
            let neck = ProbeGeometry.neckDimensions(positions, root: asset.rootPair, lip: asset.lipPair)
            areas[frame.rawValue] = ProbeGeometry.netArea(positions, loops: asset.rings)
            axis[frame.rawValue] = neck.axis
            root[frame.rawValue] = neck.root
            lip[frame.rawValue] = neck.lip
            knot[frame.rawValue] = ProbeGeometry.distance(positions[asset.knotPair.0], positions[asset.knotPair.1])
            crossings[frame.rawValue] = ProbeGeometry.trueCrossings(positions, loops: asset.rings).count
        }
        return AssetInputReport(
            shape: asset.shape,
            source: asset.sourceURL.path,
            units: asset.raw.units,
            vertexCount: asset.raw.vertexCount,
            outerLoops: asset.rings.filter { $0.kind == "outer" }.count,
            holeLoops: asset.rings.filter { $0.kind == "hole" }.count,
            totalLatexMassKg: asset.masses.reduce(0, +),
            massSource: "产品内核与参考试验共用乳胶质量0.0028kg，按deflated材料边长分到真实边界节点",
            frameAreasSquareMeters: areas,
            frameNeckAxisMeters: axis,
            frameNeckRootWidthMeters: root,
            frameNeckLipWidthMeters: lip,
            frameKnotWidthMeters: knot,
            frameInitialTrueCrossings: crossings,
            rootIndices: [asset.rootPair.0, asset.rootPair.1],
            lipIndices: [asset.lipPair.0, asset.lipPair.1],
            knotIndices: [asset.knotPair.0, asset.knotPair.1],
            grabVertex: asset.apexOppositeNozzle(),
            minimumMaterialRestLengthMeters: asset.raw.unstretchedEdgeLength.min() ?? .nan,
            knotRestLengthMeters: ProbeGeometry.distance(asset.deflated[asset.knotPair.0], asset.deflated[asset.knotPair.1]),
            minimumAngleDualLengthMeters: asset.makeReferenceShape().angleConstraints.map(\.dualLength).min() ?? .nan
        )
    }

    static func fillValue(_ frame: AssetFrame) -> Double {
        switch frame {
        case .deflated: return 0
        case .normal: return 0.5
        case .max: return 1
        }
    }

    static func ratioGrowth(from: Double?, to: Double?) -> Double {
        guard let from, let to, from > 1e-12 else { return -Double.infinity }
        return to / from - 1
    }

    static func mean<S: Sequence>(_ values: S) -> Double where S.Element == Double {
        var sum = 0.0
        var count = 0
        for value in values { sum += value; count += 1 }
        return count > 0 ? sum / Double(count) : .nan
    }
}
