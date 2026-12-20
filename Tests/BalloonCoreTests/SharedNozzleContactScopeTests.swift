import Testing
@testable import BalloonCore

/// C20：共享气嘴只豁免绑定成员对，第三球和解除后的成员继续有真实接触。
@Suite(.serialized) struct SharedNozzleContactScopeTests {
    private func roundWithNozzle() -> SoftBalloon {
        let g = ShapeBuilders.roundWithNozzle(bodyVertexCount: 60, radius: 0.1524)
        let body = Region(name: "body", kind: .chamber, vertexIDs: g.bodyIDs,
                          standardArea: PolygonMath.signedArea(of: g.points, indices: g.bodyIDs),
                          lambdaStd: BalloonCalibration.lambdaStd)
        let nozzle = Region(name: "nozzle", kind: .throat, vertexIDs: g.nozzleIDs,
                            standardArea: PolygonMath.signedArea(of: g.points, indices: g.nozzleIDs), lambdaStd: 1.15)
        return SoftBalloon(positions: g.points, regions: [body, nozzle], nozzle: NozzleDescriptor(
            regionIndex: 1, chamberIndex: 0, knotA: g.knotA, knotB: g.knotB, lipA: g.lipA, lipB: g.lipB))
    }

    private func neighborhood(_ b: SoftBalloon) -> Set<Int> {
        guard let nz = b.nozzle else { return [] }
        var result = Set<Int>()
        for seed in [nz.knotA, nz.knotB, nz.lipA, nz.lipB] {
            result.insert(seed)
            var f = seed, p = seed
            for _ in 0..<2 {
                f = b.nextVertex[f]; p = b.prevVertex[p]
                result.insert(f); result.insert(p)
            }
        }
        return result
    }

    private func scope(_ bodies: [SoftBalloon], groups: [Int]) -> SharedNozzleContactExclusions {
        SharedNozzleContactExclusions(groupIDs: groups, vertices: bodies.map(neighborhood))
    }

    private func touchesNozzle(_ c: ContactCandidate, bodies: [SoftBalloon], masks: [Set<Int>]) -> Bool {
        masks[c.vertexBalloon].contains(c.vertex) || c.edges.contains {
            masks[c.edgeBalloon].contains($0) || masks[c.edgeBalloon].contains(bodies[c.edgeBalloon].nextVertex[$0])
        }
    }

    @Test func membersExcludeNozzleButKeepBodyContacts() {
        let bodies = [roundWithNozzle(), roundWithNozzle()]
        let ex = scope(bodies, groups: [0, 0])
        var solver = ContactSolver()
        solver.selfCollision = false
        let baseline = solver.buildCandidates(balloons: bodies, layers: [.normal, .normal], frameDt: 1.0 / 60)
        #expect(baseline.contains { touchesNozzle($0, bodies: bodies, masks: ex.vertices) })
        let members = solver.buildCandidates(balloons: bodies, layers: [.normal, .normal],
                                             sharedNozzleExclusions: ex, frameDt: 1.0 / 60)
        #expect(!members.isEmpty, "共享气嘴不能关闭成员球身接触")
        #expect(!members.contains { touchesNozzle($0, bodies: bodies, masks: ex.vertices) })
    }

    @Test func thirdBalloonContactsNozzlesFromBothSidesAndIsPushed() throws {
        for side in [-1.0, 1.0] {
            let a = roundWithNozzle(), b = roundWithNozzle()
            let nz = a.nozzle!
            let y = (a.positions[nz.knotA].y + a.positions[nz.knotB].y) / 2
            let pts = ShapeBuilders.circle(vertexCount: 64, radius: 0.03, center: Vector2(x: side * 0.035, y: y))
            let region = Region(name: "body", kind: .chamber, vertexIDs: Array(pts.indices),
                                standardArea: PolygonMath.signedArea(pts), lambdaStd: BalloonCalibration.lambdaStd)
            let third = SoftBalloon(positions: pts, regions: [region])
            let bodies = [a, b, third]
            for (idx, body) in bodies.enumerated() {
                try body.beginExplicitRebuild(reason: "test_shared_nozzle_third_\(idx)")
            }
            let ex = scope(bodies, groups: [0, 0, -1])
            var solver = ContactSolver()
            solver.selfCollision = false
            let candidates = solver.buildCandidates(balloons: bodies, layers: [.normal, .normal, .normal],
                                                    sharedNozzleExclusions: ex, frameDt: 1.0 / 60)
            let local = candidates.compactMap { c -> ContactCandidate? in
                guard c.vertexBalloon == 2 || c.edgeBalloon == 2 else { return nil }
                if ex.vertices[c.vertexBalloon].contains(c.vertex) { return c }
                let nozzleEdges = c.edges.filter {
                    ex.vertices[c.edgeBalloon].contains($0)
                        || ex.vertices[c.edgeBalloon].contains(bodies[c.edgeBalloon].nextVertex[$0])
                }
                guard !nozzleEdges.isEmpty else { return nil }
                return ContactCandidate(vertexBalloon: c.vertexBalloon, vertex: c.vertex,
                                        edgeBalloon: c.edgeBalloon, edges: nozzleEdges)
            }
            for member in 0..<2 {
                #expect(local.contains { $0.vertexBalloon == member && $0.edgeBalloon == 2 }, "成员嘴顶点应看见第三球")
                #expect(local.contains { $0.vertexBalloon == 2 && $0.edgeBalloon == member }, "第三球应看见成员嘴边")
            }
            let before = third.positions
            solver.project(local, balloons: bodies, friction: 0, dt: 1.0 / 240)
            #expect((zip(before, third.positions).map { $0.0.distance(to: $0.1) }.max() ?? 0) > 1e-9)
            #expect(!solver.balloonContactNormals[2].isEmpty, "候选必须产生实际接触修正")
            // 旧全局掩码在知道对方成员前删除源顶点，并对所有球删除目标嘴边。
            let oldGlobal = local.filter { c in
                !ex.vertices[c.vertexBalloon].contains(c.vertex) && c.edges.contains {
                    !ex.vertices[c.edgeBalloon].contains($0)
                        && !ex.vertices[c.edgeBalloon].contains(bodies[c.edgeBalloon].nextVertex[$0])
                }
            }
            #expect(oldGlobal.isEmpty, "此夹具必须能识别旧全局掩码漏掉第三球的缺陷")
        }
    }

