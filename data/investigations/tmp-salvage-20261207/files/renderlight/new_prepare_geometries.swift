    /// `prepareGeometry` for every balloon `draw` will draw, in balloon order (nil where `draw`
    /// skips the balloon). With `parallelGeometryPreparation` and distinct balloon ids, every
    /// balloon begins (in order), the jobs run concurrently (the calling thread is one of the
    /// workers), then every balloon finishes (in order). That leaves the renderer state and the
    /// results as consecutive `prepareGeometry` calls do: a balloon reads and writes only its
    /// own cache and contour entries, the clock advances once per balloon in the same order,
    /// and a purge between a begin and its finish only drops an entry the finish stores again.
    func prepareGeometries(_ balloons: [BalloonSnapshot], windows: [WindowObstacle]) -> [PreparedGeometry?] {
        var drawn: [(index: Int, asset: BalloonMeshAsset, mesh: BalloonRenderMesh)] = []
        drawn.reserveCapacity(balloons.count)
        for (index, b) in balloons.enumerated() {
            guard b.selectedHoleRenderPayload == nil,
                  let resources = shapes[b.shape.rawValue], let asset = assets[b.shape.rawValue],
                  b.vertices.count == asset.vertexCount else { continue }
            drawn.append((index, asset, resources.mesh))
        }
        var prepared = [PreparedGeometry?](repeating: nil, count: balloons.count)
        guard Self.parallelGeometryPreparation, drawn.count >= 2,
              Set(drawn.map { balloons[$0.index].id }).count == drawn.count else {
            for d in drawn {
                prepared[d.index] = prepareGeometry(snapshot: balloons[d.index], asset: d.asset, mesh: d.mesh, windows: windows)
            }
            return prepared
        }
        let starts = drawn.map { beginGeometry(snapshot: balloons[$0.index], asset: $0.asset, mesh: $0.mesh, windows: windows) }
        var jobs: [(slot: Int, job: GeometryJob)] = []
        for (slot, start) in starts.enumerated() {
            if case .compute(let job) = start { jobs.append((slot, job)) }
        }
        var results = [GeometryResult?](repeating: nil, count: starts.count)
        results.withUnsafeMutableBufferPointer { out in
            DispatchQueue.concurrentPerform(iterations: jobs.count) { k in
                out[jobs[k].slot] = jobs[k].job.run()
            }
        }
        for (slot, start) in starts.enumerated() {
            switch start {
            case .ready(let geometry): prepared[drawn[slot].index] = geometry
            case .compute(let job): prepared[drawn[slot].index] = finishGeometry(job, results[slot]!)
            }
        }
        return prepared
    }
