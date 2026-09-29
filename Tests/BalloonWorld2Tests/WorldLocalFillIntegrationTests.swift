import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class WorldLocalFillIntegrationTests: XCTestCase {
    func testQ82CommittedSeedRetryStartsNewtonFromFeasibleMesh() throws {
        let (asset, map) = try fixture(timeScaledTransport: true)
        var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        let positions = try XCTUnwrap(kernel.reference.inflationReferenceGeometry).positions(at: 0.05)
        kernel.setFill(0.05)
        kernel.updateActiveInflationReference(mode: .sharedGeometry)
        kernel.state.positions = positions
        kernel.state.previousPositions = positions
        let boundary = Set(kernel.reference.rings.flatMap(\.indices))
        let triangle = try XCTUnwrap(kernel.materialTriangles.first {
            $0.indices.contains { !boundary.contains($0) }
        })
        let moved = try XCTUnwrap(triangle.indices.first { !boundary.contains($0) })
        let edge = triangle.indices.filter { $0 != moved }
        let displacement = positions[edge[0]] + positions[edge[1]] - positions[moved] * 2
        let h = 1.0 / 240.0
        kernel.state.velocities[moved] = displacement / h
        XCTAssertLessThan(kernel.feasiblePredictionScale(positions: positions,
            displacements: positions.indices.map { $0 == moved ? displacement : .zero }), 1)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        func run(retry: Bool) throws -> WorldStepResult {
            var configuration = WorldConfiguration()
            configuration.maxSplitDepth = 0
            configuration.q82TriangleSeedRetryFromCommittedStart = retry
            var world = try World(bodies: [kernel], configuration: configuration)
            world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
            try world.enableLocalFill(map, body: 0)
            return world.step(dt: h, substeps: 1, gravity: .zero)
        }
        let original = try run(retry: false)
        let candidate = try run(retry: true)
        let blocked = try XCTUnwrap(original.failure)
        print("Q82_SEED_RETRY_SHORT original=\(original.stopReason) candidate=\(candidate.stopReason) retries=\(candidate.segments.filter(\.q82TriangleSeedRetriedFromCommittedStart).count) seedScale=\(blocked.seedTriangleScale) seedTriangle=\(blocked.seedLimitingTriangle) seedConstraints=\(blocked.seedConstraints.count) seedRetryBlock=\(blocked.seedRetryBlock) seedConstraintSummary=\(Self.seedConstraintSummary(blocked.seedConstraints))")
        XCTAssertEqual(original.stopReason, .seedTriangleInfeasible)
        XCTAssertTrue(blocked.seedConstraints.isEmpty)
        XCTAssertEqual(Self.seedConstraintSummary(blocked.seedConstraints), "none")
        XCTAssertLessThan(blocked.seedTriangleScale, 1)
        XCTAssertGreaterThanOrEqual(blocked.seedLimitingTriangle, 0)
        XCTAssertEqual(blocked.seedRetryBlock, "disabled")
        XCTAssertTrue(candidate.stopReason.isSuccess)
        XCTAssertEqual(candidate.segments.filter(\.q82TriangleSeedRetriedFromCommittedStart).count, 1)
    }

    func testQ82SeedConstraintSummaryNamesWindowGroundAndBody() {
        let window = WorldSeedConstraint(point: 1, edge0: 2, edge1: 3, pointOwner: 0, edgeOwner: -5,
                                         edgeParameter: 0.25, normal: Vec2(x: 1, y: 0), eventFraction: 0.5)
        let ground = WorldSeedConstraint(point: 4, edge0: -1, edge1: -1, pointOwner: 0, edgeOwner: 0,
                                         edgeParameter: 0, normal: Vec2(x: 0, y: 1), eventFraction: 0.25)
        let body = WorldSeedConstraint(point: 6, edge0: 7, edge1: 8, pointOwner: 0, edgeOwner: 1,
                                       edgeParameter: 0.5, normal: Vec2(x: 0, y: 1), eventFraction: 0.125)
        XCTAssertEqual(Self.seedConstraintSummary([]), "none")
        XCTAssertEqual(Self.seedConstraintSummary([window, ground, body]),
                       "window:0/4@0.5,ground:0@0.25,body:0/1@0.125")
    }

    func testQ82SyntheticTriangleSeedCanCommitBySplittingTheStep() throws {
        let (asset, map) = try fixture(timeScaledTransport: true)
        var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        let positions = try XCTUnwrap(kernel.reference.inflationReferenceGeometry).positions(at: 0.05)
        kernel.setFill(0.05)
        kernel.updateActiveInflationReference(mode: .sharedGeometry)
        kernel.state.positions = positions
        kernel.state.previousPositions = positions
        let boundary = Set(kernel.reference.rings.flatMap(\.indices))
        let triangle = try XCTUnwrap(kernel.materialTriangles.first {
            $0.indices.contains { !boundary.contains($0) }
        })
        let moved = try XCTUnwrap(triangle.indices.first { !boundary.contains($0) })
        let edge = triangle.indices.filter { $0 != moved }
        let displacement = positions[edge[0]] + positions[edge[1]] - positions[moved] * 2
        let h = 1.0 / 240.0
        kernel.state.velocities[moved] = displacement / h
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        var configuration = WorldConfiguration()
        configuration.q82TriangleSeedRetryFromCommittedStart = false
        var world = try World(bodies: [kernel], configuration: configuration)
        world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
        try world.enableLocalFill(map, body: 0)
        let split = world.step(dt: h, substeps: 1, gravity: .zero)
        print("Q82_SEED_SPLIT_SHORT stop=\(split.stopReason) splits=\(split.splits) segments=\(split.segments.count) causes=\(split.splitCauses)")
        XCTAssertTrue(split.stopReason.isSuccess)
        XCTAssertGreaterThan(split.splits, 0)
    }

    func testQ82ObjectiveMaterialDampingIsRotationInvariant() throws {
        let start = [Vec2(x: 0, y: 0), Vec2(x: 0.12, y: 0), Vec2(x: 0, y: 0.10)]
        let end = [Vec2(x: 0.01, y: -0.02), Vec2(x: 0.14, y: 0.02), Vec2(x: 0.02, y: 0.13)]
        let triangle = try TriangleShapeConstraint(i0: 0, i1: 1, i2: 2,
                                                    referencePositions: start, shearModulusMu2D: 1)
        let metric = triangle.metric(referencePositions: start)
        let rows = triangle.objectiveStrainRateComponents(start: start, positions: end, metric: metric)
        let angle = 0.57
        let c = cos(angle), s = sin(angle)
        let rotated = end.map { Vec2(x: c * $0.x - s * $0.y, y: s * $0.x + c * $0.y) }
        let rotatedRows = triangle.objectiveStrainRateComponents(start: start, positions: rotated, metric: metric)
        func energy(_ rows: TriangleFrozenStrainRateComponents) -> Double {
            0.5 * (rows.r0 * rows.r0 + rows.r1 * rows.r1 + rows.r2 * rows.r2)
        }
        XCTAssertEqual(energy(rows), energy(rotatedRows), accuracy: 1e-14)
        let torque = (0..<3).reduce(0.0) { total, vertex in
            let gradient = rows.g0[vertex] * rows.r0 + rows.g1[vertex] * rows.r1
                + rows.g2[vertex] * rows.r2
            return total + Vec2.cross(end[vertex], gradient)
        }
        XCTAssertLessThan(abs(torque), 1e-14)
        let epsilon = 1e-7
        for vertex in 0..<3 {
            let gradient = rows.g0[vertex] * rows.r0 + rows.g1[vertex] * rows.r1
                + rows.g2[vertex] * rows.r2
            for axis in 0..<2 {
                var plus = end, minus = end
                let shift = axis == 0 ? Vec2(x: epsilon, y: 0) : Vec2(x: 0, y: epsilon)
                plus[vertex] = end[vertex] + shift
                minus[vertex] = end[vertex] - shift
                let plusEnergy = energy(triangle.objectiveStrainRateComponents(start: start, positions: plus, metric: metric))
                let minusEnergy = energy(triangle.objectiveStrainRateComponents(start: start, positions: minus, metric: metric))
                let finiteDifference = (plusEnergy - minusEnergy) / (2 * epsilon)
                XCTAssertEqual(finiteDifference, axis == 0 ? gradient.x : gradient.y, accuracy: 1e-8)
            }
        }
    }

    private struct Supplement: Decodable { let maxNeckDisplacement: [Vector2] }

    func testBundledDonutUsesOneWorldGasCell() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/donut.balloonmesh")))
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        XCTAssertEqual(registration.chamberLoops?.count, 2)
        XCTAssertEqual(registration.regions.filter { !$0.isThroat }.count, 6)
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset)], settings: settings)
        XCTAssertEqual(scene.snapshot().bodies.count, 1)
        XCTAssertEqual(try scene.step(realElapsed: 1.0 / 240.0).bodies.count, 1)
    }

    private func fixture(directory: URL? = nil, shape: String = "notes",
                         timeScaledTransport: Bool = false,
                         omegaWidth: Double? = nil,
                         materialOmegaWidth: Double? = nil,
                         physicalScale: Double = 1) throws -> (BalloonMeshAsset, P3LocalFillMap) {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let directory = directory ?? root.appendingPathComponent("data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25/assets")
        let data = try Data(contentsOf: directory.appendingPathComponent("\(shape).balloonmesh"))
        let original = try BalloonMeshAsset.load(data)
        let asset = try World2ProductProbe.scaledAsset(original, by: physicalScale)
        let rawSidecar = try JSONDecoder().decode(P3LFAssetAdapter.Sidecar.self,
            from: Data(contentsOf: directory.appendingPathComponent("\(shape).ssf.json")))
        let sidecar: P3LFAssetAdapter.Sidecar
        if physicalScale == 1 {
            sidecar = rawSidecar
        } else {
            let neck = try XCTUnwrap(rawSidecar.neck)
            sidecar = P3LFAssetAdapter.Sidecar(lambdaRef: rawSidecar.lambdaRef,
                neck: .init(O: neck.O.map { $0 * physicalScale }, uJ: neck.uJ * physicalScale,
                            u_r: neck.u_r * physicalScale, neckVertices: neck.neckVertices,
                            u_B: neck.u_B.map { $0 * physicalScale }, bandSides: neck.bandSides))
        }
        let displacement = try JSONDecoder().decode(Supplement.self, from: data).maxNeckDisplacement
            .map { $0 * physicalScale }
        let mesh = try P3LFAssetAdapter.make(asset: asset, sidecar: sidecar, maxNeckDisplacement: displacement)
        var variant = P3LFVariant()
        variant.q82ConservativeTransport = true
        variant.q82TimeScaledTransport = timeScaledTransport
        variant.q82MaterialOmegaWidth = materialOmegaWidth
        var parameters = P3LFParameters()
        if let omegaWidth { parameters.omegaWidth = omegaWidth }
        let map = try P3LocalFillMap(partition: P3LFPartition.make(mesh: mesh, parameters: parameters),
                                     setting: P3LFSetting(.kappa), parameters: parameters, variant: variant)
        return (asset, map)
    }

    private func rawTriangleArea(_ fills: [Double], mesh: P3LFMesh) -> Double {
        mesh.triangles.enumerated().reduce(0.0) { total, item in
            let triangle = item.element
            let a = mesh.rawPosition(triangle[0], fill: fills[item.offset])
            let b = mesh.rawPosition(triangle[1], fill: fills[item.offset])
            let c = mesh.rawPosition(triangle[2], fill: fills[item.offset])
            return total + 0.5 * Vec2.cross(b - a, c - a)
        }
    }

    private func maxAdjacentTriangleFillDifference(_ fills: [Double], mesh: P3LFMesh) -> Double {
        var ownerByEdge: [Int: Int] = [:]
        var maximum = 0.0
        for (triangleIndex, triangle) in mesh.triangles.enumerated() {
            for edgeIndex in 0..<3 {
                let a = triangle[edgeIndex]
                let b = triangle[(edgeIndex + 1) % 3]
                let key = min(a, b) * mesh.vertexCount + max(a, b)
                if let other = ownerByEdge[key] {
                    maximum = max(maximum, abs(fills[triangleIndex] - fills[other]))
                } else {
                    ownerByEdge[key] = triangleIndex
                }
            }
        }
        return maximum
    }

    func testExternalNeckChainAssetsOptInWhenProvided() throws {
        guard let path = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"] else {
            throw XCTSkip("Set P3LF_NECK_ASSETS to the seven-shape neck-chain asset directory")
        }
        let root = URL(fileURLWithPath: path)
        for shape in ["round", "heart", "bunny", "rabbit-cookie", "donut", "notes", "treble"] {
            do {
                let folder = shape == "round" ? "round-final" : shape
                let (asset, map) = try fixture(directory: root.appendingPathComponent(folder), shape: shape)
                XCTAssertGreaterThan(map.partition.waistRegions.count, 0, "\(shape) waist partition")
                var world = try world(asset: asset)
                if shape == "donut" {
                    let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
                        from: JSONEncoder().encode(asset)))
                    XCTAssertEqual(registration.chamberLoops?.count, 2)
                    XCTAssertEqual(registration.regions.filter { !$0.isThroat }.count, 6)
                    for fill in [0.0, 0.5, 1.0] {
                        XCTAssertEqual(registration.response.targetArea.area(at: fill), map.totalArea.area(at: fill),
                                       accuracy: 1e-10)
                    }
                    var settings = PhysicsSettings()
                    settings.gravity = 0
                    let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset)], settings: settings)
                    XCTAssertEqual(scene.snapshot().bodies.count, 1)
                    XCTAssertEqual(try scene.step(realElapsed: 1.0 / 240.0).bodies.count, 1)
                    XCTAssertEqual(try scene.renderSnapshotBalloons().count, 1)
                }
                try world.enableLocalFill(map, body: 0)
                world.gasInflateOnce(body: 0)
                guard case .committed = world.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
                    XCTFail("\(shape) neck-chain World segment did not commit")
                    continue
                }
                XCTAssertNotNil(world.localFills[0])
                var ledgerWorld = try self.world(asset: asset, ledger: true)
                try ledgerWorld.enableLocalFill(map, body: 0)
                ledgerWorld.gasInflateOnce(body: 0)
                guard case .committed(let ledgerPiece) = ledgerWorld.advanceSegment(
                    h: 1.0 / 240.0, gravity: .zero, splitDepth: 0
                ) else {
                    XCTFail("\(shape) neck-chain ledger segment did not commit")
                    continue
                }
                XCTAssertTrue(ledgerPiece.gasInputWork.isFinite, "\(shape) mole work")
                XCTAssertTrue(ledgerPiece.localFillEventWork.isFinite, "\(shape) material event work")
            } catch {
                XCTFail("\(shape): \(error)")
            }
        }
    }

    func testQ82QuadraticTriangleAreaRootMatchesReferenceWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_QUADRATIC_EQUIVALENCE"] == "1",
              let path = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"] else {
            throw XCTSkip("Set P3LF_Q82_QUADRATIC_EQUIVALENCE=1 and P3LF_NECK_ASSETS")
        }
        let root = URL(fileURLWithPath: path)
        let endpointFills = [1e-6, 0.5, 1.0 - 1e-6]
        for shape in ["round", "heart", "bunny", "rabbit-cookie", "donut", "notes", "treble"] {
            let folder = shape == "round" ? "round-final" : shape
            let (_, map) = try fixture(directory: root.appendingPathComponent(folder), shape: shape)
            let states = endpointFills.map { Array(repeating: $0, count: map.regionCount) }
                + [map.regionCount > 1
                    ? (0..<map.regionCount).map { 0.2 + 0.6 * Double($0) / Double(map.regionCount - 1) }
                    : [0.5]]
            for (stateIndex, regions) in states.enumerated() {
                let targets: [Double]
                if stateIndex < endpointFills.count {
                    targets = [map.totalArea.area(at: endpointFills[stateIndex])]
                } else {
                    let vertex = map.baseVertexFills(regions)
                    let baseline = map.mesh.triangles.map { triangle in
                        triangle.reduce(0.0) { $0 + vertex[$1] } / 3.0
                    }
                    targets = [-0.49, 0.0, 0.49].map { shift in
                        let fills = baseline.map { min(max($0 + shift, 0.0), 1.0) }
                        return rawTriangleArea(fills, mesh: map.mesh)
                    }
                }
                for (targetIndex, target) in targets.enumerated() {
                    let reference = map.materialTriangleFill(regions, target: target)
                    let quadratic = map.materialTriangleFill(regions, target: target,
                        diagnosticQuadraticArea: true)
                    XCTAssertTrue(reference.bracketOK, "\(shape) state=\(stateIndex) target=\(targetIndex) reference bracket")
                    XCTAssertTrue(quadratic.bracketOK, "\(shape) state=\(stateIndex) target=\(targetIndex) quadratic bracket")
                    XCTAssertLessThanOrEqual(reference.residualRelative, 1e-12,
                        "\(shape) state=\(stateIndex) target=\(targetIndex) reference residual")
                    XCTAssertLessThanOrEqual(quadratic.residualRelative, 1e-12,
                        "\(shape) state=\(stateIndex) target=\(targetIndex) quadratic residual")
                    XCTAssertEqual(reference.fills.count, quadratic.fills.count,
                        "\(shape) state=\(stateIndex) target=\(targetIndex) triangle count")
                    for triangle in reference.fills.indices {
                        XCTAssertEqual(reference.fills[triangle], quadratic.fills[triangle], accuracy: 2e-10,
                            "\(shape) state=\(stateIndex) target=\(targetIndex) triangle=\(triangle)")
                    }
                    XCTAssertEqual(reference.delta, quadratic.delta, accuracy: 2e-10,
                        "\(shape) state=\(stateIndex) target=\(targetIndex) shift")
                }
            }
        }
    }

    func testExternalNotesDeflatedPhysicalProgressWhenProvided() throws {
        guard let path = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"] else {
            throw XCTSkip("Set P3LF_NECK_ASSETS to the seven-shape neck-chain asset directory")
        }
        let (asset, map) = try fixture(directory: URL(fileURLWithPath: path).appendingPathComponent("notes"), shape: "notes")
        var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        let geometry = try XCTUnwrap(kernel.reference.inflationReferenceGeometry)
        let startFill = 0.05
        let startPositions = geometry.positions(at: startFill)
        kernel.setFill(startFill)
        kernel.updateActiveInflationReference(mode: .sharedGeometry)
        kernel.state.positions = startPositions
        kernel.state.previousPositions = startPositions
        var configuration = WorldConfiguration()
        configuration.diagnostics = .none
        var world = try World(bodies: [kernel], configuration: configuration)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        let q82Diagnostics = ProcessInfo.processInfo.environment["P3LF_Q82_DIAGNOSTICS"] == "1"
        let diagnosticPieceOverride = ProcessInfo.processInfo.environment["P3LF_Q82_DIAGNOSTICS_PIECES"].flatMap(Int.init)
        if let diagnosticPieceOverride, !(1...120).contains(diagnosticPieceOverride) {
            return XCTFail("P3LF_Q82_DIAGNOSTICS_PIECES must be between 1 and 120")
        }
        let fullTrajectory = ProcessInfo.processInfo.environment["P3LF_LONG_TRAJECTORY"] == "1"
            || (q82Diagnostics && diagnosticPieceOverride == nil)
        let diagnosticHandle: FileHandle? = {
            guard let path = ProcessInfo.processInfo.environment["P3LF_Q82_DIAGNOSTICS_LOG"] else { return nil }
            guard FileManager.default.createFile(atPath: path, contents: Data()) else { return nil }
            return try? FileHandle(forWritingTo: URL(fileURLWithPath: path))
        }()
        func emitQ82Diagnostic(_ line: String) {
            print(line)
            guard let diagnosticHandle else { return }
            diagnosticHandle.write(Data((line + "\n").utf8))
            diagnosticHandle.synchronizeFile()
        }
        let duration = fullTrajectory ? 10.0 : 0.5
        let pieces = diagnosticPieceOverride ?? (fullTrajectory ? 2400 : 120)
        var gasSettings = WorldGasSettings()
        gasSettings.singlePuffSmoothingDuration = duration
        gasSettings.overInflationRecoverySlider = 0
        let n0 = P3FillMap(response: registration.response, softness: 50, ambientPressure: gasSettings.ambientPressure,
                           liquidVolume: 0).moles(atFill: startFill)
        gasSettings.singleInflateVolume = (fullTrajectory ? 1.0 : 0.05) * (registration.standardMoles - n0)
            * gasSettings.rt / gasSettings.ambientPressure
        world.setGasSettings(gasSettings)
        world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
        try world.enableLocalFill(map, body: 0)
        world.gasInflateOnce(body: 0)
        let firstDelta = world.gas.channels[0].integral(from: 0, to: 1.0 / 240.0)
        let firstCell = try XCTUnwrap(world.gas.cell(0))
        let firstTarget = firstCell.map.state(moles: firstCell.moles + firstDelta).targetArea
        let firstState = try XCTUnwrap(world.localFills[0]).state
        let allocation = map.allocate(firstState,
            P3LFSegment(targetArea: firstTarget, h: 1.0 / 240.0, mode: .inflate(map.nozzle)))
        guard case let .success((candidate, _)) = allocation else {
            return XCTFail("deflated notes Q82 allocator rejected first target \(firstTarget): \(allocation)")
        }
        let firstTriangles = map.materialTriangleFill(candidate.fill, target: firstTarget)
        XCTAssertTrue(firstTriangles.bracketOK, "deflated notes triangle area bracket")
        XCTAssertLessThanOrEqual(firstTriangles.residualRelative, 1e-6)
        var referenceProbe = world.bodies[0].kernel
        do {
            try referenceProbe.setLocalInflationTriangleFills(firstTriangles.fills, mode: .sharedGeometry)
        } catch {
            return XCTFail("deflated notes triangle material reference rejected: \(error)")
        }
        var secondMaxAbsTriangleDelta = 0.0
        var secondMaxTriangleAreaResidual = 0.0
        var peakTrianglePiece = 0
        var peakTriangleTargetArea = 0.0
        var peakTriangleFillRange = 0.0...0.0
        var peakTriangleDelta = 0.0
        var peakVertexDelta = 0.0
        var peakVertexAreaResidual = 0.0
        var peakTriangleAreaResidual = 0.0
        var maxAbsVertexDelta = 0.0
        var peakVertexPiece = 0
        var peakVertexTargetArea = 0.0
        var peakVertexFillRange = 0.0...0.0
        var peakVertexTriangleDelta = 0.0
        var peakDirectRegionAreaResidualRelative = 0.0
        var peakDirectRegionAreaResidualAbsolute = 0.0
        var peakDirectRegionNeighborFillDelta = 0.0
        var peakSmoothedTriangleNeighborFillDelta = 0.0
        for piece in 0..<pieces {
            switch world.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) {
            case .committed: break
            case .failed(let record): return XCTFail("deflated notes failed physical piece \(piece): \(record.reason)")
            }
            if q82Diagnostics {
                let cell = try XCTUnwrap(world.gas.cell(0))
                let targetArea = cell.map.state(moles: cell.moles).targetArea
                let fills = try XCTUnwrap(world.localFills[0]).state.fill
                let triangles = map.materialTriangleFill(fills, target: targetArea)
                guard triangles.bracketOK else { return XCTFail("Q82 triangle target unbracketed at committed piece \(piece + 1)") }
                let vertex = map.vertexFill(fills, target: targetArea)
                secondMaxAbsTriangleDelta = max(secondMaxAbsTriangleDelta, abs(triangles.delta))
                secondMaxTriangleAreaResidual = max(secondMaxTriangleAreaResidual, triangles.residualRelative)
                if abs(vertex.delta) > maxAbsVertexDelta {
                    maxAbsVertexDelta = abs(vertex.delta)
                    peakVertexPiece = piece + 1
                    peakVertexTargetArea = targetArea
                    peakVertexFillRange = (fills.min() ?? 0)...(fills.max() ?? 0)
                    peakVertexTriangleDelta = triangles.delta
                }
                if abs(triangles.delta) > abs(peakTriangleDelta) {
                    let directRegionFills = map.partition.triangleRegion.map { fills[$0] }
                    let directRegionArea = rawTriangleArea(directRegionFills, mesh: map.mesh)
                    peakTrianglePiece = piece + 1
                    peakTriangleTargetArea = targetArea
                    peakTriangleFillRange = (fills.min() ?? 0)...(fills.max() ?? 0)
                    peakTriangleDelta = triangles.delta
                    peakVertexDelta = vertex.delta
                    peakVertexAreaResidual = vertex.residualRelative
                    peakTriangleAreaResidual = triangles.residualRelative
                    peakDirectRegionAreaResidualRelative = abs(directRegionArea - targetArea) / targetArea
                    peakDirectRegionAreaResidualAbsolute = abs(directRegionArea - targetArea)
                    peakDirectRegionNeighborFillDelta = maxAdjacentTriangleFillDifference(directRegionFills, mesh: map.mesh)
                    peakSmoothedTriangleNeighborFillDelta = maxAdjacentTriangleFillDifference(triangles.fills, mesh: map.mesh)
                }
            }
            if q82Diagnostics && ((piece + 1) % 240 == 0 || piece + 1 == pieces) {
                let state = try XCTUnwrap(world.localFills[0]).state
                let regions = state.fill.enumerated().map { "\($0.offset):\(String(format: "%.9f", $0.element))" }.joined(separator: ",")
                let peak = "peakPiece=\(peakTrianglePiece), targetArea=\(peakTriangleTargetArea), regionFillRange=\(peakTriangleFillRange.lowerBound)...\(peakTriangleFillRange.upperBound), triangleDelta=\(peakTriangleDelta), vertexDeltaSamePiece=\(peakVertexDelta), triangleAreaResidualRelative=\(peakTriangleAreaResidual), vertexAreaResidualRelativeSamePiece=\(peakVertexAreaResidual), directRegionAreaResidualRelative=\(peakDirectRegionAreaResidualRelative), directRegionAreaResidualAbsolute=\(peakDirectRegionAreaResidualAbsolute), directRegionNeighborFillDelta=\(peakDirectRegionNeighborFillDelta), smoothedTriangleNeighborFillDelta=\(peakSmoothedTriangleNeighborFillDelta)"
                let vertexPeak = "maxAbsVertexDelta=\(maxAbsVertexDelta), vertexPeakPiece=\(peakVertexPiece), vertexPeakTargetArea=\(peakVertexTargetArea), vertexPeakRegionFillRange=\(peakVertexFillRange.lowerBound)...\(peakVertexFillRange.upperBound), triangleDeltaAtVertexPeak=\(peakVertexTriangleDelta)"
                emitQ82Diagnostic("Q82_DIAG second=\((piece + 1) / 240), regions=\(regions), maxAbsTriangleDelta=\(secondMaxAbsTriangleDelta), maxTriangleAreaResidualRelative=\(secondMaxTriangleAreaResidual), \(peak), \(vertexPeak)")
                secondMaxAbsTriangleDelta = 0
                secondMaxTriangleAreaResidual = 0
                peakTrianglePiece = 0
                peakTriangleTargetArea = 0
                peakTriangleFillRange = 0...0
                peakTriangleDelta = 0
                peakVertexDelta = 0
                peakVertexAreaResidual = 0
                peakTriangleAreaResidual = 0
                maxAbsVertexDelta = 0
                peakVertexPiece = 0
                peakVertexTargetArea = 0
                peakVertexFillRange = 0...0
                peakVertexTriangleDelta = 0
                peakDirectRegionAreaResidualRelative = 0
                peakDirectRegionAreaResidualAbsolute = 0
                peakDirectRegionNeighborFillDelta = 0
                peakSmoothedTriangleNeighborFillDelta = 0
            } else if fullTrajectory && (piece + 1) % 240 == 0 {
                let fill = try XCTUnwrap(world.localFills[0]).state.fill
                print("Q82 notes physical progress piece=\(piece + 1), region fill=\(fill.min() ?? -1)...\(fill.max() ?? -1)")
            }
        }
        let staticPieces = q82Diagnostics && fullTrajectory ? 2 * 240 : 0
        if staticPieces > 0 {
            for piece in 0..<staticPieces {
                switch world.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) {
                case .committed: break
                case .failed(let record): return XCTFail("Q82 standard-fill settling failed at piece \(piece + 1): \(record.reason)")
                }
                if (piece + 1) % 240 == 0 {
                    let state = try XCTUnwrap(world.localFills[0]).state
                    let regions = state.fill.enumerated().map { "\($0.offset):\(String(format: "%.9f", $0.element))" }.joined(separator: ",")
                    emitQ82Diagnostic("Q82_DIAG phase=standard-fill-settle second=\((piece + 1) / 240), regions=\(regions)")
                }
            }
        }
        XCTAssertGreaterThan(world.gas.cell(0)!.moles, n0)
        XCTAssertEqual(world.time, Double(pieces + staticPieces) / 240.0, accuracy: 1e-12)
        let persisted = try XCTUnwrap(world.localFills[0]).state
        XCTAssertTrue(persisted.fill.allSatisfy(\.isFinite))
        print("Q82 deflated notes: moles=\(world.gas.cell(0)!.moles), region fill=\(persisted.fill.min() ?? -1)...\(persisted.fill.max() ?? -1)")
    }

    func testExternalNotesEmbeddedReferenceDiagnosticWhenProvided() throws {
        guard let path = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"] else {
            throw XCTSkip("Set P3LF_NECK_ASSETS to the seven-shape neck-chain asset directory")
        }
        let (asset, map) = try fixture(directory: URL(fileURLWithPath: path).appendingPathComponent("notes"), shape: "notes")
        let kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        let geometry = try XCTUnwrap(kernel.reference.inflationReferenceGeometry)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        let gas = P3FillMap(response: registration.response, softness: 50,
                            ambientPressure: P3GasConstants.standardAtmosphere, liquidVolume: 0)
        let startFill = 0.05
        let initial = gas.moles(atFill: startFill)
        let uniform = geometry.positions(at: startFill)
        func reversedCount(_ positions: [Vec2]) -> Int {
            kernel.reference.triangleConstraints.reduce(0) { count, triangle in
                let ids = [triangle.i0, triangle.i1, triangle.i2]
                let normal = Geometry.signedArea(positions: geometry.normalPositions, indices: ids)
                let proposed = Geometry.signedArea(positions: positions, indices: ids)
                return count + (proposed == 0 || (proposed > 0) != (normal > 0) ? 1 : 0)
            }
        }
        XCTAssertEqual(reversedCount(uniform), 0)
        for duration in [0.02, 0.5] {
            let target = gas.state(moles: initial + 0.05 * (registration.standardMoles - initial)
                * min(1.0 / 240.0 / duration, 1.0)).targetArea
            let result = map.allocate(map.uniformState(fill: startFill),
                                      P3LFSegment(targetArea: target, h: 1.0 / 240.0, mode: .inflate(map.nozzle)))
            guard case let .success((regional, _)) = result else { return XCTFail("diagnostic allocator failed: \(result)") }
            let vertex = map.vertexFill(regional.fill, target: target)
            let triangle = map.materialTriangleFill(regional.fill, target: target)
            XCTAssertTrue(vertex.bracketOK)
            XCTAssertTrue(triangle.bracketOK)
            let stitched = map.rawPositions(vertexFills: vertex.fills)
            print("Q82 embedded reference duration=\(duration): local inverted=\(reversedCount(stitched)), uniform inverted=\(reversedCount(uniform)), vertex fill=\(vertex.fills.min() ?? -1)...\(vertex.fills.max() ?? -1), triangle delta=\(triangle.delta), residual=\(triangle.residualRelative)")
            XCTAssertGreaterThan(reversedCount(stitched), 0)
        }
    }

    private func world(asset: BalloonMeshAsset, ledger: Bool = false) throws -> World {
        let kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        var configuration = WorldConfiguration()
        configuration.diagnostics = .none
        configuration.diagnostics.ledger = ledger
        var world = try World(bodies: [kernel], configuration: configuration)
        var gas = WorldGasSettings()
        gas.singlePuffSmoothingDuration = 0
        gas.singleInflateVolume = 1e-6
        gas.overInflationRecoverySlider = 0
        world.setGasSettings(gas)
        let file = try JSONDecoder().decode(GasMeshFile.self, from: JSONEncoder().encode(asset))
        world.registerGas(body: 0, registration: try WorldGasRegistration.make(file: file),
                          tied: true, molePath: true)
        return world
    }

    func testQ82InitialMaterialEventEnergyPathWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_INITIAL_EVENT_PATH"] == "1" else {
            throw XCTSkip("Set P3LF_Q82_INITIAL_EVENT_PATH=1 and P3LF_NECK_ASSETS")
        }
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"])
        let (asset, map) = try fixture(directory: URL(fileURLWithPath: path).appendingPathComponent("notes"),
                                       shape: "notes", timeScaledTransport: true)
        var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        let geometry = try XCTUnwrap(kernel.reference.inflationReferenceGeometry)
        let startFill = 0.05
        let startPositions = geometry.positions(at: startFill)
        kernel.setFill(startFill)
        kernel.updateActiveInflationReference(mode: .sharedGeometry)
        kernel.state.positions = startPositions
        kernel.state.previousPositions = startPositions
        var configuration = WorldConfiguration()
        configuration.diagnostics = .none
        configuration.diagnostics.ledger = true
        var world = try World(bodies: [kernel], configuration: configuration)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
        try world.enableLocalFill(map, body: 0)
        let before = world
        guard case .committed(let piece) = world.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
            return XCTFail("no-input material event probe did not commit")
        }
        let n0 = try XCTUnwrap(world.gas.cell(0)).moles
        let f0 = try XCTUnwrap(before.localFills[0]).state.fill
        let f1 = try XCTUnwrap(world.localFills[0]).state.fill
        let x0 = before.bodies[0].kernel.state.positions
        let x1 = world.bodies[0].kernel.state.positions
        let target = try XCTUnwrap(world.gas.cell(0)).map.state(moles: n0).targetArea
        func energyPath(_ x: [Vec2]) throws -> [Double] {
            try [0.0, 0.25, 0.5, 0.75, 1.0].map { fraction in
                let interpolated = f0.indices.map { k in
                    let law = map.laws[k].area
                    let a0 = law.area(at: f0[k])
                    let a1 = law.area(at: f1[k])
                    return law.fill(forArea: a0 + fraction * (a1 - a0))
                }
                XCTAssertEqual(map.allocatedArea(interpolated), target, accuracy: target * 1e-10)
                return try world.localFillPotential(body: 0, moles: n0, regions: interpolated,
                                                    positions: x, h: 1.0 / 240.0)
            }
        }
        let startPose = try energyPath(x0)
        let acceptedPose = try energyPath(x1)
        XCTAssertEqual(piece.localFillEventWork, acceptedPose.last! - acceptedPose.first!, accuracy: 1e-10)
        print("Q82_INITIAL_EVENT_PATH moles=\(n0) targetArea=\(target) eventAtStart=\(startPose.last! - startPose.first!) eventAtAccepted=\(acceptedPose.last! - acceptedPose.first!) ledgerEvent=\(piece.localFillEventWork) energiesAtStart=\(startPose.map { String($0) }.joined(separator: ",")) energiesAtAccepted=\(acceptedPose.map { String($0) }.joined(separator: ","))")
        if ProcessInfo.processInfo.environment["P3LF_Q82_MATERIAL_SENSITIVITY"] == "1" {
            let requestedEpsilon = ProcessInfo.processInfo.environment["P3LF_Q82_SENSITIVITY_STEP"]
                .flatMap(Double.init) ?? 1e-8
            XCTAssertTrue(requestedEpsilon.isFinite && requestedEpsilon > 0)
            let area0 = f0.indices.map { map.laws[$0].area.area(at: f0[$0]) }
            let area1 = f1.indices.map { map.laws[$0].area.area(at: f1[$0]) }
            let slack = f1.indices.map { k in
                let law = map.laws[k].area
                return min(area1[k] - law.area(at: 0), law.area(at: 1) - area1[k])
            }
            let anchor = try XCTUnwrap(f1.indices.max { slack[$0] < slack[$1] })
            func transferEnergy(region: Int, amount: Double) throws -> Double {
                var shifted = f1
                for (k, area) in [(region, area1[region] + amount), (anchor, area1[anchor] - amount)] {
                    shifted[k] = map.laws[k].area.fill(forArea: area)
                }
                return try world.localFillPotential(body: 0, moles: n0, regions: shifted,
                                                    positions: x1, h: 1.0 / 240.0)
            }
            var entries = [(region: Int, pressure: Double, areaChange: Double, contribution: Double)]()
            for k in f1.indices where k != anchor {
                let epsilon = min(requestedEpsilon, 0.1 * min(slack[k], slack[anchor]))
                XCTAssertGreaterThan(epsilon, 0)
                let pressure = try (transferEnergy(region: k, amount: epsilon)
                                    - transferEnergy(region: k, amount: -epsilon)) / (2 * epsilon)
                let areaChange = area1[k] - area0[k]
                entries.append((k, pressure, areaChange, pressure * areaChange))
            }
            let ranked = entries.sorted { abs($0.contribution) > abs($1.contribution) }
            let largest = ranked.prefix(12).map {
                "\($0.region):\($0.pressure):\($0.areaChange):\($0.contribution)"
            }.joined(separator: ",")
            print("Q82_INITIAL_EVENT_SENSITIVITY requestedStep=\(requestedEpsilon) anchor=\(anchor) anchorAreaChange=\(area1[anchor] - area0[anchor]) directionalLinearEstimate=\(entries.reduce(0.0) { $0 + $1.contribution }) actualEvent=\(piece.localFillEventWork) topAbsContributions=\(largest)")
            if ProcessInfo.processInfo.environment["P3LF_Q82_FROZEN_COUPLING"] == "1" {
                let h = 1.0 / 240.0
                let globalFill = map.globalFill(area: target)
                let laws = map.laws(atGlobalFill: globalFill)
                let offset = map.returnOffsets(fills: f0, F: globalFill, laws: laws)
                let friction = [Double](repeating: map.parameters.staticFriction, count: f0.count)
                let lower = [Double](repeating: 0, count: f0.count)
                let upper = [Double](repeating: 1, count: f0.count)
                let muh = map.mu.map { $0 * h }
                let original = try XCTUnwrap(map.solve(laws: laws, offset: offset, f0: f0, target: target,
                                                       cP: friction, cM: friction, lower: lower, upper: upper, muh: muh))
                let originalDifference = zip(original.0, f1).map { abs($0 - $1) }.max() ?? .nan
                XCTAssertLessThan(originalDifference, 1e-8)
                var pressure = [Double](repeating: 0, count: f0.count)
                for entry in entries { pressure[entry.region] = entry.pressure }
                let requestedFactors = ProcessInfo.processInfo.environment["P3LF_Q82_COUPLING_FACTORS"]
                    .map { $0.split(separator: ",") }
                let factors = requestedFactors?.compactMap { Double($0) }
                    ?? [0.001, 0.005, 0.01, 0.025, 0.05, 0.1, 0.25]
                guard !factors.isEmpty, factors.count == (requestedFactors?.count ?? factors.count),
                      factors.allSatisfy({ $0.isFinite && $0 > 0 }) else {
                    return XCTFail("invalid P3LF_Q82_COUPLING_FACTORS")
                }
                for factor in factors {
                    let biasedOffset = offset.indices.map { offset[$0] - factor * pressure[$0] }
                    guard let candidate = map.solve(laws: laws, offset: biasedOffset, f0: f0, target: target,
                                                    cP: friction, cM: friction, lower: lower, upper: upper, muh: muh) else {
                        print("Q82_FROZEN_COUPLING factor=\(factor) result=solverFailed")
                        continue
                    }
                    let triangle = map.materialTriangleFill(candidate.0, target: target)
                    let fixedEnergy = try world.localFillPotential(body: 0, moles: n0, regions: candidate.0,
                                                                   positions: x1, h: h)
                    let maxFillChange = zip(candidate.0, f1).map { abs($0 - $1) }.max() ?? .nan
                    print("Q82_FROZEN_COUPLING factor=\(factor) result=solved originalMaxFillDifference=\(originalDifference) candidateMaxFillChange=\(maxFillChange) candidateFillMin=\(candidate.0.min() ?? .nan) candidateFillMax=\(candidate.0.max() ?? .nan) areaResidual=\(abs(map.allocatedArea(candidate.0) - target) / target) triangleBracketOK=\(triangle.bracketOK) triangleResidual=\(triangle.residualRelative) eventAtFrozenPose=\(fixedEnergy - acceptedPose.first!)")
                }
            }
        }
    }

    func testQ82FirstChargeFrozenMaterialFeedbackWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_CHARGE_FEEDBACK"] == "1" else {
            throw XCTSkip("Set P3LF_Q82_CHARGE_FEEDBACK=1 and P3LF_NECK_ASSETS")
        }
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"])
        let (asset, map) = try fixture(directory: URL(fileURLWithPath: path).appendingPathComponent("notes"),
                                       shape: "notes", timeScaledTransport: true)
        var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        let startPositions = try XCTUnwrap(kernel.reference.inflationReferenceGeometry).positions(at: 0.05)
        kernel.setFill(0.05)
        kernel.updateActiveInflationReference(mode: .sharedGeometry)
        kernel.state.positions = startPositions
        kernel.state.previousPositions = startPositions
        var configuration = WorldConfiguration()
        configuration.diagnostics = .none
        configuration.diagnostics.ledger = true
        var world = try World(bodies: [kernel], configuration: configuration)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        var gasSettings = WorldGasSettings()
        gasSettings.majorChangeTransitionDuration = 10.0
        gasSettings.overInflationRecoverySlider = 0
        world.setGasSettings(gasSettings)
        world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
        try world.enableLocalFill(map, body: 0)
        let before = world
        world.gasRamp(body: 0, to: .standard)
        let h = 1.0 / 240.0
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("first charge frame failed")
        }
        let oldCell = try XCTUnwrap(before.gas.cell(0))
        let cell = try XCTUnwrap(world.gas.cell(0))
        let n0 = oldCell.moles, n1 = cell.moles
        let f0 = try XCTUnwrap(before.localFills[0]).state.fill
        let f1 = try XCTUnwrap(world.localFills[0]).state.fill
        let x1 = world.bodies[0].kernel.state.positions
        let target = cell.map.state(moles: n1).targetArea
        let solver = P3LFTransportAllocation(map: map, referenceSlitScale: map.variant.q82ReferenceSlitScale)
        let original = try XCTUnwrap(solver.solveOneInflationStep(from: f0, targetArea: target,
            source: map.nozzle, h: h, shellFrontStep: map.parameters.bodyFrontStep))
        let originalDifference = zip(original.fill, f1).map { abs($0 - $1) }.max() ?? .nan
        XCTAssertLessThan(originalDifference, 1e-8)
        let phi0 = oldCell.map.fill(forMoles: n0)
        let phi1 = cell.map.fill(forMoles: n1)
        let fixedAtEnd = f0.map { min(max($0 - phi0 + phi1, 0), 1) }
        let fixedEnergy = try world.localFillPotential(body: 0, moles: n1, regions: fixedAtEnd,
                                                       positions: x1, h: h)
        let originalEnergy = try world.localFillPotential(body: 0, moles: n1, regions: f1,
                                                          positions: x1, h: h)
        XCTAssertEqual(originalEnergy - fixedEnergy, piece.localFillEventWork, accuracy: 1e-10)
        let area1 = f1.indices.map { map.laws[$0].area.area(at: f1[$0]) }
        let slack = f1.indices.map { k in
            let law = map.laws[k].area
            return min(area1[k] - law.area(at: 0), law.area(at: 1) - area1[k])
        }
        let anchor = try XCTUnwrap(f1.indices.max { slack[$0] < slack[$1] })
        var pressure = [Double](repeating: 0, count: f1.count)
        for k in f1.indices where k != anchor {
            let epsilon = min(1e-8, 0.1 * min(slack[k], slack[anchor]))
            guard epsilon > 0 else { return XCTFail("no area perturbation room in region \(k)") }
            func energy(_ amount: Double) throws -> Double {
                var shifted = f1
                shifted[k] = map.laws[k].area.fill(forArea: area1[k] + amount)
                shifted[anchor] = map.laws[anchor].area.fill(forArea: area1[anchor] - amount)
                return try world.localFillPotential(body: 0, moles: n1, regions: shifted,
                                                    positions: x1, h: h)
            }
            pressure[k] = try (energy(epsilon) - energy(-epsilon)) / (2 * epsilon)
        }
        print("Q82_FIRST_CHARGE_FEEDBACK n0=\(n0) n1=\(n1) anchor=\(anchor) baselineSolverMaxFillDifference=\(originalDifference) baselineEvent=\(piece.localFillEventWork) baselineTransportDissipation=\(original.transport.dissipation) baselineSourcePressure=\(original.sourcePressure) materialPressureMin=\(pressure.min() ?? .nan) materialPressureMax=\(pressure.max() ?? .nan)")
        if ProcessInfo.processInfo.environment["P3LF_Q82_PREPHYSICS"] == "1" {
            let x0 = before.bodies[0].kernel.state.positions
            var startPressure = [Double](repeating: 0, count: f1.count)
            for k in f1.indices where k != anchor {
                let epsilon = min(1e-8, 0.1 * min(slack[k], slack[anchor]))
                func energy(_ amount: Double) throws -> Double {
                    var shifted = f1
                    shifted[k] = map.laws[k].area.fill(forArea: area1[k] + amount)
                    shifted[anchor] = map.laws[anchor].area.fill(forArea: area1[anchor] - amount)
                    return try before.localFillPotential(body: 0, moles: n1, regions: shifted,
                                                         positions: x0, h: h)
                }
                startPressure[k] = try (energy(epsilon) - energy(-epsilon)) / (2 * epsilon)
            }
            if ProcessInfo.processInfo.environment["P3LF_Q82_FAST_COMPARE"] == "1" {
                var fastPressure = [Double](repeating: 0, count: f1.count)
                for k in f1.indices where k != anchor {
                    let epsilon = min(1e-8, 0.1 * min(slack[k], slack[anchor]))
                    func energy(_ amount: Double) throws -> Double {
                        var shifted = f1
                        shifted[k] = map.laws[k].area.fill(forArea: area1[k] + amount)
                        shifted[anchor] = map.laws[anchor].area.fill(forArea: area1[anchor] - amount)
                        return try before.localFillReferenceDependentPotential(body: 0, moles: n1,
                                                                              regions: shifted, positions: x0)
                    }
                    fastPressure[k] = try (energy(epsilon) - energy(-epsilon)) / (2 * epsilon)
                }
                let difference = zip(fastPressure, startPressure).map { abs($0 - $1) }.max() ?? .nan
                XCTAssertLessThan(difference, 1e-5)
                print("Q82_FIRST_CHARGE_FAST_REFERENCE maxPressureDifference=\(difference) fastPressureMin=\(fastPressure.min() ?? .nan) fastPressureMax=\(fastPressure.max() ?? .nan)")
            }
            let radius = 0.025
            let bounds = f1.map { max(0, $0 - radius)...min(1, $0 + radius) }
            if let candidate = solver.solveOneInflationStep(from: f0, targetArea: target,
                source: map.nozzle, h: h, shellFrontStep: map.parameters.bodyFrontStep,
                diagnosticMaterialAreaPressure: startPressure.map { 0.025 * $0 }, diagnosticFillBounds: bounds) {
                let energy = try world.localFillPotential(body: 0, moles: n1, regions: candidate.fill,
                                                          positions: x1, h: h)
                let triangle = map.materialTriangleFill(candidate.fill, target: target)
                XCTAssertTrue(zip(candidate.fill, bounds).allSatisfy { fill, range in
                    fill >= range.lowerBound - 1e-12 && fill <= range.upperBound + 1e-12
                })
                XCTAssertLessThan(candidate.maximumStationarityResidual, 1e-10)
                XCTAssertLessThan(candidate.relativeAreaResidual, 1e-10)
                XCTAssertTrue(triangle.bracketOK)
                print("Q82_FIRST_CHARGE_PREPHYSICS radius=\(radius) result=solved eventAtOriginalAcceptedPose=\(energy - fixedEnergy) maxFillChange=\(zip(candidate.fill, f1).map { abs($0 - $1) }.max() ?? .nan) pressureMin=\(startPressure.min() ?? .nan) pressureMax=\(startPressure.max() ?? .nan) maxPressureDifference=\(zip(startPressure, pressure).map { abs($0 - $1) }.max() ?? .nan) graphResidual=\(candidate.maximumStationarityResidual) transportDissipation=\(candidate.transport.dissipation) triangleResidual=\(triangle.residualRelative)")
            } else {
                print("Q82_FIRST_CHARGE_PREPHYSICS radius=\(radius) result=solverFailed")
            }
        }
        if ProcessInfo.processInfo.environment["P3LF_Q82_WORLD_FEEDBACK"] == "1" {
            var feedbackConfiguration = configuration
            feedbackConfiguration.q82BoundedMaterialFeedback = true
            var coupled = try World(bodies: [kernel], configuration: feedbackConfiguration)
            coupled.setGasSettings(gasSettings)
            coupled.registerGas(body: 0, registration: registration, tied: true, molePath: true)
            try coupled.enableLocalFill(map, body: 0)
            coupled.gasRamp(body: 0, to: .standard)
            switch coupled.advanceSegment(h: h, gravity: .zero, splitDepth: 0) {
            case .committed(let coupledPiece):
                let coupledFill = try XCTUnwrap(coupled.localFills[0]).state.fill
                let coupledCell = try XCTUnwrap(coupled.gas.cell(0))
                let coupledPositions = coupled.bodies[0].kernel.state.positions
                let triangle = map.materialTriangleFill(coupledFill, target: target)
                let maximumPositionChange = zip(coupledPositions, x1).map { ($0 - $1).length }.max() ?? .nan
                let maximumFillChange = zip(coupledFill, f1).map { abs($0 - $1) }.max() ?? .nan
                XCTAssertEqual(coupledCell.moles, n1, accuracy: 1e-12)
                XCTAssertTrue(triangle.bracketOK)
                XCTAssertLessThan(triangle.residualRelative, 1e-10)
                func kinetic(_ value: World) -> Double {
                    value.bodies.reduce(0.0) { total, body in
                        let state = body.kernel.state
                        return total + state.velocities.indices.reduce(0.0) { sum, i in
                            state.inverseMasses[i] > 0
                                ? sum + 0.5 * state.velocities[i].lengthSquared / state.inverseMasses[i] : sum
                        }
                    }
                }
                let startKinetic = kinetic(before)
                let startPotential = before.storedEnergy(positions: before.bodies.map(\.kernel.state.positions))
                func ledger(_ candidate: World, _ diagnostic: WorldSegmentDiagnostic) -> (Double, Double) {
                    let dK = kinetic(candidate) - startKinetic
                    let dP = candidate.storedEnergy(positions: candidate.bodies.map(\.kernel.state.positions)) - startPotential
                    let residual = dK + dP + diagnostic.ledgerDissipation - diagnostic.ledgerInput
                    let magnitude = abs(dK) + abs(dP) + abs(diagnostic.ledgerDissipation) + abs(diagnostic.ledgerInput)
                    return (residual, abs(residual) / max(magnitude, 1e-30))
                }
                let baselineLedger = ledger(world, piece)
                let coupledLedger = ledger(coupled, coupledPiece)
                XCTAssertTrue(coupledLedger.0.isFinite)
                print("Q82_FIRST_CHARGE_WORLD_FEEDBACK result=committed event=\(coupledPiece.localFillEventWork) baselineEvent=\(piece.localFillEventWork) maxFillChange=\(maximumFillChange) maxPositionChangeMM=\(1000 * maximumPositionChange) transportDissipation=\(coupledPiece.localTransportDissipation) triangleResidual=\(triangle.residualRelative) baselineLedgerResidual=\(baselineLedger.0) baselineLedgerRatio=\(baselineLedger.1) coupledLedgerResidual=\(coupledLedger.0) coupledLedgerRatio=\(coupledLedger.1) baselineCPU=\(piece.cpuSeconds) coupledCPU=\(coupledPiece.cpuSeconds)")
            case .failed(let failure):
                print("Q82_FIRST_CHARGE_WORLD_FEEDBACK result=failed reason=\(failure.reason) localFillDetail=\(failure.localFillDetail ?? "none")")
                XCTFail("bounded material feedback failed physical segment")
            }
        }
        for factor in [0.001, 0.005, 0.01, 0.025] {
            let bias = pressure.map { factor * $0 }
            guard let candidate = solver.solveOneInflationStep(from: f0, targetArea: target,
                source: map.nozzle, h: h, shellFrontStep: map.parameters.bodyFrontStep,
                diagnosticMaterialAreaPressure: bias) else {
                print("Q82_FIRST_CHARGE_FEEDBACK factor=\(factor) result=solverFailed")
                continue
            }
            let triangles = map.materialTriangleFill(candidate.fill, target: target)
            let materialEnergy = try world.localFillPotential(body: 0, moles: n1, regions: candidate.fill,
                                                              positions: x1, h: h)
            let maximumChange = zip(candidate.fill, f1).map { abs($0 - $1) }.max() ?? .nan
            print("Q82_FIRST_CHARGE_FEEDBACK factor=\(factor) result=solved eventAtFrozenPose=\(materialEnergy - fixedEnergy) maxFillChange=\(maximumChange) fillMin=\(candidate.fill.min() ?? .nan) fillMax=\(candidate.fill.max() ?? .nan) transportDissipation=\(candidate.transport.dissipation) sourcePressure=\(candidate.sourcePressure) areaResidual=\(candidate.relativeAreaResidual) triangleBracketOK=\(triangles.bracketOK) triangleResidual=\(triangles.residualRelative)")
            if factor == 0.025 && ProcessInfo.processInfo.environment["P3LF_Q82_CHARGE_BOUNDED"] == "1" {
                for radius in [0.025, 0.05, 0.1] {
                    let bounds = f1.map { max(0, $0 - radius)...min(1, $0 + radius) }
                    guard let bounded = solver.solveOneInflationStep(from: f0, targetArea: target,
                        source: map.nozzle, h: h, shellFrontStep: map.parameters.bodyFrontStep,
                        diagnosticMaterialAreaPressure: bias, diagnosticFillBounds: bounds) else {
                        print("Q82_FIRST_CHARGE_BOUNDED radius=\(radius) result=solverFailed")
                        continue
                    }
                    let triangle = map.materialTriangleFill(bounded.fill, target: target)
                    let boundedEnergy = try world.localFillPotential(body: 0, moles: n1,
                                                                     regions: bounded.fill, positions: x1, h: h)
                    XCTAssertTrue(zip(bounded.fill, bounds).allSatisfy { fill, range in
                        fill >= range.lowerBound - 1e-12 && fill <= range.upperBound + 1e-12
                    })
                    XCTAssertLessThan(bounded.maximumStationarityResidual, 1e-10)
                    XCTAssertLessThan(bounded.relativeAreaResidual, 1e-10)
                    XCTAssertTrue(triangle.bracketOK)
                    let activeBounds = zip(bounded.fill, bounds).filter { fill, range in
                        abs(fill - range.lowerBound) < 1e-10 || abs(fill - range.upperBound) < 1e-10
                    }.count
                    print("Q82_FIRST_CHARGE_BOUNDED radius=\(radius) result=solved eventAtFrozenPose=\(boundedEnergy - fixedEnergy) maxFillChange=\(zip(bounded.fill, f1).map { abs($0 - $1) }.max() ?? .nan) activeBounds=\(activeBounds) graphResidual=\(bounded.maximumStationarityResidual) transportDissipation=\(bounded.transport.dissipation) sourcePressure=\(bounded.sourcePressure) areaResidual=\(bounded.relativeAreaResidual) triangleBracketOK=\(triangle.bracketOK) triangleResidual=\(triangle.residualRelative)")
                }
            }
            if factor == 0.025 && ProcessInfo.processInfo.environment["P3LF_Q82_CHARGE_BLEND"] == "1" {
                let candidateArea = candidate.fill.indices.map { map.laws[$0].area.area(at: candidate.fill[$0]) }
                for fraction in [0.05, 0.1, 0.2, 0.4, 1.0] {
                    let blend = f1.indices.map { k in
                        map.laws[k].area.fill(forArea: area1[k] + fraction * (candidateArea[k] - area1[k]))
                    }
                    let energy = try world.localFillPotential(body: 0, moles: n1, regions: blend,
                                                              positions: x1, h: h)
                    let maximumFillChange = zip(blend, f1).map { abs($0 - $1) }.max() ?? .nan
                    let triangle = map.materialTriangleFill(blend, target: target)
                    print("Q82_FIRST_CHARGE_BLEND factor=\(factor) fraction=\(fraction) eventAtFrozenPose=\(energy - fixedEnergy) maxFillChange=\(maximumFillChange) areaResidual=\(abs(map.allocatedArea(blend) - target) / target) triangleBracketOK=\(triangle.bracketOK) triangleResidual=\(triangle.residualRelative)")
                }
            }
        }
    }

    func testQ82BoundedFeedbackWorldPrefixWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_FEEDBACK_PREFIX"] == "1" else {
            throw XCTSkip("Set P3LF_Q82_FEEDBACK_PREFIX=1 and P3LF_NECK_ASSETS")
        }
        let pieces = ProcessInfo.processInfo.environment["P3LF_Q82_FEEDBACK_PREFIX_PIECES"].flatMap(Int.init) ?? 10
        guard (1...240).contains(pieces) else { return XCTFail("prefix pieces must be 1...240") }
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"])
        let (asset, map) = try fixture(directory: URL(fileURLWithPath: path).appendingPathComponent("notes"),
                                       shape: "notes", timeScaledTransport: true)
        var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        let start = try XCTUnwrap(kernel.reference.inflationReferenceGeometry).positions(at: 0.05)
        kernel.setFill(0.05)
        kernel.updateActiveInflationReference(mode: .sharedGeometry)
        kernel.state.positions = start
        kernel.state.previousPositions = start
        var configuration = WorldConfiguration()
        configuration.diagnostics = .none
        configuration.diagnostics.ledger = true
        configuration.q82BoundedMaterialFeedback = true
        var world = try World(bodies: [kernel], configuration: configuration)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        var settings = WorldGasSettings()
        settings.majorChangeTransitionDuration = 10.0
        settings.overInflationRecoverySlider = 0
        world.setGasSettings(settings)
        world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
        try world.enableLocalFill(map, body: 0)
        world.gasRamp(body: 0, to: .standard)
        let progressPath = ProcessInfo.processInfo.environment["P3LF_Q82_FEEDBACK_PREFIX_PROGRESS"]
        if let progressPath { FileManager.default.createFile(atPath: progressPath, contents: nil) }
        let handle = progressPath.flatMap { FileHandle(forWritingAtPath: $0) }
        defer { try? handle?.close() }
        func record(_ line: String) {
            print(line)
            handle?.write(Data((line + "\n").utf8))
            handle?.synchronizeFile()
        }
        func kinetic(_ value: World) -> Double {
            value.bodies.reduce(0.0) { total, body in
                let state = body.kernel.state
                return total + state.velocities.indices.reduce(0.0) { sum, i in
                    state.inverseMasses[i] > 0
                        ? sum + 0.5 * state.velocities[i].lengthSquared / state.inverseMasses[i] : sum
                }
            }
        }
        let h = 1.0 / 240.0
        var committed = 0
        var event = 0.0, rowMagnitude = 0.0, residual = 0.0
        record("Q82_FEEDBACK_PREFIX_BEGIN requested=\(pieces) h=\(h)")
        for index in 1...pieces {
            let startKinetic = kinetic(world)
            let startPotential = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
            switch world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) {
            case .committed(let diagnostic):
                committed += 1
                let dK = kinetic(world) - startKinetic
                let dP = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions)) - startPotential
                event += diagnostic.localFillEventWork
                rowMagnitude += abs(dK) + abs(dP) + abs(diagnostic.ledgerDissipation) + abs(diagnostic.ledgerInput)
                residual += dK + dP + diagnostic.ledgerDissipation - diagnostic.ledgerInput
                if index == 1 || index % 10 == 0 || index == pieces {
                    let fills = try XCTUnwrap(world.localFills[0]).state.fill
                    let moles = try XCTUnwrap(world.gas.cell(0)).moles
                    let target = world.pieceMap(0).state(moles: moles).targetArea
                    let triangle = map.materialTriangleFill(fills, target: target)
                    record("Q82_FEEDBACK_PREFIX piece=\(index) moles=\(moles) fillMin=\(fills.min() ?? .nan) fillMax=\(fills.max() ?? .nan) triangleDelta=\(triangle.delta) triangleResidual=\(triangle.residualRelative) cumulativeEvent=\(event) cumulativeLedgerResidual=\(residual) cumulativeRowMagnitude=\(rowMagnitude) ledgerRatio=\(abs(residual) / max(rowMagnitude, 1e-30))")
                }
            case .failed(let failure):
                record("Q82_FEEDBACK_PREFIX_FAILED piece=\(index) reason=\(failure.reason) detail=\(failure.localFillDetail ?? "none")")
                break
            }
            if committed != index { break }
        }
        record("Q82_FEEDBACK_PREFIX_END committed=\(committed) requested=\(pieces)")
        XCTAssertEqual(committed, pieces)
    }

    func testLocalFillInputWorkAcceptsExactEmptyEndpoint() throws {
        let (asset, map) = try fixture()
        var world = try world(asset: asset, ledger: true)
        try world.enableLocalFill(map, body: 0)
        let initialMoles = try XCTUnwrap(world.gas.cell(0)).moles
        XCTAssertGreaterThan(initialMoles, 0)
        var vent = WorldGasPieceInput()
        vent.total = -initialMoles
        let positions = world.bodies.map(\.kernel.state.positions)
        let work = try world.localFillInputWork(from: world, x1: positions,
                                                h: 1.0 / 240.0, inputs: [vent])
        XCTAssertTrue(work.gas.isFinite)
        XCTAssertTrue(work.event.isFinite)

    }

    func testLocalFillStagesKeepUniformLossAndCursorSourceDistinct() throws {
        let (asset, map) = try fixture()
        var world = try world(asset: asset)
        try world.enableLocalFill(map, body: 0)
        let triangle = map.mesh.triangles[map.mesh.triangles.count / 2]
        let positions = world.bodies[0].kernel.state.positions
        let point = (positions[triangle[0]] + positions[triangle[1]] + positions[triangle[2]]) / 3
        try world.setLocalFillPlacement(inflate: .cursor, deflate: .nozzle, cursorPoint: point, body: 0)
        let cell = try XCTUnwrap(world.gas.cell(0))
        let local = try XCTUnwrap(world.localFills[0])
        var input = WorldGasPieceInput()
        input.scheduled = 1e-6
        input.skinLeak = -1e-7
        input.total = 9e-7
        let stages = try local.stages(input: input, cell: cell, settings: world.gas.settings, positions: positions)
        XCTAssertEqual(stages.count, 2)
        XCTAssertEqual(stages[0].targetMoles, cell.moles - 1e-7, accuracy: 1e-14)
        guard case .uniform = stages[0].mode else { return XCTFail("skin loss did not precede the cursor source") }
        guard case let .inflate(source) = stages[1].mode else { return XCTFail("cursor input was not inflation") }
        XCTAssertEqual(source.kind, .cursor)
        XCTAssertGreaterThanOrEqual(source.triangle, 0)
        XCTAssertEqual(stages[1].targetMoles, cell.moles + input.total, accuracy: 1e-14)

        input.openOutflow = -1e-8
        input.total -= 1e-8
        XCTAssertThrowsError(try local.stages(input: input, cell: cell, settings: world.gas.settings,
                                              positions: positions)) { error in
            XCTAssertEqual(error as? WorldLocalFillPlanError, .mixedSources)
        }
        try world.setLocalFillPlacement(inflate: .cursor, deflate: .nozzle,
                                        cursorPoint: Vec2(x: 1e6, y: 1e6), body: 0)
        let outside = try XCTUnwrap(world.localFills[0])
        input.openOutflow = 0
        input.total = 9e-7
        let fallback = try outside.stages(input: input, cell: cell, settings: world.gas.settings,
                                          positions: positions)
        guard case let .inflate(fallbackSource) = fallback[1].mode else { return XCTFail("missing fallback") }
        XCTAssertEqual(fallbackSource.kind, .cursorOutsideFallback)

        try world.setLocalFillPlacement(inflate: .cursor, deflate: .nozzle, cursorPoint: point, body: 0)
        world.gasInflateOnce(body: 0)
        guard case .committed = world.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
            return XCTFail("World did not commit the cursor-sourced local-fill segment")
        }
        XCTAssertNotNil(world.localFills[0])
    }

    func testOptInNotesLocalFillCommitsWithGasAndKeepsDefaultOff() throws {
        let (asset, map) = try fixture()
        var ordinary = try world(asset: asset)
        var regional = ordinary
        try regional.enableLocalFill(map, body: 0)
        XCTAssertNil(ordinary.localFills[0])
        let old = try XCTUnwrap(regional.localFills[0]).state
        ordinary.gasInflateOnce(body: 0)
        regional.gasInflateOnce(body: 0)
        guard case .committed = ordinary.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
            return XCTFail("ordinary gas baseline did not commit")
        }
        guard case .committed = regional.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
            return XCTFail("Q82 regional candidate did not commit")
        }
        XCTAssertGreaterThan(regional.gas.cell(0)!.moles, 0)
        XCTAssertNotEqual(try XCTUnwrap(regional.localFills[0]).state, old)
        XCTAssertEqual(regional.gas.cell(0)!.moles, ordinary.gas.cell(0)!.moles, accuracy: 1e-12)
        XCTAssertTrue(regional.bodies[0].kernel.areaGoal.isFinite)
        guard case .committed = regional.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
            return XCTFail("Q82 regional history did not survive the next segment")
        }
        let persisted = try XCTUnwrap(regional.localFills[0]).state
        XCTAssertEqual(persisted.fill.count, map.regionCount)
        XCTAssertTrue(persisted.fill.allSatisfy(\.isFinite))
    }

    func testOptInNotesLocalFillBooksMoleAndReferenceWork() throws {
        let (asset, map) = try fixture()
        var settled = try world(asset: asset, ledger: true)
        let settlePieces = ProcessInfo.processInfo.environment["P3LF_Q82_LEDGER_SETTLE_PIECES"].flatMap(Int.init) ?? 0
        guard (0...120).contains(settlePieces) else {
            return XCTFail("P3LF_Q82_LEDGER_SETTLE_PIECES must be 0...120")
        }
        let hDenominator = ProcessInfo.processInfo.environment["P3LF_Q82_LEDGER_H_DENOM"].flatMap(Int.init) ?? 240
        guard [240, 480, 960, 1920, 3840].contains(hDenominator) else {
            return XCTFail("P3LF_Q82_LEDGER_H_DENOM must be 240, 480, 960, 1920 or 3840")
        }
        let h = 1.0 / Double(hDenominator)
        for piece in 0..<settlePieces {
            guard case .committed = settled.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
                return XCTFail("Q82 baseline failed to settle at piece \(piece)")
            }
        }
        let useRamp = ProcessInfo.processInfo.environment["P3LF_Q82_LEDGER_RAMP"] == "1"
        if useRamp {
            var settings = settled.gas.settings
            settings.majorChangeTransitionDuration = 10.0
            settings.allowOverInflation = true
            settled.setGasSettings(settings)
        }
        var world = settled
        try world.enableLocalFill(map, body: 0)
        let before = world
        func kinetic(_ value: World) -> Double {
            value.bodies.reduce(0.0) { total, body in
                let state = body.kernel.state
                return total + state.velocities.indices.reduce(0.0) { sum, i in
                    let inverseMass = state.inverseMasses[i]
                    return sum + (inverseMass > 0.0 ? 0.5 * state.velocities[i].lengthSquared / inverseMass : 0.0)
                }
            }
        }
        let startStored = before.storedEnergy(positions: before.bodies.map(\.kernel.state.positions))
        let startKinetic = kinetic(before)
        if useRamp { world.gasRamp(body: 0, to: .maximum) }
        else { world.gasInflateOnce(body: 0) }
        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("Q82 ledger segment did not commit")
        }
        XCTAssertTrue(piece.gasInputWork.isFinite)
        XCTAssertTrue(piece.localFillEventWork.isFinite)
        XCTAssertTrue(piece.ledgerInput.isFinite)
        XCTAssertEqual(piece.gas?.gasInputWork ?? .nan, piece.gasInputWork, accuracy: 1e-12)
        XCTAssertGreaterThan(world.gas.cell(0)!.moles, before.gas.cell(0)!.moles)
        let n0 = try XCTUnwrap(before.gas.cell(0)).moles
        let n1 = try XCTUnwrap(world.gas.cell(0)).moles
        let priorRegions = try XCTUnwrap(before.localFills[0]).state.fill
        let nextRegions = try XCTUnwrap(world.localFills[0]).state.fill
        let acceptedPositions = world.bodies[0].kernel.state.positions
        let startReferenceEnergy = try world.localFillPotential(body: 0, moles: n0, regions: priorRegions,
                                                                 positions: acceptedPositions, h: h)
        let endReferenceEnergy = try world.localFillPotential(body: 0, moles: n1, regions: nextRegions,
                                                               positions: acceptedPositions, h: h)
        let fixedPositionReferenceChange = endReferenceEnergy - startReferenceEnergy
        let referenceWorkError = fixedPositionReferenceChange - piece.gasInputWork - piece.localFillEventWork
        XCTAssertTrue(referenceWorkError.isFinite)
        let endStored = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        let residual = kinetic(world) - startKinetic + endStored - startStored
            + piece.ledgerDissipation - piece.ledgerInput
        let rowMagnitude = abs(kinetic(world) - startKinetic) + abs(endStored - startStored)
            + abs(piece.ledgerDissipation) + abs(piece.ledgerInput)
        XCTAssertTrue(residual.isFinite)
        var ordinary = settled
        let ordinaryStart = ordinary
        let ordinaryStartStored = ordinaryStart.storedEnergy(positions: ordinaryStart.bodies.map(\.kernel.state.positions))
        if useRamp { ordinary.gasRamp(body: 0, to: .maximum) }
        else { ordinary.gasInflateOnce(body: 0) }
        guard case .committed(let ordinaryPiece) = ordinary.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("ordinary ledger baseline did not commit")
        }
        let ordinaryEndStored = ordinary.storedEnergy(positions: ordinary.bodies.map(\.kernel.state.positions))
        let ordinaryResidual = kinetic(ordinary) - kinetic(ordinaryStart) + ordinaryEndStored - ordinaryStartStored
            + ordinaryPiece.ledgerDissipation - ordinaryPiece.ledgerInput
        let ordinaryMagnitude = abs(kinetic(ordinary) - kinetic(ordinaryStart))
            + abs(ordinaryEndStored - ordinaryStartStored) + abs(ordinaryPiece.ledgerDissipation)
            + abs(ordinaryPiece.ledgerInput)
        var idle = settled
        let idleStart = idle
        let idleStartStored = idleStart.storedEnergy(positions: idleStart.bodies.map(\.kernel.state.positions))
        guard case .committed(let idlePiece) = idle.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("idle ledger baseline did not commit")
        }
        let idleResidual = kinetic(idle) - kinetic(idleStart)
            + idle.storedEnergy(positions: idle.bodies.map(\.kernel.state.positions)) - idleStartStored
            + idlePiece.ledgerDissipation - idlePiece.ledgerInput
        var localIdle = before
        guard case .committed(let localIdlePiece) = localIdle.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
            return XCTFail("local-fill idle ledger baseline did not commit")
        }
        let localIdleResidual = kinetic(localIdle) - startKinetic
            + localIdle.storedEnergy(positions: localIdle.bodies.map(\.kernel.state.positions)) - startStored
            + localIdlePiece.ledgerDissipation - localIdlePiece.ledgerInput
        print("Q82_LEDGER settlePieces=\(settlePieces) hDenominator=\(hDenominator) ramp=\(useRamp) deltaMoles=\(n1 - n0) mole=\(piece.gasInputWork) event=\(piece.localFillEventWork) input=\(piece.ledgerInput) referenceChange=\(fixedPositionReferenceChange) referenceWorkError=\(referenceWorkError) residual=\(residual) ratio=\(abs(residual) / max(rowMagnitude, 1e-30)) ordinaryResidual=\(ordinaryResidual) ordinaryRatio=\(abs(ordinaryResidual) / max(ordinaryMagnitude, 1e-30)) idleResidual=\(idleResidual) localIdleResidual=\(localIdleResidual)")
    }

    func testOptInNotesLocalFillRampedFrameLedgerRefinement() throws {
        let timeScaledTransport = ProcessInfo.processInfo.environment["P3LF_Q82_TIME_SCALED_TRANSPORT"] == "1"
        let (asset, map) = try fixture(timeScaledTransport: timeScaledTransport)
        var base = try world(asset: asset, ledger: true)
        for piece in 0..<32 {
            guard case .committed = base.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
                return XCTFail("Q82 refinement baseline failed at piece \(piece)")
            }
        }
        var settings = base.gas.settings
        settings.majorChangeTransitionDuration = 10.0
        settings.allowOverInflation = true
        base.setGasSettings(settings)

        func kinetic(_ value: World) -> Double {
            value.bodies.reduce(0.0) { total, body in
                let state = body.kernel.state
                return total + state.velocities.indices.reduce(0.0) { sum, i in
                    let inverseMass = state.inverseMasses[i]
                    return sum + (inverseMass > 0.0 ? 0.5 * state.velocities[i].lengthSquared / inverseMass : 0.0)
                }
            }
        }
        func run(_ initial: World, substeps: Int) throws -> (moles: Double, residual: Double, ratio: Double,
                                                             input: Double, gas: Double, event: Double, fills: [Double]) {
            var candidate = initial
            let startKinetic = kinetic(candidate)
            let startPotential = candidate.storedEnergy(positions: candidate.bodies.map(\.kernel.state.positions))
            candidate.gasRamp(body: 0, to: .maximum)
            var input = 0.0, dissipation = 0.0, gas = 0.0, event = 0.0
            for piece in 0..<substeps {
                guard case .committed(let diagnostic) = candidate.advanceSegment(
                    h: 1.0 / (240.0 * Double(substeps)), gravity: .zero, splitDepth: 0
                ) else {
                    XCTFail("Q82 refinement failed at substep \(piece)/\(substeps)")
                    throw WorldLocalFillError.invalidLedgerReference
                }
                input += diagnostic.ledgerInput
                dissipation += diagnostic.ledgerDissipation
                gas += diagnostic.gasInputWork
                event += diagnostic.localFillEventWork
            }
            let kineticChange = kinetic(candidate) - startKinetic
            let potentialChange = candidate.storedEnergy(positions: candidate.bodies.map(\.kernel.state.positions)) - startPotential
            let residual = kineticChange + potentialChange + dissipation - input
            let magnitude = abs(kineticChange) + abs(potentialChange) + abs(dissipation) + abs(input)
            return (try XCTUnwrap(candidate.gas.cell(0)).moles, residual,
                    abs(residual) / max(magnitude, 1e-30), input, gas, event,
                    candidate.localFills[0]?.state.fill ?? [])
        }

        var localBase = base
        try localBase.enableLocalFill(map, body: 0)
        var coarseResidual: Double?
        var coarseFills: [Double]?
        var expectedMoles: Double?
        var previousCandidateRatio: Double?
        let substepCounts = ProcessInfo.processInfo.environment["P3LF_Q82_FINE_REFINEMENT"] == "1"
            ? [1, 2, 4, 8, 16, 32, 64] : [1, 2, 4, 8, 16]
        for substeps in substepCounts {
            let local = try run(localBase, substeps: substeps)
            let ordinary = try run(base, substeps: substeps)
            XCTAssertEqual(local.moles, ordinary.moles, accuracy: 1e-12)
            if let expectedMoles { XCTAssertEqual(local.moles, expectedMoles, accuracy: 1e-12) }
            else { expectedMoles = local.moles }
            XCTAssertTrue(local.residual.isFinite && ordinary.residual.isFinite)
            if substeps == 1 { coarseResidual = abs(local.residual); coarseFills = local.fills }
            if timeScaledTransport {
                // The same physical frame must not erase a local front merely because contact resolution splits it.
                let reference = try XCTUnwrap(coarseFills)
                XCTAssertEqual(local.fills.count, reference.count)
                let largestFillDifference = zip(local.fills, reference).map { abs($0 - $1) }.max() ?? .infinity
                XCTAssertLessThan(largestFillDifference, 0.002)
                if let previousCandidateRatio { XCTAssertLessThan(local.ratio, previousCandidateRatio) }
                previousCandidateRatio = local.ratio
            }
            if substeps >= 4 {
                // One settled, ramped frame is a short regression gate for the area-target input work, not LF12's
                // full charge/discharge cycle or its stricter adjacent-refinement requirement.
                XCTAssertLessThan(local.ratio, 0.05)
                if !timeScaledTransport || substeps >= 16 {
                    XCTAssertLessThan(abs(local.residual), try XCTUnwrap(coarseResidual) / 10)
                }
            }
            print("Q82_FRAME_LEDGER timeScaledTransport=\(timeScaledTransport) substeps=\(substeps) moles=\(local.moles) localResidual=\(local.residual) localRatio=\(local.ratio) ordinaryResidual=\(ordinary.residual) ordinaryRatio=\(ordinary.ratio) localInput=\(local.input) localMoleWork=\(local.gas) localEventWork=\(local.event) regions=\(local.fills.map { String($0) }.joined(separator: ","))")
        }
    }

    func testQ82TimeScaledTransportMatchesExistingReferenceStep() throws {
        let (asset, existingMap) = try fixture()
        let (_, scaledMap) = try fixture(timeScaledTransport: true)
        var existing = try world(asset: asset, ledger: true)
        var scaled = existing
        try existing.enableLocalFill(existingMap, body: 0)
        try scaled.enableLocalFill(scaledMap, body: 0)
        existing.gasInflateOnce(body: 0)
        scaled.gasInflateOnce(body: 0)
        guard case .committed(let oldPiece) = existing.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0),
              case .committed(let newPiece) = scaled.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
            return XCTFail("Q82 reference-step comparison failed to commit")
        }
        XCTAssertEqual(try XCTUnwrap(existing.gas.cell(0)).moles,
                       try XCTUnwrap(scaled.gas.cell(0)).moles, accuracy: 1e-12)
        let oldFills = try XCTUnwrap(existing.localFills[0]).state.fill
        let newFills = try XCTUnwrap(scaled.localFills[0]).state.fill
        XCTAssertEqual(oldFills.count, newFills.count)
        for (old, new) in zip(oldFills, newFills) { XCTAssertEqual(old, new, accuracy: 1e-12) }
        for (old, new) in zip(existing.bodies[0].kernel.state.positions,
                              scaled.bodies[0].kernel.state.positions) {
            XCTAssertEqual(old.x, new.x, accuracy: 1e-12)
            XCTAssertEqual(old.y, new.y, accuracy: 1e-12)
        }
        XCTAssertEqual(oldPiece.gasInputWork, newPiece.gasInputWork, accuracy: 1e-12)
        XCTAssertEqual(oldPiece.localFillEventWork, newPiece.localFillEventWork, accuracy: 1e-12)
    }

    func testQ82ChargeRestVentFrameRefinementWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_STAGE_REFINEMENT"] == "1" else {
            throw XCTSkip("Set P3LF_Q82_STAGE_REFINEMENT=1 for the charge/rest/vent diagnostic")
        }
        let (asset, oldMap) = try fixture()
        let (_, scaledMap) = try fixture(timeScaledTransport: true)
        var base = try world(asset: asset, ledger: true)
        for piece in 0..<32 {
            guard case .committed = base.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
                return XCTFail("Q82 stage baseline failed at piece \(piece)")
            }
        }
        var settings = base.gas.settings
        settings.majorChangeTransitionDuration = 10.0
        settings.allowOverInflation = true
        settings.singlePuffSmoothingDuration = 1.0 / 240.0
        let cell = try XCTUnwrap(base.gas.cell(0))
        let oneFrameMoles = (cell.limitGasGoal - cell.moles) / 2400.0
        settings.singleInflateVolume = oneFrameMoles * settings.rt / settings.ambientPressure
        settings.singleDeflateVolume = settings.singleInflateVolume
        base.setGasSettings(settings)

        func kinetic(_ world: World) -> Double {
            world.bodies.reduce(0.0) { total, body in
                let state = body.kernel.state
                return total + state.velocities.indices.reduce(0.0) { sum, i in
                    let inverseMass = state.inverseMasses[i]
                    return sum + (inverseMass > 0.0 ? 0.5 * state.velocities[i].lengthSquared / inverseMass : 0.0)
                }
            }
        }

        for scaled in [false, true] {
            for substeps in [1, 2, 4, 8, 16] {
                var world = base
                try world.enableLocalFill(scaled ? scaledMap : oldMap, body: 0)
                var reference = base
                world.gasInflateOnce(body: 0)
                reference.gasInflateOnce(body: 0)
                var previousKinetic = kinetic(world)
                var previousPotential = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
                for phase in ["charge", "rest", "vent"] {
                    if phase == "vent" {
                        world.gasDeflateOnce(body: 0)
                        reference.gasDeflateOnce(body: 0)
                    }
                    var input = 0.0, dissipation = 0.0, event = 0.0
                    var maximumKinetic = 0.0, referenceMaximumKinetic = 0.0
                    for step in 0..<substeps {
                        let h = 1.0 / (240.0 * Double(substeps))
                        guard case .committed(let piece) = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0),
                              case .committed = reference.advanceSegment(h: h, gravity: .zero, splitDepth: 0) else {
                            return XCTFail("Q82 stage failed at \(phase) \(step)/\(substeps), scaled=\(scaled)")
                        }
                        input += piece.ledgerInput
                        dissipation += piece.ledgerDissipation
                        event += piece.localFillEventWork
                        maximumKinetic = max(maximumKinetic, kinetic(world))
                        referenceMaximumKinetic = max(referenceMaximumKinetic, kinetic(reference))
                    }
                    let nextKinetic = kinetic(world)
                    let nextPotential = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
                    let residual = nextKinetic - previousKinetic + nextPotential - previousPotential + dissipation - input
                    let magnitude = abs(nextKinetic - previousKinetic) + abs(nextPotential - previousPotential)
                        + abs(dissipation) + abs(input)
                    previousKinetic = nextKinetic
                    previousPotential = nextPotential
                    let regions = try XCTUnwrap(world.localFills[0]).state.fill.map { String($0) }.joined(separator: ",")
                    print("Q82_STAGE scaled=\(scaled) substeps=\(substeps) phase=\(phase) moles=\(try XCTUnwrap(world.gas.cell(0)).moles) ratio=\(abs(residual) / max(magnitude, 1e-30)) residual=\(residual) input=\(input) event=\(event) kineticPeak=\(maximumKinetic) ordinaryKineticPeak=\(referenceMaximumKinetic) regions=\(regions)")
                    XCTAssertTrue(residual.isFinite && event.isFinite)
                }
            }
        }
    }

    /// One seed row, short enough for a failure log. Window pairs use the external index.
    /// Ground rows have both edge endpoints at -1. Other rows are body or self contact.
    private static func seedConstraintSummary(_ constraints: [WorldSeedConstraint]) -> String {
        guard !constraints.isEmpty else { return "none" }
        return constraints.map { constraint in
            let kind: String
            if constraint.pointOwner >= 0, constraint.edgeOwner < 0, constraint.edgeOwner != Int.min {
                kind = "window:\(constraint.pointOwner)/\(-1 - constraint.edgeOwner)"
            } else if constraint.edgeOwner >= 0, constraint.pointOwner < 0, constraint.pointOwner != Int.min {
                kind = "window:\(constraint.edgeOwner)/\(-1 - constraint.pointOwner)"
            } else if constraint.edge0 < 0, constraint.edge1 < 0 {
                kind = "ground:\(constraint.pointOwner)"
            } else {
                kind = "body:\(constraint.pointOwner)/\(constraint.edgeOwner)"
            }
            return "\(kind)@\(constraint.eventFraction)"
        }.joined(separator: ",")
    }

    func testQ82ExternalFullCycleWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_FULL_CYCLE"] == "1" else {
            throw XCTSkip("Set P3LF_Q82_FULL_CYCLE=1 and P3LF_NECK_ASSETS for the physical cycle")
        }
        guard let path = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"] else {
            return XCTFail("P3LF_NECK_ASSETS is required")
        }
        let shape = ProcessInfo.processInfo.environment["P3LF_Q82_CYCLE_SHAPE"] ?? "notes"
        guard ["notes", "bunny"].contains(shape) else { return XCTFail("Q82 cycle shape must be notes or bunny") }
        let substeps = ProcessInfo.processInfo.environment["P3LF_Q82_CYCLE_SUBSTEPS"].flatMap(Int.init) ?? 1
        guard [1, 2, 4, 8, 16].contains(substeps) else { return XCTFail("Q82 cycle substeps must be 1, 2, 4, 8 or 16") }
        let (asset, map) = try fixture(directory: URL(fileURLWithPath: path).appendingPathComponent(shape),
                                       shape: shape, timeScaledTransport: true)
        var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        let geometry = try XCTUnwrap(kernel.reference.inflationReferenceGeometry)
        let startFill = 0.05
        let startPositions = geometry.positions(at: startFill)
        kernel.setFill(startFill)
        kernel.updateActiveInflationReference(mode: .sharedGeometry)
        kernel.state.positions = startPositions
        kernel.state.previousPositions = startPositions
        var configuration = WorldConfiguration()
        configuration.diagnostics = .none
        configuration.diagnostics.ledger = true
        configuration.q82TriangleSeedRetryFromCommittedStart =
            ProcessInfo.processInfo.environment["P3LF_Q82_CYCLE_TRIANGLE_SEED_RETRY"] == "1"
        var world = try World(bodies: [kernel], configuration: configuration)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        var gasSettings = WorldGasSettings()
        gasSettings.majorChangeTransitionDuration = 10.0
        gasSettings.overInflationRecoverySlider = 0
        world.setGasSettings(gasSettings)
        world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
        let objectiveMaterialDamping = ProcessInfo.processInfo.environment["P3LF_Q82_CYCLE_OBJECTIVE_DAMPING"] == "1"
        try world.enableLocalFill(map, body: 0, objectiveMaterialDamping: objectiveMaterialDamping)

        let progressHandle: FileHandle? = {
            guard let log = ProcessInfo.processInfo.environment["P3LF_Q82_CYCLE_LOG"] else { return nil }
            guard FileManager.default.createFile(atPath: log, contents: Data()) else { return nil }
            return try? FileHandle(forWritingTo: URL(fileURLWithPath: log))
        }()
        defer { try? progressHandle?.close() }
        func record(_ line: String) {
            print(line)
            progressHandle?.write(Data((line + "\n").utf8))
            progressHandle?.synchronizeFile()
        }
        let vertexLog = ProcessInfo.processInfo.environment["P3LF_Q82_CYCLE_VERTEX_LOG"]
        func vertexCheckpoint(phase: String, second: Int) throws -> [String: Any] {
            let cell = try XCTUnwrap(world.gas.cell(0))
            let fills = try XCTUnwrap(world.localFills[0]).state.fill
            let state = world.bodies[0].kernel.state
            let positions = state.positions.prefix(asset.vertexCount)
            return ["phase": phase, "second": second, "moles": cell.moles,
                    "regionFills": fills,
                    "vertices": positions.map { ["x": $0.x, "y": $0.y] },
                    "meshPositions": state.positions.map { ["x": $0.x, "y": $0.y] },
                    "meshVelocities": state.velocities.map { ["x": $0.x, "y": $0.y] },
                    "inverseMasses": state.inverseMasses]
        }
        var vertexCheckpoints: [[String: Any]] = []
        func writeVertexCheckpoints() throws {
            guard let vertexLog else { return }
            let payload: [String: Any] = ["shape": shape, "boundaryCount": asset.vertexCount,
                                          "substeps": substeps,
                                          "objectiveMaterialDamping": objectiveMaterialDamping,
                                          "triangleSeedRetry": configuration.q82TriangleSeedRetryFromCommittedStart,
                                          "frames": vertexCheckpoints]
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            try data.write(to: URL(fileURLWithPath: vertexLog), options: .atomic)
        }
        if vertexLog != nil {
            vertexCheckpoints.append(try vertexCheckpoint(phase: "initial", second: 0))
            try writeVertexCheckpoints()
        }
        func kinetic(_ value: World) -> Double {
            value.bodies.reduce(0.0) { total, body in
                let state = body.kernel.state
                return total + state.velocities.indices.reduce(0.0) { sum, i in
                    let inverseMass = state.inverseMasses[i]
                    return sum + (inverseMass > 0.0 ? 0.5 * state.velocities[i].lengthSquared / inverseMass : 0.0)
                }
            }
        }
        let h = 1.0 / (240.0 * Double(substeps))
        var cumulativeEvent = 0.0
        var cumulativeInput = 0.0
        var cumulativeDissipation = 0.0
        var cumulativeAllocationDissipation = 0.0
        var cumulativeAllocationRelease = 0.0
        var cumulativeRowMagnitude = 0.0
        var cumulativeLedgerResidual = 0.0
        var cumulativeTriangleSeedRetries = 0
        var peakKinetic = 0.0
        record("Q82_CYCLE_BEGIN shape=\(shape) substeps=\(substeps) objectiveMaterialDamping=\(objectiveMaterialDamping) triangleSeedRetry=\(configuration.q82TriangleSeedRetryFromCommittedStart) startMoles=\(try XCTUnwrap(world.gas.cell(0)).moles) standardMoles=\(registration.standardMoles) h=\(h)")
        for (phase, seconds) in [("charge", 10), ("restAfterCharge", 2), ("vent", 10), ("restAfterVent", 2)] {
            if phase == "charge" { world.gasRamp(body: 0, to: .standard) }
            if phase == "vent" { world.gasRamp(body: 0, to: .empty) }
            var checkpointKinetic = kinetic(world)
            var checkpointPotential = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
            var checkpointInput = 0.0, checkpointDissipation = 0.0
            var checkpointEvent = 0.0, checkpointPeakKinetic = 0.0
            var checkpointAllocationDissipation = 0.0, checkpointAllocationRelease = 0.0
            var checkpointTransportDissipation = 0.0
            var checkpointTriangleSeedRetries = 0
            var previousPieceKinetic = checkpointKinetic
            var previousPiecePotential = checkpointPotential
            for piece in 0..<(seconds * 240 * substeps) {
                let outcome = world.advanceSegment(h: h, gravity: .zero, splitDepth: 0)
                guard case .committed(let diagnostic) = outcome else {
                    if case .failed(let failure) = outcome {
                        let committedMoles = world.gas.cell(0)?.moles ?? .nan
                        let committedFills = world.localFills[0]?.state.fill ?? []
                        let constraintDetails = failure.seedConstraints.map {
                            "point=\($0.point) edge0=\($0.edge0) edge1=\($0.edge1) owner=\($0.pointOwner)/\($0.edgeOwner) s=\($0.edgeParameter) frac=\($0.eventFraction)"
                        }.joined(separator: "; ")
                        record("Q82_CYCLE_FAILED phase=\(phase) piece=\(piece + 1) substeps=\(substeps) reason=\(failure.reason.rawValue) localFillDetail=\(failure.localFillDetail ?? "none") outer=\(failure.outerIterations) seedRounds=\(failure.seedRounds) seedConstraints=\(failure.seedConstraints.count) seedConstraintSummary=\(Self.seedConstraintSummary(failure.seedConstraints)) seedConstraintDetails=[\(constraintDetails)] seedScale=\(failure.seedTriangleScale) seedBody=\(failure.seedLimitingBody) seedTriangle=\(failure.seedLimitingTriangle) seedRetryBlock=\(failure.seedRetryBlock) startMoles=\(committedMoles) regionMin=\(committedFills.min() ?? .nan) regionMax=\(committedFills.max() ?? .nan) failedIslands=\(failure.failedIslands) inputMoles=\(failure.inputMoles) failingEvent=\(String(describing: failure.failingEvent))")
                    } else {
                        record("Q82_CYCLE_FAILED phase=\(phase) piece=\(piece + 1) substeps=\(substeps) reason=unknown")
                    }
                    return XCTFail("Q82 full cycle failed at \(phase) piece \(piece + 1)")
                }
                let currentKinetic = kinetic(world)
                let currentPotential = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
                let pieceInput = diagnostic.ledgerInput
                let pieceDissipation = diagnostic.ledgerDissipation
                let pieceResidual = currentKinetic - previousPieceKinetic
                    + currentPotential - previousPiecePotential + pieceDissipation - pieceInput
                let pieceMagnitude = abs(currentKinetic - previousPieceKinetic)
                    + abs(currentPotential - previousPiecePotential) + abs(pieceDissipation) + abs(pieceInput)
                guard pieceResidual.isFinite, pieceMagnitude.isFinite,
                      diagnostic.localAllocationDissipation.isFinite,
                      diagnostic.localAllocationRelease.isFinite,
                      diagnostic.localAllocationDissipation >= -1e-12,
                      diagnostic.localAllocationRelease >= -1e-12 else {
                    record("Q82_CYCLE_LEDGER_FAILED phase=\(phase) piece=\(piece + 1) residual=\(pieceResidual) rowMagnitude=\(pieceMagnitude) allocationDissipation=\(diagnostic.localAllocationDissipation) allocationRelease=\(diagnostic.localAllocationRelease)")
                    return XCTFail("Q82 LF12 per-piece ledger or allocation diagnostic failed")
                }
                cumulativeRowMagnitude += pieceMagnitude
                cumulativeLedgerResidual += pieceResidual
                cumulativeAllocationDissipation += diagnostic.localAllocationDissipation
                cumulativeAllocationRelease += diagnostic.localAllocationRelease
                if diagnostic.q82TriangleSeedRetriedFromCommittedStart {
                    checkpointTriangleSeedRetries += 1
                    cumulativeTriangleSeedRetries += 1
                }
                previousPieceKinetic = currentKinetic
                previousPiecePotential = currentPotential
                checkpointPeakKinetic = max(checkpointPeakKinetic, currentKinetic)
                peakKinetic = max(peakKinetic, currentKinetic)
                checkpointInput += diagnostic.ledgerInput
                checkpointDissipation += diagnostic.ledgerDissipation
                checkpointEvent += diagnostic.localFillEventWork
                checkpointAllocationDissipation += diagnostic.localAllocationDissipation
                checkpointAllocationRelease += diagnostic.localAllocationRelease
                checkpointTransportDissipation += diagnostic.localTransportDissipation
                cumulativeEvent += diagnostic.localFillEventWork
                cumulativeInput += diagnostic.ledgerInput
                cumulativeDissipation += diagnostic.ledgerDissipation
                if (piece + 1) % (240 * substeps) == 0 {
                    let deltaKinetic = currentKinetic - checkpointKinetic
                    let deltaPotential = currentPotential - checkpointPotential
                    let residual = deltaKinetic + deltaPotential + checkpointDissipation - checkpointInput
                    let rowMagnitude = abs(deltaKinetic) + abs(deltaPotential)
                        + abs(checkpointDissipation) + abs(checkpointInput)
                    let cell = try XCTUnwrap(world.gas.cell(0))
                    let fills = try XCTUnwrap(world.localFills[0]).state.fill
                    let areaTarget = cell.map.state(moles: cell.moles).targetArea
                    let triangles = map.materialTriangleFill(fills, target: areaTarget)
                    record("Q82_CYCLE phase=\(phase) second=\((piece + 1) / (240 * substeps)) moles=\(cell.moles) fillMin=\(fills.min() ?? .nan) fillMax=\(fills.max() ?? .nan) regionFills=\(fills.map { String($0) }.joined(separator: ",")) triangleDelta=\(triangles.delta) triangleResidual=\(triangles.residualRelative) ledgerRatio=\(abs(residual) / max(rowMagnitude, 1e-30)) ledgerResidual=\(residual) eventWork=\(checkpointEvent) allocationDissipation=\(checkpointAllocationDissipation) allocationRelease=\(checkpointAllocationRelease) transportDissipation=\(checkpointTransportDissipation) kineticPeak=\(checkpointPeakKinetic) triangleSeedRetries=\(checkpointTriangleSeedRetries) cumulativeTriangleSeedRetries=\(cumulativeTriangleSeedRetries) cumulativeEvent=\(cumulativeEvent) cumulativeInput=\(cumulativeInput) cumulativeDissipation=\(cumulativeDissipation) cumulativeRowMagnitude=\(cumulativeRowMagnitude) cumulativeLedgerResidual=\(cumulativeLedgerResidual) cumulativeAllocationDissipation=\(cumulativeAllocationDissipation) cumulativeAllocationRelease=\(cumulativeAllocationRelease)")
                    if vertexLog != nil {
                        vertexCheckpoints.append(try vertexCheckpoint(phase: phase,
                            second: (piece + 1) / (240 * substeps)))
                        try writeVertexCheckpoints()
                    }
                    XCTAssertTrue(triangles.bracketOK && triangles.residualRelative <= 1e-6)
                    checkpointKinetic = currentKinetic
                    checkpointPotential = currentPotential
                    checkpointInput = 0
                    checkpointDissipation = 0
                    checkpointEvent = 0
                    checkpointPeakKinetic = 0
                    checkpointAllocationDissipation = 0
                    checkpointAllocationRelease = 0
                    checkpointTransportDissipation = 0
                    checkpointTriangleSeedRetries = 0
                }
            }
        }
        let eventAllowance = cumulativeAllocationDissipation + 0.05 * cumulativeRowMagnitude
        let ledgerRatio = abs(cumulativeLedgerResidual) / max(cumulativeRowMagnitude, 1e-30)
        record("Q82_CYCLE_END shape=\(shape) substeps=\(substeps) finalMoles=\(try XCTUnwrap(world.gas.cell(0)).moles) cumulativeTriangleSeedRetries=\(cumulativeTriangleSeedRetries) cumulativeEvent=\(cumulativeEvent) cumulativeInput=\(cumulativeInput) cumulativeDissipation=\(cumulativeDissipation) cumulativeAllocationDissipation=\(cumulativeAllocationDissipation) cumulativeAllocationRelease=\(cumulativeAllocationRelease) cumulativeRowMagnitude=\(cumulativeRowMagnitude) cumulativeLedgerResidual=\(cumulativeLedgerResidual) ledgerRatio=\(ledgerRatio) eventAllowance=\(eventAllowance) eventExcess=\(abs(cumulativeEvent) - eventAllowance) kineticPeak=\(peakKinetic)")
    }

    func testQ82AllocatorCycleLedgerWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_ALLOCATOR_CYCLE"] == "1",
              let path = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"] else {
            throw XCTSkip("Set P3LF_Q82_ALLOCATOR_CYCLE=1 and P3LF_NECK_ASSETS")
        }
        let (asset, map) = try fixture(directory: URL(fileURLWithPath: path).appendingPathComponent("notes"),
                                       shape: "notes", timeScaledTransport: true)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        kernel.setFill(0.05)
        var world = try World(bodies: [kernel], configuration: WorldConfiguration())
        var settings = WorldGasSettings()
        settings.majorChangeTransitionDuration = 10
        settings.overInflationRecoverySlider = 0
        world.setGasSettings(settings)
        world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
        var cell = try XCTUnwrap(world.gas.cell(0))
        let initialMoles = cell.moles
        let standardMoles = cell.standardMoles
        var channel = GasRateChannel()
        var time = 0.0
        let h = 1.0 / 240.0
        var regional = map.uniformState(fill: 0.05)
        var cumulativeDissipation = 0.0, cumulativeRelease = 0.0, cumulativeTransport = 0.0
        let handle: FileHandle? = {
            guard let log = ProcessInfo.processInfo.environment["P3LF_Q82_ALLOCATOR_CYCLE_LOG"],
                  FileManager.default.createFile(atPath: log, contents: Data()) else { return nil }
            return try? FileHandle(forWritingTo: URL(fileURLWithPath: log))
        }()
        defer { try? handle?.close() }
        func record(_ line: String) {
            print(line)
            handle?.write(Data((line + "\n").utf8))
            handle?.synchronizeFile()
        }
        record("Q82_ALLOC_CYCLE_BEGIN initialMoles=\(initialMoles) standardMoles=\(standardMoles)")
        for (phase, seconds) in [("charge", 10), ("restAfterCharge", 2), ("vent", 10), ("restAfterVent", 2)] {
            if phase == "charge" {
                channel.add(amount: standardMoles - cell.moles, from: time, duration: 10, species: .air)
            }
            if phase == "vent" { channel.add(amount: -cell.moles, from: time, duration: 10) }
            var phaseDissipation = 0.0, phaseRelease = 0.0, phaseTransport = 0.0
            for piece in 1...(seconds * 240) {
                let end = time + h
                let input = WorldGasPieceInput.make(cell: cell, channel: channel,
                                                    pendingAfter: channel.remaining(after: end), settings: settings,
                                                    from: time, to: end, holdFrame: nil)
                let candidate = cell.moles + input.total
                let mode: P3LFMode = input.total > 0 ? .inflate(map.nozzle) :
                    (input.total < 0 ? .deflate(map.nozzle) : .rest)
                let targetArea = cell.map.state(moles: candidate).targetArea
                switch map.allocate(regional, P3LFSegment(targetArea: targetArea, h: h,
                                                           mode: mode), diagnostics: true) {
                case let .success((next, diagnostic)):
                    regional = next
                    cell.moles = candidate
                    phaseDissipation += diagnostic.dissipation
                    phaseRelease += diagnostic.release
                    phaseTransport += diagnostic.transportDissipation
                    cumulativeDissipation += diagnostic.dissipation
                    cumulativeRelease += diagnostic.release
                    cumulativeTransport += diagnostic.transportDissipation
                case .failure(let failure):
                    record("Q82_ALLOC_CYCLE_FAILED phase=\(phase) piece=\(piece) moles=\(cell.moles) targetMoles=\(candidate) reason=\(failure)")
                    return XCTFail("Q82 pure allocation cycle failed")
                }
                time = end
                if piece % 240 == 0 {
                    record("Q82_ALLOC_CYCLE phase=\(phase) second=\(piece / 240) moles=\(cell.moles) fillMin=\(regional.fill.min() ?? .nan) fillMax=\(regional.fill.max() ?? .nan) regionFills=\(regional.fill.map { String($0) }.joined(separator: ",")) phaseDissipation=\(phaseDissipation) phaseRelease=\(phaseRelease) phaseTransport=\(phaseTransport) cumulativeDissipation=\(cumulativeDissipation) cumulativeRelease=\(cumulativeRelease) cumulativeTransport=\(cumulativeTransport)")
                }
            }
        }
        record("Q82_ALLOC_CYCLE_END finalMoles=\(cell.moles) cumulativeDissipation=\(cumulativeDissipation) cumulativeRelease=\(cumulativeRelease) cumulativeTransport=\(cumulativeTransport)")
    }

    func testQ82VentTailAllocationReplayWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_VENT_TAIL_REPLAY"] == "1",
              let assetsPath = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"],
              let cyclePath = ProcessInfo.processInfo.environment["P3LF_Q82_CYCLE_LOG"] else {
            throw XCTSkip("Set P3LF_Q82_VENT_TAIL_REPLAY=1, P3LF_NECK_ASSETS and P3LF_Q82_CYCLE_LOG")
        }
        let (asset, map) = try fixture(directory: URL(fileURLWithPath: assetsPath).appendingPathComponent("notes"),
                                       shape: "notes", timeScaledTransport: true)
        let lines = try String(contentsOfFile: cyclePath, encoding: .utf8).split(separator: "\n")
        func value(second: Int, key: String) throws -> String {
            let prefix = "Q82_CYCLE phase=vent second=\(second) "
            let row = try XCTUnwrap(lines.first { $0.hasPrefix(prefix) })
            let field = try XCTUnwrap(row.split(separator: " ").first { $0.hasPrefix("\(key)=") })
            return String(field.dropFirst(key.count + 1))
        }
        let n8 = try XCTUnwrap(Double(value(second: 8, key: "moles")))
        let n9 = try XCTUnwrap(Double(value(second: 9, key: "moles")))
        let fills = try value(second: 9, key: "regionFills").split(separator: ",").map {
            try XCTUnwrap(Double($0))
        }
        XCTAssertEqual(fills.count, map.regionCount)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        kernel.setFill(0.05)
        var world = try World(bodies: [kernel], configuration: WorldConfiguration())
        world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
        let cell = try XCTUnwrap(world.gas.cell(0))
        let emptyTarget = cell.map.state(moles: 0).targetArea
        XCTAssertTrue(map.materialTriangleFill(fills, target: emptyTarget).bracketOK,
                      "roundoff at the exact empty target must remain bracketed")
        XCTAssertFalse(map.materialTriangleFill(fills, target: emptyTarget * (1 - 1e-7)).bracketOK,
                       "a materially infeasible target must still be rejected")
        var state = P3LocalFillState(fill: fills, lastSource: map.nozzle)
        state.committedArea = cell.map.state(moles: n9).targetArea
        state.ventHold = true
        print("Q82_VENT_REPLAY_BEGIN n8=\(n8) n9=\(n9) regionCount=\(fills.count) restPremium=nil ventHold=true")
        for piece in 1...240 {
            let moles = piece == 240 ? 0.0 : max(0, n9 - (n8 - n9) * Double(piece) / 240.0)
            let target = cell.map.state(moles: moles).targetArea
            let segment = P3LFSegment(targetArea: target, h: 1.0 / 240.0, mode: .deflate(map.nozzle))
            switch map.allocate(state, segment, diagnostics: true) {
            case .success((let next, let diag)):
                if !diag.dissipation.isFinite || diag.dissipation < -1e-12
                    || !diag.release.isFinite || diag.release < -1e-12 {
                    print("Q82_VENT_REPLAY piece=\(piece) result=ledgerFailed moles=\(moles) allocationDissipation=\(diag.dissipation) allocationRelease=\(diag.release)")
                    return XCTFail("Q82 vent-tail allocation diagnostic must remain finite and nonnegative")
                }
                let triangles = map.materialTriangleFill(next.fill, target: target)
                if !triangles.bracketOK || triangles.residualRelative > 1e-6 {
                    let minimumArea = map.mesh.triangles.reduce(0.0) { total, triangle in
                        let a = map.mesh.rawPosition(triangle[0], fill: 0)
                        let b = map.mesh.rawPosition(triangle[1], fill: 0)
                        let c = map.mesh.rawPosition(triangle[2], fill: 0)
                        return total + 0.5 * Vec2.cross(b - a, c - a)
                    }
                    print("Q82_VENT_REPLAY piece=\(piece) result=triangleFailed moles=\(moles) bracket=\(triangles.bracketOK) residual=\(triangles.residualRelative) targetArea=\(target) minimumArea=\(minimumArea) lowerGap=\(minimumArea - target)")
                    return XCTFail("Q82 vent-tail triangle area must remain bracketed through empty gas")
                }
                state = next
                if piece % 40 == 0 || piece == 199 {
                    print("Q82_VENT_REPLAY piece=\(piece) result=committed moles=\(moles) minFill=\(state.fill.min() ?? .nan) maxFill=\(state.fill.max() ?? .nan) residual=\(diag.residualRelative) triangleDelta=\(triangles.delta) triangleResidual=\(triangles.residualRelative) allocationDissipation=\(diag.dissipation) allocationRelease=\(diag.release)")
                }
            case .failure(let failure):
                print("Q82_VENT_REPLAY piece=\(piece) result=failed moles=\(moles) reason=\(failure)")
                return XCTFail("Q82 vent-tail allocation failed")
            }
        }
        print("Q82_VENT_REPLAY_END committedPieces=240")
    }

    func testQ82FirstSecondLedgerAgainstOrdinaryReferenceWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_FIRST_SECOND_BASELINE"] == "1",
              let assetPath = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"] else {
            throw XCTSkip("Set P3LF_Q82_FIRST_SECOND_BASELINE=1 and P3LF_NECK_ASSETS")
        }
        let (asset, map) = try fixture(directory: URL(fileURLWithPath: assetPath).appendingPathComponent("notes"),
                                       shape: "notes", timeScaledTransport: true)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        func makeWorld(local: Bool) throws -> World {
            var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
            let geometry = try XCTUnwrap(kernel.reference.inflationReferenceGeometry)
            kernel.setFill(0.05)
            kernel.updateActiveInflationReference(mode: .sharedGeometry)
            kernel.state.positions = geometry.positions(at: 0.05)
            kernel.state.previousPositions = kernel.state.positions
            var configuration = WorldConfiguration()
            configuration.diagnostics = .none
            configuration.diagnostics.ledger = true
            var world = try World(bodies: [kernel], configuration: configuration)
            var gasSettings = WorldGasSettings()
            gasSettings.majorChangeTransitionDuration = 10.0
            gasSettings.overInflationRecoverySlider = 0
            world.setGasSettings(gasSettings)
            world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
            if local { try world.enableLocalFill(map, body: 0) }
            world.gasRamp(body: 0, to: .standard)
            return world
        }
        func kinetic(_ world: World) -> Double {
            world.bodies.reduce(0.0) { total, body in
                let state = body.kernel.state
                return total + state.velocities.indices.reduce(0.0) { sum, i in
                    let inverseMass = state.inverseMasses[i]
                    return sum + (inverseMass > 0.0 ? 0.5 * state.velocities[i].lengthSquared / inverseMass : 0.0)
                }
            }
        }
        let handle: FileHandle? = {
            guard let log = ProcessInfo.processInfo.environment["P3LF_Q82_BASELINE_LOG"],
                  FileManager.default.createFile(atPath: log, contents: Data()) else { return nil }
            return try? FileHandle(forWritingTo: URL(fileURLWithPath: log))
        }()
        defer { try? handle?.close() }
        func record(_ line: String) {
            print(line)
            handle?.write(Data((line + "\n").utf8))
            handle?.synchronizeFile()
        }
        var worlds = [try makeWorld(local: true), try makeWorld(local: false)]
        let labels = ["local", "ordinary"]
        let starts = worlds.map { (kinetic($0), $0.storedEnergy(positions: $0.bodies.map(\.kernel.state.positions))) }
        var inputs = [0.0, 0.0], dissipations = [0.0, 0.0], events = [0.0, 0.0]
        record("Q82_BASELINE_BEGIN shape=notes startFill=0.05 seconds=1 pieces=240")
        for piece in 1...240 {
            for index in worlds.indices {
                guard case .committed(let diagnostic) = worlds[index].advanceSegment(h: 1.0 / 240.0,
                                                                                      gravity: .zero,
                                                                                      splitDepth: 0) else {
                    record("Q82_BASELINE_FAILED piece=\(piece) path=\(labels[index])")
                    return XCTFail("Q82 baseline path \(labels[index]) failed at piece \(piece)")
                }
                inputs[index] += diagnostic.ledgerInput
                dissipations[index] += diagnostic.ledgerDissipation
                events[index] += diagnostic.localFillEventWork
            }
            if piece % 60 == 0 {
                for index in worlds.indices {
                    let world = worlds[index]
                    let endKinetic = kinetic(world)
                    let endPotential = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
                    let changeKinetic = endKinetic - starts[index].0
                    let changePotential = endPotential - starts[index].1
                    let residual = changeKinetic + changePotential + dissipations[index] - inputs[index]
                    let magnitude = abs(changeKinetic) + abs(changePotential) + abs(dissipations[index]) + abs(inputs[index])
                    record("Q82_BASELINE piece=\(piece) path=\(labels[index]) moles=\(try XCTUnwrap(world.gas.cell(0)).moles) ratio=\(abs(residual) / max(magnitude, 1e-30)) residual=\(residual) changeKinetic=\(changeKinetic) changePotential=\(changePotential) input=\(inputs[index]) dissipation=\(dissipations[index]) localEvent=\(events[index])")
                    XCTAssertTrue(residual.isFinite)
                }
            }
        }
        record("Q82_BASELINE_END committedPieces=240")
    }

    func testQ82PhysicalCycleNotesRegionOrderWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_GROUP_TRACE"] == "1",
              let assetPath = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"],
              let cyclePath = ProcessInfo.processInfo.environment["P3LF_Q82_CYCLE_LOG"] else {
            throw XCTSkip("Set P3LF_Q82_GROUP_TRACE=1, P3LF_NECK_ASSETS and P3LF_Q82_CYCLE_LOG")
        }
        let (_, map) = try fixture(directory: URL(fileURLWithPath: assetPath).appendingPathComponent("notes"),
                                    shape: "notes", timeScaledTransport: true)
        let partition = map.partition
        let body = map.bodyRegions
        func centroid(_ region: Int) -> Vec2 { partition.centroid[region] }
        func headOrBeamSplit(_ candidates: [Int], fallback: Double) -> Double {
            let pair = candidates.sorted {
                let lhs = map.laws[$0].area.area(at: 0.5)
                let rhs = map.laws[$1].area.area(at: 0.5)
                return lhs > rhs || (lhs == rhs && $0 < $1)
            }.prefix(2)
            guard pair.count == 2 else { return fallback }
            return pair.map { centroid($0).x }.reduce(0, +) / 2
        }
        // Use the same Q74 notes group classification as the existing LF gate harness; this reads a saved physical
        // trajectory and does not run the original allocator or claim that region fill is rendered geometry.
        let headSplit = partition.waistRegions.isEmpty ? 0.25
            : headOrBeamSplit(body.filter { centroid($0).y < -0.26 }, fallback: 0.30)
        let beamSplit = partition.waistRegions.isEmpty ? 0.32
            : headOrBeamSplit(body.filter { centroid($0).y > -0.19 }, fallback: 0.35)
        var groups = [String: [Int]]()
        for region in body {
            let center = centroid(region)
            let name: String
            if partition.waistRegions.isEmpty {
                if center.y < -0.26 && center.x < 0.25 { name = "LH" }
                else if center.y < -0.26 { name = "RH" }
                else if center.x < 0.23 { name = "LS" }
                else if center.y > -0.19 && center.x < 0.32 { name = "BL" }
                else if center.y > -0.19 { name = "BR" }
                else { name = "RS" }
            } else if center.y < -0.26 { name = center.x < headSplit ? "LH" : "RH" }
            else if center.y > -0.19 { name = center.x < beamSplit ? "BL" : "BR" }
            else { name = center.x < headSplit ? "LS" : "RS" }
            groups[name, default: []].append(region)
        }
        let names = ["LH", "LS", "BL", "BR", "RH", "RS"]
        XCTAssertTrue(names.allSatisfy { !(groups[$0] ?? []).isEmpty })
        let lines = try String(contentsOfFile: cyclePath, encoding: .utf8).split(separator: "\n")
        var count = 0
        for line in lines where line.hasPrefix("Q82_CYCLE phase=") {
            let fields = Dictionary(uniqueKeysWithValues: line.split(separator: " ").compactMap { field -> (String, String)? in
                guard let equal = field.firstIndex(of: "=") else { return nil }
                return (String(field[..<equal]), String(field[field.index(after: equal)...]))
            })
            guard let phase = fields["phase"], let second = fields["second"], let regionText = fields["regionFills"] else {
                return XCTFail("Q82 physical row is incomplete")
            }
            let fills = try regionText.split(separator: ",").map { try XCTUnwrap(Double($0)) }
            XCTAssertEqual(fills.count, map.regionCount)
            let readings = names.map { name -> String in
                let maximum = (groups[name] ?? []).map { map.laws[$0].lambdaLinearFill(fills[$0]) }.max() ?? .nan
                return "\(name)=\(maximum)"
            }
            print("Q82_PHYSICAL_GROUP phase=\(phase) second=\(second) \(readings.joined(separator: " "))")
            count += 1
        }
        XCTAssertGreaterThan(count, 0)
    }

    func testQ82NotesAtProductPhysicalScaleWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_PRODUCT_SCALE"] == "1",
              let assetPath = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"] else {
            throw XCTSkip("Set P3LF_Q82_PRODUCT_SCALE=1 and P3LF_NECK_ASSETS")
        }
        let scale = PhysicsSettings().sizeScale(for: "notes")
        let ordinary = ProcessInfo.processInfo.environment["P3LF_Q82_ORDINARY_SNAPSHOT"] == "1"
        let noInput = ProcessInfo.processInfo.environment["P3LF_Q82_NO_INPUT_SNAPSHOT"] == "1"
        let startFill = ProcessInfo.processInfo.environment["P3LF_Q82_START_FILL"].flatMap(Double.init) ?? 0.05
        guard startFill == 0.05 || (noInput && startFill == 0.5) else {
            return XCTFail("P3LF_Q82_START_FILL must be 0.05, or 0.5 with no gas input")
        }
        let substeps = ProcessInfo.processInfo.environment["P3LF_Q82_SNAPSHOT_SUBSTEPS"].flatMap(Int.init) ?? 1
        let pieceCount = ProcessInfo.processInfo.environment["P3LF_Q82_SNAPSHOT_PIECES"].flatMap(Int.init) ?? 120
        guard [1, 2, 4, 8, 16].contains(substeps),
              substeps == 1 ? (pieceCount == 1 || pieceCount == 60 || pieceCount == 120) : (pieceCount == substeps) else {
            return XCTFail("Use 1, 60 or 120 pieces with one substep, or 2/4/8/16 pieces matching substeps")
        }
        let h = 1.0 / (240.0 * Double(substeps))
        let (asset, map) = try fixture(directory: URL(fileURLWithPath: assetPath).appendingPathComponent("notes"),
                                       shape: "notes", timeScaledTransport: true, physicalScale: scale)
        var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        if ProcessInfo.processInfo.environment["P3LF_Q82_TORQUE_NO_MATERIAL_DAMPING"] == "1" {
            var parameters = kernel.parameters
            parameters.materialRelaxationTime = 0
            kernel = try Kernel(state: kernel.state, reference: kernel.reference, parameters: parameters)
        }
        let geometry = try XCTUnwrap(kernel.reference.inflationReferenceGeometry)
        kernel.setFill(startFill)
        kernel.updateActiveInflationReference(mode: .sharedGeometry)
        kernel.state.positions = geometry.positions(at: startFill)
        kernel.state.previousPositions = kernel.state.positions
        var configuration = WorldConfiguration()
        configuration.diagnostics = .none
        configuration.diagnostics.ledger = true
        if ProcessInfo.processInfo.environment["P3LF_Q82_TORQUE_SOLVE"] == "1" {
            configuration.diagnostics.outerConvergence = true
            configuration.diagnostics.linearResidual = true
        }
        var world = try World(bodies: [kernel], configuration: configuration)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        var gasSettings = WorldGasSettings()
        gasSettings.majorChangeTransitionDuration = 10.0
        gasSettings.overInflationRecoverySlider = 0
        world.setGasSettings(gasSettings)
        world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
        if !ordinary {
            try world.enableLocalFill(map, body: 0,
                objectiveMaterialDamping: ProcessInfo.processInfo.environment["P3LF_Q82_TORQUE_OBJECTIVE_DAMPING"] == "1")
        }
        if !noInput { world.gasRamp(body: 0, to: .standard) }
        let handle: FileHandle? = {
            guard let path = ProcessInfo.processInfo.environment["P3LF_Q82_PRODUCT_SCALE_LOG"],
                  FileManager.default.createFile(atPath: path, contents: Data()) else { return nil }
            return try? FileHandle(forWritingTo: URL(fileURLWithPath: path))
        }()
        defer { try? handle?.close() }
        func record(_ line: String) {
            print(line)
            handle?.write(Data((line + "\n").utf8))
            handle?.synchronizeFile()
        }
        func snapshot(piece: Int) -> [String: Any] {
            let boundary = world.bodies[0].kernel.state.positions.prefix(asset.vertexCount)
            return ["piece": piece, "vertices": boundary.map { ["x": $0.x, "y": $0.y] }]
        }
        func recordMomentum(piece: Int) {
            let state = world.bodies[0].kernel.state
            let indices = state.inverseMasses.indices.filter { state.inverseMasses[$0] > 0 }
            let mass = indices.reduce(0.0) { $0 + 1.0 / state.inverseMasses[$1] }
            let center = indices.reduce(Vec2.zero) { $0 + state.positions[$1] / state.inverseMasses[$1] } / mass
            let linear = indices.reduce(Vec2.zero) { $0 + state.velocities[$1] / state.inverseMasses[$1] }
            let angular = indices.reduce(0.0) { sum, index in
                let position = state.positions[index] - center
                let velocity = state.velocities[index]
                return sum + (position.x * velocity.y - position.y * velocity.x) / state.inverseMasses[index]
            }
            let kinetic = indices.reduce(0.0) { $0 + 0.5 * state.velocities[$1].lengthSquared / state.inverseMasses[$1] }
            let stored = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
            record("Q82_MOMENTUM piece=\(piece) mass=\(mass) centerX=\(center.x) centerY=\(center.y) linearX=\(linear.x) linearY=\(linear.y) angular=\(angular) kinetic=\(kinetic) stored=\(stored)")
            if ProcessInfo.processInfo.environment["P3LF_Q82_TORQUE_SOLVE"] == "1" {
                func rotated(_ angle: Double) -> [[Vec2]] {
                    let c = cos(angle), s = sin(angle)
                    return [state.positions.map { point in
                        let d = point - center
                        return center + Vec2(x: c * d.x - s * d.y, y: s * d.x + c * d.y)
                    }]
                }
                let angle = 1e-4
                let plus = world.storedEnergy(positions: rotated(angle))
                let minus = world.storedEnergy(positions: rotated(-angle))
                record("Q82_TORQUE_POTENTIAL piece=\(piece) fixedParticles=\(state.inverseMasses.count - indices.count) rotationAngle=\(angle) energyPlus=\(plus) energyMinus=\(minus) torqueCentral=\(-(plus - minus) / (2 * angle))")
            }
        }
        var snapshots: [[String: Any]] = [snapshot(piece: 0)]
        record("Q82_PRODUCT_BEGIN shape=notes physicalScale=\(scale) path=\(ordinary ? "ordinary" : "local") input=\(noInput ? "none" : "gasRamp") startFill=\(startFill) pieces=\(pieceCount) substeps=\(substeps) materialRelaxationTime=\(kernel.parameters.materialRelaxationTime) objectiveMaterialDamping=\(ProcessInfo.processInfo.environment["P3LF_Q82_TORQUE_OBJECTIVE_DAMPING"] == "1")")
        recordMomentum(piece: 0)
        if let initial = world.localFills[0]?.state.fill {
            let cell = try XCTUnwrap(world.gas.cell(0))
            let triangles = map.materialTriangleFill(initial, target: cell.map.state(moles: cell.moles).targetArea)
            record("Q82_INITIAL minFill=\(initial.min() ?? .nan) maxFill=\(initial.max() ?? .nan) triangleDelta=\(triangles.delta)")
            if pieceCount == substeps && noInput {
                let target = cell.map.state(moles: cell.moles).targetArea
                let segment = P3LFSegment(targetArea: target, h: h, mode: .rest)
                switch map.allocate(try XCTUnwrap(world.localFills[0]).state, segment, diagnostics: true) {
                case .success((let next, let allocation)):
                    record("Q82_REST_ALLOC minFill=\(next.fill.min() ?? .nan) maxFill=\(next.fill.max() ?? .nan) dissipation=\(allocation.dissipation) release=\(allocation.release) transportDissipation=\(allocation.transportDissipation) quickCheck=\(allocation.quickCheckHit) residual=\(allocation.residualRelative)")
                case .failure(let error):
                    return XCTFail("Q82 direct rest allocation failed: \(error)")
                }
            }
        }
        var cumulativeInput = 0.0
        var cumulativeDissipation = 0.0
        var cumulativeLocalEvent = 0.0
        var cumulativeAllocationDissipation = 0.0
        var cumulativeAllocationRelease = 0.0
        var cumulativeTransportDissipation = 0.0
        for piece in 1...pieceCount {
            guard case .committed(let diagnostic) = world.advanceSegment(h: h,
                                                                          gravity: .zero,
                                                                          splitDepth: 0) else {
                record("Q82_PRODUCT_FAILED piece=\(piece)")
                return XCTFail("Q82 product-size physical step failed at \(piece)")
            }
            cumulativeInput += diagnostic.ledgerInput
            cumulativeDissipation += diagnostic.ledgerDissipation
            cumulativeLocalEvent += diagnostic.localFillEventWork
            cumulativeAllocationDissipation += diagnostic.localAllocationDissipation
            cumulativeAllocationRelease += diagnostic.localAllocationRelease
            cumulativeTransportDissipation += diagnostic.localTransportDissipation
            if ProcessInfo.processInfo.environment["P3LF_Q82_TORQUE_SOLVE"] == "1" && piece == 1 {
                let solve = diagnostic.outer.last
                record("Q82_TORQUE_SOLVE path=\(ordinary ? "ordinary" : "local") input=\(noInput ? "none" : "gasRamp") substeps=\(substeps) stop=\(diagnostic.stopReason) maximumOuterIterations=\(diagnostic.maximumOuterIterations) outerCount=\(diagnostic.outer.count) lastCorrection=\(solve?.maximumCorrection ?? .nan) lastQ=\(solve?.correctionRatio ?? .nan) lastRelativeLinearResidual=\(solve?.relativeLinearResidual ?? .nan) lastNewtonDecrement=\(solve?.newtonDecrement ?? .nan)")
            }
            if piece == 1 || piece == 60 || piece == 120 || piece == pieceCount {
                recordMomentum(piece: piece)
                let cell = try XCTUnwrap(world.gas.cell(0))
                if let fills = world.localFills[0]?.state.fill {
                    let target = cell.map.state(moles: cell.moles).targetArea
                    let triangles = map.materialTriangleFill(fills, target: target)
                    XCTAssertTrue(triangles.bracketOK && triangles.residualRelative <= 1e-12)
                    record("Q82_PRODUCT piece=\(piece) moles=\(cell.moles) minFill=\(fills.min() ?? .nan) maxFill=\(fills.max() ?? .nan) triangleDelta=\(triangles.delta) triangleResidual=\(triangles.residualRelative) stop=\(diagnostic.stopReason) input=\(diagnostic.ledgerInput) localEvent=\(diagnostic.localFillEventWork) allocationDissipation=\(diagnostic.localAllocationDissipation) allocationRelease=\(diagnostic.localAllocationRelease) transportDissipation=\(diagnostic.localTransportDissipation)")
                } else {
                    record("Q82_PRODUCT piece=\(piece) moles=\(cell.moles) uniformFill=\(world.bodies[0].kernel.fill) stop=\(diagnostic.stopReason) input=\(diagnostic.ledgerInput) localEvent=\(diagnostic.localFillEventWork)")
                }
                snapshots.append(snapshot(piece: piece))
            }
        }
        record("Q82_PRODUCT_LEDGER pieces=\(pieceCount) cumulativeInput=\(cumulativeInput) cumulativeDissipation=\(cumulativeDissipation) cumulativeLocalEvent=\(cumulativeLocalEvent) cumulativeAllocationDissipation=\(cumulativeAllocationDissipation) cumulativeAllocationRelease=\(cumulativeAllocationRelease) cumulativeTransportDissipation=\(cumulativeTransportDissipation)")
        if let path = ProcessInfo.processInfo.environment["P3LF_Q82_PRODUCT_VERTEX_LOG"] {
            let data = try JSONSerialization.data(withJSONObject: ["shape": "notes", "scale": scale,
                                                             "boundaryCount": asset.vertexCount, "frames": snapshots],
                                                  options: [.sortedKeys])
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        }
        record("Q82_PRODUCT_END committedPieces=\(pieceCount)")
    }

    func testQ82TriangleWarningIndependentUpperBoundWhenRequested() throws {
        guard let assetsPath = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"],
              let cyclePath = ProcessInfo.processInfo.environment["P3LF_Q82_CYCLE_LOG"] else {
            throw XCTSkip("Set P3LF_NECK_ASSETS and P3LF_Q82_CYCLE_LOG for the triangle-area bound")
        }
        let (asset, map) = try fixture(directory: URL(fileURLWithPath: assetsPath).appendingPathComponent("notes"),
                                       shape: "notes", timeScaledTransport: true)
        let contents = try String(contentsOfFile: cyclePath, encoding: .utf8)
        let firstSecond = try XCTUnwrap(contents.split(separator: "\n").first {
            $0.hasPrefix("Q82_CYCLE phase=charge second=1 ")
        })
        let values = firstSecond.split(separator: " ")
        let moleField = try XCTUnwrap(values.first { $0.hasPrefix("moles=") })
        let fillsField = try XCTUnwrap(values.first { $0.hasPrefix("regionFills=") })
        let moles = try XCTUnwrap(Double(moleField.dropFirst("moles=".count)))
        let regions = try fillsField.dropFirst("regionFills=".count).split(separator: ",").map {
            try XCTUnwrap(Double($0))
        }
        XCTAssertEqual(regions.count, map.regionCount)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        let gasMap = P3FillMap(response: registration.response, softness: 50,
                               ambientPressure: WorldGasSettings().ambientPressure, liquidVolume: 0)
        let target = gasMap.state(moles: moles).targetArea
        let vertex = map.baseVertexFills(regions)
        let baseline = map.mesh.triangles.map { triangle in
            triangle.reduce(0.0) { $0 + vertex[$1] } / 3.0
        }
        func triangleArea(_ triangle: [Int], fill: Double) -> Double {
            let a = map.mesh.rawPosition(triangle[0], fill: fill)
            let b = map.mesh.rawPosition(triangle[1], fill: fill)
            let c = map.mesh.rawPosition(triangle[2], fill: fill)
            return 0.5 * Vec2.cross(b - a, c - a)
        }
        func maximumArea(_ triangle: [Int], from lo: Double, to hi: Double) -> Double {
            guard hi > lo else { return triangleArea(triangle, fill: lo) }
            let midpoint = 0.5 * (lo + hi)
            let start = triangleArea(triangle, fill: lo)
            let middle = triangleArea(triangle, fill: midpoint)
            let end = triangleArea(triangle, fill: hi)
            let quadratic = 2 * (end + start - 2 * middle)
            let linear = end - start - quadratic
            var maximum = max(start, end)
            if quadratic < 0 {
                let stationary = -linear / (2 * quadratic)
                if stationary > 0 && stationary < 1 {
                    maximum = max(maximum, quadratic * stationary * stationary + linear * stationary + start)
                }
            }
            return maximum
        }
        let warning = 0.025
        var baselineArea = 0.0, uniformWarningArea = 0.0, independentUpperBound = 0.0
        for (index, triangle) in map.mesh.triangles.enumerated() {
            let fill = baseline[index]
            let lower = max(fill - warning, 0)
            let upper = min(fill + warning, 1)
            baselineArea += triangleArea(triangle, fill: fill)
            uniformWarningArea += triangleArea(triangle, fill: upper)
            var maximum = -Double.infinity
            if lower <= 0.5 { maximum = max(maximum, maximumArea(triangle, from: lower, to: min(upper, 0.5))) }
            if upper >= 0.5 { maximum = max(maximum, maximumArea(triangle, from: max(lower, 0.5), to: upper)) }
            independentUpperBound += maximum
        }
        let actual = map.materialTriangleFill(regions, target: target)
        XCTAssertTrue(actual.bracketOK)
        XCTAssertEqual(actual.residualRelative, 0, accuracy: 1e-12)
        print("Q82_AREA_BOUND moles=\(moles) target=\(target) baselineArea=\(baselineArea) uniformWarningArea=\(uniformWarningArea) independentUpperBound=\(independentUpperBound) targetMinusIndependentBound=\(target - independentUpperBound) actualDelta=\(actual.delta) triangleCount=\(map.mesh.triangles.count)")
    }

    func testQ82TriangleSmoothingTradeoffWhenRequested() throws {
        guard let assetsPath = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"],
              let cyclePath = ProcessInfo.processInfo.environment["P3LF_Q82_CYCLE_LOG"] else {
            throw XCTSkip("Set P3LF_NECK_ASSETS and P3LF_Q82_CYCLE_LOG for the smoothing tradeoff")
        }
        let (asset, map) = try fixture(directory: URL(fileURLWithPath: assetsPath).appendingPathComponent("notes"),
                                       shape: "notes", timeScaledTransport: true)
        let lines = try String(contentsOfFile: cyclePath, encoding: .utf8).split(separator: "\n")
        let firstSecond = try XCTUnwrap(lines.first { $0.hasPrefix("Q82_CYCLE phase=charge second=1 ") })
        let fields = firstSecond.split(separator: " ")
        let moles = try XCTUnwrap(Double(try XCTUnwrap(fields.first { $0.hasPrefix("moles=") }).dropFirst("moles=".count)))
        let regions = try XCTUnwrap(fields.first { $0.hasPrefix("regionFills=") })
            .dropFirst("regionFills=".count).split(separator: ",").compactMap { Double($0) }
        XCTAssertEqual(regions.count, map.regionCount)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        let gasMap = P3FillMap(response: registration.response, softness: 50,
                               ambientPressure: WorldGasSettings().ambientPressure, liquidVolume: 0)
        let target = gasMap.state(moles: moles).targetArea
        let vertex = map.baseVertexFills(regions)
        let smooth = map.mesh.triangles.map { $0.reduce(0.0) { $0 + vertex[$1] } / 3.0 }
        let direct = map.partition.triangleRegion.map { regions[$0] }
        for directShare in [0.0, 0.05, 0.1, 0.15, 0.2, 0.3, 0.5, 1.0] {
            let base = zip(smooth, direct).map { $0.0 + directShare * ($0.1 - $0.0) }
            func area(_ shift: Double) -> Double {
                rawTriangleArea(base.map { min(max($0 + shift, 0), 1) }, mesh: map.mesh)
            }
            var lo = -1.0, hi = 1.0
            XCTAssertLessThanOrEqual(area(lo), target)
            XCTAssertGreaterThanOrEqual(area(hi), target)
            for _ in 0..<60 {
                let mid = (lo + hi) * 0.5
                if area(mid) < target { lo = mid } else { hi = mid }
            }
            let shift = abs(area(lo) - target) < abs(area(hi) - target) ? lo : hi
            let final = base.map { min(max($0 + shift, 0), 1) }
            let relativeToSmooth = zip(final, smooth).map { abs($0.0 - $0.1) }.max() ?? 0
            let adjacentDifference = maxAdjacentTriangleFillDifference(final, mesh: map.mesh)
            print("Q82_SMOOTHING directShare=\(directShare) scalarDelta=\(shift) maxDeviationFromOriginal=\(relativeToSmooth) maxAdjacentTriangleDifference=\(adjacentDifference) areaResidual=\(abs(area(shift) - target) / target)")
        }
    }

    func testQ82TransportConductanceVersusTriangleWarningWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_CONDUCTANCE_SWEEP"] == "1",
              let assetsPath = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"] else {
            throw XCTSkip("Set P3LF_Q82_CONDUCTANCE_SWEEP=1 and P3LF_NECK_ASSETS")
        }
        let (asset, referenceMap) = try fixture(directory: URL(fileURLWithPath: assetsPath).appendingPathComponent("notes"),
                                                shape: "notes", timeScaledTransport: true)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        let gasMap = P3FillMap(response: registration.response, softness: 50,
                               ambientPressure: WorldGasSettings().ambientPressure, liquidVolume: 0)
        let initialMoles = gasMap.moles(atFill: 0.05)
        for slitScale in [1.0, 2.0, 4.0, 8.0] {
            var variant = referenceMap.variant
            variant.q82ReferenceSlitScale = slitScale
            let map = try P3LocalFillMap(partition: referenceMap.partition,
                                         setting: referenceMap.setting,
                                         parameters: referenceMap.parameters, variant: variant)
            var state = map.uniformState(fill: 0.05)
            for piece in 1...240 {
                let moles = initialMoles + (registration.standardMoles - initialMoles) * Double(piece) / 2400.0
                let target = gasMap.state(moles: moles).targetArea
                let outcome = map.allocate(state, P3LFSegment(targetArea: target, h: 1.0 / 240.0,
                                                                mode: .inflate(map.nozzle)))
                guard case let .success((next, _)) = outcome else {
                    return XCTFail("Q82 slit scale \(slitScale) failed at piece \(piece): \(outcome)")
                }
                state = next
                if piece == 120 || piece == 240 {
                    let triangles = map.materialTriangleFill(state.fill, target: target)
                    let direct = map.partition.triangleRegion.map { state.fill[$0] }
                    print("Q82_CONDUCTANCE slitScale=\(slitScale) piece=\(piece) delta=\(triangles.delta) fillMin=\(state.fill.min() ?? .nan) fillMax=\(state.fill.max() ?? .nan) directJump=\(maxAdjacentTriangleFillDifference(direct, mesh: map.mesh)) smoothedJump=\(maxAdjacentTriangleFillDifference(triangles.fills, mesh: map.mesh)) residual=\(triangles.residualRelative) regions=\(state.fill.map { String($0) }.joined(separator: ","))")
                }
            }
        }
    }

    func testQ82TriangleAreaLossByMaterialBoundaryWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_AREA_DECOMPOSITION"] == "1",
              let assetsPath = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"],
              let cyclePath = ProcessInfo.processInfo.environment["P3LF_Q82_CYCLE_LOG"] else {
            throw XCTSkip("Set P3LF_Q82_AREA_DECOMPOSITION=1, P3LF_NECK_ASSETS and P3LF_Q82_CYCLE_LOG")
        }
        let (_, map) = try fixture(directory: URL(fileURLWithPath: assetsPath).appendingPathComponent("notes"),
                                   shape: "notes", timeScaledTransport: true)
        let lines = try String(contentsOfFile: cyclePath, encoding: .utf8).split(separator: "\n")
        for second in [1, 2, 3, 4, 5] {
            guard let line = lines.first(where: { $0.hasPrefix("Q82_CYCLE phase=charge second=\(second) ") }) else { continue }
            let fields = line.split(separator: " ")
            let regions = try XCTUnwrap(fields.first { $0.hasPrefix("regionFills=") })
                .dropFirst("regionFills=".count).split(separator: ",").compactMap { Double($0) }
            XCTAssertEqual(regions.count, map.regionCount)
            let vertex = map.baseVertexFills(regions)
            var totalLoss = 0.0, mixedLoss = 0.0, sameLoss = 0.0
            var perRegion = [Double](repeating: 0.0, count: map.regionCount)
            var entries: [(Int, Double)] = []
            for (index, triangle) in map.mesh.triangles.enumerated() {
                let directFill = regions[map.partition.triangleRegion[index]]
                let smoothFill = triangle.reduce(0.0) { $0 + vertex[$1] } / 3.0
                func area(_ fill: Double) -> Double {
                    let a = map.mesh.rawPosition(triangle[0], fill: fill)
                    let b = map.mesh.rawPosition(triangle[1], fill: fill)
                    let c = map.mesh.rawPosition(triangle[2], fill: fill)
                    return 0.5 * Vec2.cross(b - a, c - a)
                }
                let difference = area(directFill) - area(smoothFill)
                totalLoss += difference
                perRegion[map.partition.triangleRegion[index]] += difference
                let labels = triangle.map { map.partition.labels[$0] }
                if labels[0] == labels[1] && labels[1] == labels[2] {
                    sameLoss += difference
                } else {
                    mixedLoss += difference
                }
                entries.append((index, difference))
            }
            let largest = entries.sorted { abs($0.1) > abs($1.1) }.prefix(8)
                .map { "\($0.0):\($0.1)" }.joined(separator: ",")
            let regional = perRegion.enumerated().sorted { abs($0.element) > abs($1.element) }.prefix(8)
                .map { "\($0.offset):\($0.element)" }.joined(separator: ",")
            print("Q82_AREA_DECOMPOSITION second=\(second) totalLoss=\(totalLoss) mixedLabelLoss=\(mixedLoss) sameLabelLoss=\(sameLoss) topTriangles=\(largest) topRegions=\(regional)")
        }
    }

    func testQ82OmegaWidthTradeoffWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_OMEGA_SWEEP"] == "1",
              let assetsPath = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"],
              let cyclePath = ProcessInfo.processInfo.environment["P3LF_Q82_CYCLE_LOG"] else {
            throw XCTSkip("Set P3LF_Q82_OMEGA_SWEEP=1, P3LF_NECK_ASSETS and P3LF_Q82_CYCLE_LOG")
        }
        let (asset, referenceMap) = try fixture(directory: URL(fileURLWithPath: assetsPath).appendingPathComponent("notes"),
                                                shape: "notes", timeScaledTransport: true)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        let gasMap = P3FillMap(response: registration.response, softness: 50,
                               ambientPressure: WorldGasSettings().ambientPressure, liquidVolume: 0)
        let lines = try String(contentsOfFile: cyclePath, encoding: .utf8).split(separator: "\n")
        for width in [0.5, 0.4, 0.3, 0.2, 0.1, 0.05] {
            var parameters = referenceMap.parameters
            parameters.omegaWidth = width
            let partition = try P3LFPartition.make(mesh: referenceMap.mesh, parameters: parameters)
            XCTAssertEqual(partition.labels, referenceMap.partition.labels)
            XCTAssertEqual(partition.triangleRegion, referenceMap.partition.triangleRegion)
            let map = try P3LocalFillMap(partition: partition, setting: referenceMap.setting,
                                         parameters: parameters, variant: referenceMap.variant)
            let originalSource = referenceMap.sourceWeights(referenceMap.nozzle)
            let candidateSource = map.sourceWeights(map.nozzle)
            let sourceDifference = zip(originalSource, candidateSource).map { abs($0.0 - $0.1) }.max() ?? 0
            print("Q82_OMEGA_SOURCE width=\(width) maxNozzleSourceDifference=\(sourceDifference) sourceWeights=\(candidateSource.map { String($0) }.joined(separator: ","))")
            for second in [1, 2, 3, 4, 5] {
                guard let line = lines.first(where: { $0.hasPrefix("Q82_CYCLE phase=charge second=\(second) ") }) else { continue }
                let fields = line.split(separator: " ")
                let regions = try XCTUnwrap(fields.first { $0.hasPrefix("regionFills=") })
                    .dropFirst("regionFills=".count).split(separator: ",").compactMap { Double($0) }
                XCTAssertEqual(regions.count, map.regionCount)
                let moles = try XCTUnwrap(Double(try XCTUnwrap(fields.first { $0.hasPrefix("moles=") })
                    .dropFirst("moles=".count)))
                // The original region allocation and its single-chamber target are fixed. This isolates the material
                // partition-of-unity width from a new gas or transport solve.
                let target = gasMap.state(moles: moles).targetArea
                let triangles = map.materialTriangleFill(regions, target: target)
                print("Q82_OMEGA width=\(width) second=\(second) delta=\(triangles.delta) adjacentFillJump=\(maxAdjacentTriangleFillDifference(triangles.fills, mesh: map.mesh)) residual=\(triangles.residualRelative)")
            }
        }
    }

    func testQ82NarrowOmegaPhysicalHalfSecondWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["P3LF_Q82_OMEGA_PHYSICAL"] == "1",
              let assetsPath = ProcessInfo.processInfo.environment["P3LF_NECK_ASSETS"] else {
            throw XCTSkip("Set P3LF_Q82_OMEGA_PHYSICAL=1 and P3LF_NECK_ASSETS")
        }
        let folder = URL(fileURLWithPath: assetsPath).appendingPathComponent("notes")
        let (asset, baselineMap) = try fixture(directory: folder, shape: "notes", timeScaledTransport: true)
        let materialOnly = ProcessInfo.processInfo.environment["P3LF_Q82_MATERIAL_ONLY"] == "1"
        let (_, narrowMap) = try fixture(directory: folder, shape: "notes", timeScaledTransport: true,
                                         omegaWidth: materialOnly ? nil : 0.2,
                                         materialOmegaWidth: materialOnly ? 0.2 : nil)
        XCTAssertEqual(baselineMap.partition.labels, narrowMap.partition.labels)
        XCTAssertEqual(baselineMap.partition.triangleRegion, narrowMap.partition.triangleRegion)
        let registration = try WorldGasRegistration.make(file: JSONDecoder().decode(GasMeshFile.self,
            from: JSONEncoder().encode(asset)))
        func makeWorld(map: P3LocalFillMap) throws -> World {
            var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
            let geometry = try XCTUnwrap(kernel.reference.inflationReferenceGeometry)
            let positions = geometry.positions(at: 0.05)
            kernel.setFill(0.05)
            kernel.updateActiveInflationReference(mode: .sharedGeometry)
            kernel.state.positions = positions
            kernel.state.previousPositions = positions
            var configuration = WorldConfiguration()
            configuration.diagnostics = .none
            configuration.diagnostics.ledger = true
            var world = try World(bodies: [kernel], configuration: configuration)
            var gasSettings = WorldGasSettings()
            gasSettings.majorChangeTransitionDuration = 10.0
            gasSettings.overInflationRecoverySlider = 0
            world.setGasSettings(gasSettings)
            world.registerGas(body: 0, registration: registration, tied: true, molePath: true)
            try world.enableLocalFill(map, body: 0)
            world.gasRamp(body: 0, to: .standard)
            return world
        }
        var baseline = try makeWorld(map: baselineMap)
        var narrow = try makeWorld(map: narrowMap)
        let handle: FileHandle? = {
            guard let path = ProcessInfo.processInfo.environment["P3LF_Q82_OMEGA_PHYSICAL_LOG"],
                  FileManager.default.createFile(atPath: path, contents: Data()) else { return nil }
            return try? FileHandle(forWritingTo: URL(fileURLWithPath: path))
        }()
        defer { try? handle?.close() }
        func record(_ line: String) {
            print(line)
            handle?.write(Data((line + "\n").utf8))
            handle?.synchronizeFile()
        }
        var cumulativeInput = [0.0, 0.0], cumulativeDissipation = [0.0, 0.0]
        record("Q82_OMEGA_PHYSICAL_BEGIN shape=notes widths=0.5,0.2 materialOnly=\(materialOnly) pieces=120 h=0.004166666666666667")
        for piece in 1...120 {
            guard case .committed(let referencePiece) = baseline.advanceSegment(h: 1.0 / 240.0, gravity: .zero,
                                                                                  splitDepth: 0),
                  case .committed(let candidatePiece) = narrow.advanceSegment(h: 1.0 / 240.0, gravity: .zero,
                                                                               splitDepth: 0) else {
                record("Q82_OMEGA_PHYSICAL_FAILED piece=\(piece)")
                return XCTFail("Q82 omega physical candidate or reference failed at piece \(piece)")
            }
            cumulativeInput[0] += referencePiece.ledgerInput
            cumulativeInput[1] += candidatePiece.ledgerInput
            cumulativeDissipation[0] += referencePiece.ledgerDissipation
            cumulativeDissipation[1] += candidatePiece.ledgerDissipation
            if piece % 30 == 0 {
                let worlds = [baseline, narrow]
                var offsets: [Double] = []
                var jumps: [Double] = []
                for (index, world) in worlds.enumerated() {
                    let map = index == 0 ? baselineMap : narrowMap
                    let fills = try XCTUnwrap(world.localFills[0]).state.fill
                    let moles = try XCTUnwrap(world.gas.cell(0)).moles
                    let target = try XCTUnwrap(world.gas.cell(0)).map.state(moles: moles).targetArea
                    let triangles = map.materialTriangleFill(fills, target: target)
                    XCTAssertTrue(triangles.bracketOK && triangles.residualRelative <= 1e-12)
                    offsets.append(triangles.delta)
                    jumps.append(maxAdjacentTriangleFillDifference(triangles.fills, mesh: map.mesh))
                }
                let referencePositions = baseline.bodies[0].kernel.state.positions
                let candidatePositions = narrow.bodies[0].kernel.state.positions
                let boundaryDifference = (0..<baselineMap.mesh.boundaryCount)
                    .map { (referencePositions[$0] - candidatePositions[$0]).length }.max() ?? 0
                record("Q82_OMEGA_PHYSICAL piece=\(piece) baselineDelta=\(offsets[0]) narrowDelta=\(offsets[1]) baselineJump=\(jumps[0]) narrowJump=\(jumps[1]) maxBoundaryDifference=\(boundaryDifference) baselineInput=\(cumulativeInput[0]) narrowInput=\(cumulativeInput[1]) baselineDissipation=\(cumulativeDissipation[0]) narrowDissipation=\(cumulativeDissipation[1])")
            }
        }
        record("Q82_OMEGA_PHYSICAL_END committedPieces=120")
    }

    func testRegionalFailureRollsBackWholeWorldSegment() throws {
        let (asset, map) = try fixture()
        var world = try world(asset: asset)
        try world.enableLocalFill(map, body: 0)
        world.localFills[0]!.state.fill = [] // Fault injection: allocator must reject this input before the physical trial commits.
        let before = world.bodies[0].kernel.state
        let beforeMoles = world.gas.cell(0)!.moles
        world.gasInflateOnce(body: 0)
        guard case .failed(let record) = world.advanceSegment(h: 1.0 / 240.0, gravity: .zero, splitDepth: 0) else {
            return XCTFail("invalid Q82 state unexpectedly committed")
        }
        XCTAssertEqual(record.reason, .localFillFailed)
        XCTAssertEqual(world.bodies[0].kernel.state.positions, before.positions)
        XCTAssertEqual(world.bodies[0].kernel.state.velocities, before.velocities)
        XCTAssertEqual(world.bodies[0].kernel.state.previousPositions, before.previousPositions)
        XCTAssertEqual(world.gas.cell(0)!.moles, beforeMoles)
        XCTAssertEqual(world.time, 0)
    }
}