    @Test func differentSharedGroupsStillContactAtNozzles() {
        let bodies = (0..<4).map { _ in roundWithNozzle() }
        let ex = scope(bodies, groups: [0, 0, 1, 1])
        var solver = ContactSolver()
        solver.selfCollision = false
        let candidates = solver.buildCandidates(balloons: bodies, layers: Array(repeating: .normal, count: 4),
                                                sharedNozzleExclusions: ex, frameDt: 1.0 / 60)
        #expect(candidates.contains {
            ex.groupIDs[$0.vertexBalloon] != ex.groupIDs[$0.edgeBalloon]
                && touchesNozzle($0, bodies: bodies, masks: ex.vertices)
        })
        #expect(!candidates.contains {
            ex.groupIDs[$0.vertexBalloon] == ex.groupIDs[$0.edgeBalloon]
                && touchesNozzle($0, bodies: bodies, masks: ex.vertices)
        })
    }

    @Test func sharedNozzleMaskDoesNotChangeSelfCandidates() {
        let bodies = [roundWithNozzle()]
        var solver = ContactSolver()
        let baseline = solver.buildCandidates(balloons: bodies, layers: [.normal], frameDt: 1.0 / 60)
        let scoped = solver.buildCandidates(balloons: bodies, layers: [.normal],
                                            sharedNozzleExclusions: scope(bodies, groups: [0]), frameDt: 1.0 / 60)
        #expect(scoped == baseline)
    }

    @Test func layerDeepPairAndL3ExclusionsStillTakePrecedence() {
        let bodies = [roundWithNozzle(), roundWithNozzle()]
        let ex = scope(bodies, groups: [0, -1])
        var solver = ContactSolver()
        solver.selfCollision = false
        let layerFiltered = solver.buildCandidates(balloons: bodies, layers: [.normal, .front],
                                                   sharedNozzleExclusions: ex, frameDt: 1.0 / 60)
        #expect(layerFiltered.isEmpty)
        let pairFiltered = solver.buildCandidates(balloons: bodies, layers: [.normal, .normal], excluded: { _, _ in true },
                                                  sharedNozzleExclusions: ex, frameDt: 1.0 / 60)
        #expect(pairFiltered.isEmpty)
        let skipFiltered = solver.buildCandidates(balloons: bodies, layers: [.normal, .normal],
                                                  sharedNozzleExclusions: ex, skipLayers: [.normal], frameDt: 1.0 / 60)
        #expect(skipFiltered.isEmpty)
    }

    @Test func worldBindingScopeRefreshesAfterDisconnectWithoutAddingRopes() throws {
        let world = PhysicsWorld(settings: PhysicsSettings(), rng: RandomSource(seed: 20))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1,
            frame: BoardRect(x: 0, y: 0, width: 4, height: 3))])
        var initial = try world.step(realElapsed: 1.0 / 60, obstacles: obstacles,
                                     commands: [.addBalloon(shape: .round, color: .ice, count: 3)])
        while world.hasPendingBirths {
            initial = try world.step(realElapsed: 1.0 / 60, obstacles: obstacles, commands: [])
        }
        #expect(initial.balloons.count == 3)
        let ids = world.allIDs
        let bound = try world.step(realElapsed: 1.0 / 60, obstacles: obstacles,
                                   commands: [.bindForever(ids: Array(ids.prefix(2)))])
        let ex = try #require(world.sharedNozzleContactExclusions)
        #expect(ex.groupIDs == [0, 0, -1])
        #expect(ex.vertices[2].isEmpty)
        #expect(bound.sharedNozzleNodes.count == 1)
        #expect(world.rubberBandCount == 0)
        // Use standalone bodies at identical geometry so live world provenance stays untouched.
        let bodies = (0..<3).map { _ in roundWithNozzle() }
        var solver = ContactSolver()
        solver.selfCollision = false
        let connected = solver.buildCandidates(balloons: bodies, layers: [.normal, .normal, .normal],
                                               sharedNozzleExclusions: ex, frameDt: 1.0 / 60)
        #expect(!connected.contains {
            $0.vertexBalloon < 2 && $0.edgeBalloon < 2 && touchesNozzle($0, bodies: bodies, masks: ex.vertices)
        })
        let disconnected = try world.step(realElapsed: 1.0 / 60, obstacles: obstacles,
                                          commands: [.disconnect(ids: [ids[0]], kinds: .sharedNozzle)])
        #expect(disconnected.sharedNozzleNodes.count == 0)
        #expect(world.sharedNozzleContactExclusions == nil)
        #expect(world.rubberBandCount == 0)
        let restored = solver.buildCandidates(balloons: bodies, layers: [.normal, .normal, .normal],
                                              sharedNozzleExclusions: world.sharedNozzleContactExclusions, frameDt: 1.0 / 60)
        #expect(restored.contains {
            $0.vertexBalloon < 2 && $0.edgeBalloon < 2 && touchesNozzle($0, bodies: bodies, masks: ex.vertices)
        }, "解除后气嘴候选必须恢复")
    }
}
