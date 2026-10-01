import BalloonCore

/// Product snapshot values derived only from committed World state. They do not depend on segment diagnostics.
struct WorldProductBodyReading: Equatable {
    let contactNormals: [ContactNormalSnapshot]
    let isGrabbed: Bool
    let isPinned: Bool
    let areaResidual: Double
    let massCentroid: Vec2
}

/// Committed endpoints of G connections. The rope beads are visual state outside the physical World.
struct WorldProductBandReading: Equatable {
    let id: Int
    let sourceBody: Int
    let targetBody: Int?
    let windowIndex: Int?
    let stableWindowID: Int?
    let source: Vec2
    let target: Vec2
    let restLength: Double
    let isActive: Bool
    var windowEdgeAnchor: WindowEdgeAnchor? = nil
}

struct WorldProductNozzleNodeReading: Equatable {
    let members: [Int]
    let position: Vec2?
}

extension World {
    func productConnectionReadings() -> (bands: [WorldProductBandReading], nodes: [WorldProductNozzleNodeReading]) {
        let positions = bodies.map { $0.kernel.state.positions }
        let bands = connections.bands.map { band -> WorldProductBandReading in
            let source = nozzlePosition(band.source, positions: positions)
            switch band.endpoint {
            case .body(let anchor):
                return WorldProductBandReading(id: band.id, sourceBody: band.source.body, targetBody: anchor.body,
                                               windowIndex: nil, stableWindowID: nil, source: source,
                                               target: nozzlePosition(anchor, positions: positions),
                                               restLength: band.restLength, isActive: band.isActive)
            case .window(let index, let offset):
                let present = configuration.windows.indices.contains(index)
                let target = present ? windowBandPoint(index: index, localOffset: offset, at: obstacleTime, anchor: band.windowEdgeAnchor)
                    : (band.lastVisibleEndpoint ?? source)
                return WorldProductBandReading(id: band.id, sourceBody: band.source.body, targetBody: nil,
                                               windowIndex: present ? index : nil,
                                               stableWindowID: band.stableWindowID,
                                               source: source, target: target, restLength: band.restLength,
                                               isActive: present && band.isActive,
                                               windowEdgeAnchor: band.windowEdgeAnchor.map {
                                                   WindowEdgeAnchor(edge: WindowEdge(rawValue: $0.edge.rawValue)!, t: $0.t)
                                               })
            }
        }
        let groups = Dictionary(grouping: sharedNozzleGroup.indices.compactMap { body -> (Int, Int)? in
            sharedNozzleGroup[body].map { ($0, body) }
        }, by: { $0.0 })
        let nodes = groups.keys.sorted().compactMap { group -> WorldProductNozzleNodeReading? in
            let members = groups[group]!.map(\.1).sorted()
            guard members.count > 1 else { return nil }
            var weighted = Vec2.zero
            var mass = 0.0
            for body in members {
                let state = bodies[body].kernel.state
                guard let knot = bodies[body].kernel.reference.neck?.knotPairs.first else { continue }
                for vertex in [knot.first, knot.second] where state.inverseMasses[vertex] > 0 {
                    let amount = 1.0 / state.inverseMasses[vertex]
                    weighted += state.positions[vertex] * amount
                    mass += amount
                }
            }
            return WorldProductNozzleNodeReading(members: members,
                                                 position: mass > 0 ? weighted / mass : nil)
        }
        return (bands, nodes)
    }

    /// Read the committed state without enabling `WorldDiagnostics.segmentState` or changing solver inputs.
    /// A window or display wall normal is the negative gradient of its admitted barrier energy on a boundary vertex.
    /// If several barriers act on one vertex, choose the largest gradient magnitude, then a window's smaller stable ID.
    /// Display walls have no window ID and lose an exact tie to a window, matching the renderer's snapshot contract.
    func productBodyReadings(windowIDs: [Int]) -> [WorldProductBodyReading] {
        precondition(windowIDs.count == configuration.windows.count)
        let hasAdmittedWindow = bodies.indices.contains { body in
            windowIDs.indices.contains { pairAdmitted[body][quadratures.count + $0] }
        }
        let hasAdmittedWall = bodies.indices.contains { body in
            wallPlanes[body].indices.contains { wallPairState(body: body, wall: $0) == .admitted }
        }
        let external = hasAdmittedWindow ? committedExternal : []
        let layout = hasAdmittedWindow || hasAdmittedWall
            ? makeLayout(bodyIndices: Array(bodies.indices), external: external) : nil
        let positions = layout.map {
            islandPositions(layout: $0, bodyPositions: bodies.map { $0.kernel.state.positions }, external: external)
        } ?? []
        return bodies.indices.map { body in
            let state = bodies[body].kernel.state
            var selected: [Int: (magnitudeSquared: Double, id: Int, normal: Vec2, windowID: Int?)] = [:]
            if let layout {
                for windowIndex in windowIDs.indices {
                    let externalIndex = quadratures.count + windowIndex
                    guard pairAdmitted[body][externalIndex] else { continue }
                    let contribution = externalContact(layout: layout, positions: positions, body: body,
                                                       obstacle: externalIndex, external: external)
                    for vertex in bodies[body].boundaryVertices {
                        let dof = layout.bodyDOFMaps[body][vertex]
                        guard dof >= 0 else { continue }
                        let gradient = Vec2(x: contribution.gradient[dof], y: contribution.gradient[dof + 1])
                        let magnitudeSquared = gradient.lengthSquared
                        guard magnitudeSquared.isFinite, magnitudeSquared > 0 else { continue }
                        let id = windowIDs[windowIndex]
                        if let previous = selected[vertex], previous.magnitudeSquared > magnitudeSquared
                            || (previous.magnitudeSquared == magnitudeSquared && previous.id < id) { continue }
                        selected[vertex] = (magnitudeSquared, id,
                                            gradient * (-1.0 / magnitudeSquared.squareRoot()), id)
                    }
                }
                for wall in wallPlanes[body].indices where wallPairState(body: body, wall: wall) == .admitted {
                    let contribution = halfPlaneContact(layout: layout, positions: positions, body: body,
                                                        plane: wallPlanes[body][wall])
                    for vertex in bodies[body].boundaryVertices {
                        let dof = layout.bodyDOFMaps[body][vertex]
                        guard dof >= 0 else { continue }
                        let gradient = Vec2(x: contribution.gradient[dof, default: 0],
                                            y: contribution.gradient[dof + 1, default: 0])
                        let magnitudeSquared = gradient.lengthSquared
                        guard magnitudeSquared.isFinite, magnitudeSquared > 0 else { continue }
                        if let previous = selected[vertex], previous.magnitudeSquared >= magnitudeSquared { continue }
                        selected[vertex] = (magnitudeSquared, Int.max,
                                            gradient * (-1.0 / magnitudeSquared.squareRoot()), nil)
                    }
                }
            }
            let normals = selected.keys.sorted().map { vertex in
                let value = selected[vertex]!
                return ContactNormalSnapshot(vertex: vertex,
                                             normal: SIMD2(Float(value.normal.x), Float(value.normal.y)),
                                             windowID: value.windowID)
            }
            var mass = 0.0
            var weighted = Vec2.zero
            for vertex in state.positions.indices where state.inverseMasses[vertex] > 0 {
                let amount = 1.0 / state.inverseMasses[vertex]
                mass += amount
                weighted += state.positions[vertex] * amount
            }
            let centroid = mass > 0 ? weighted / mass : .zero
            let grabbed = bodies[body].kernel.grab != nil
                || HandKind.allCases.contains { hands.anchors[$0.rawValue][body] != nil }
            return WorldProductBodyReading(
                contactNormals: normals, isGrabbed: grabbed, isPinned: hands.pinned[body],
                areaResidual: Geometry.netArea(positions: state.positions, rings: bodies[body].kernel.reference.rings)
                    - bodies[body].kernel.areaGoal,
                massCentroid: centroid
            )
        }
    }

    /// The readings `prepareRetreatFrame` would compute from the current committed state. Read-only.
    func productRetreatReadings() -> [P3RetreatReadings] {
        let external = committedExternal
        let layout = makeLayout(bodyIndices: Array(bodies.indices), external: external)
        let positions = islandPositions(layout: layout, bodyPositions: bodies.map { $0.kernel.state.positions },
                                        external: external)
        return bodies.indices.map { retreatReadings(body: $0, layout: layout, positions: positions, external: external) }
    }
}
