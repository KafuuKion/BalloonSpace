
    /// Every family on the App's World with the App's visible liquid surfaces: a body holding water that has come to
    /// rest falls asleep, stays on the normal layer, and keeps a level surface while asleep. Same two routes as
    /// `waterBalloonsComeToRestOnTheFloor` (switched on here if off: `substepStaticFriction` 1,
    /// `crushRetreatNeedsWindowHold` 1, `liquidSurfaceSleepsSettled`; `liquidSurfacesEnabled` on as in the App).
    /// Before: the only-water body (two puffs, about a quarter of its standard area, area deficit about 0.75 against
    /// the crush threshold 0.45) crossed the crush dwell with no window near it, retreated to another layer, was
    /// released at once and started over, a layer change about every 4 s and never asleep; and while the liquid
    /// surfaces are on no body with liquid could sleep at all. Measured with the options (thread R, settle traces,
    /// `substepStaticFrictionPatch` on): only water asleep 271-308 frames after the last puff, water and gas
    /// 325-475 (Donut, still rolling with a decaying amplitude, later); the frozen surface is within 10 um of level.
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func waterBalloonsFallAsleepOnTheFloor(family: String) throws {
        let saved = (PhysicsWorld.substepStaticFriction, PhysicsWorld.crushRetreatNeedsWindowHold,
                     PhysicsWorld.liquidSurfacesEnabled, PhysicsWorld.liquidSurfaceSleepsSettled)
        if saved.0 == 0 { PhysicsWorld.substepStaticFriction = 1 }
        if saved.1 == 0 { PhysicsWorld.crushRetreatNeedsWindowHold = 1 }
        PhysicsWorld.liquidSurfacesEnabled = true
        PhysicsWorld.liquidSurfaceSleepsSettled = true
        defer {
            PhysicsWorld.substepStaticFriction = saved.0; PhysicsWorld.crushRetreatNeedsWindowHold = saved.1
            PhysicsWorld.liquidSurfacesEnabled = saved.2; PhysicsWorld.liquidSurfaceSleepsSettled = saved.3
        }
        /// Largest surface edge offset from level over the chambers (tilt x half width, plus the wave), m.
        func surfaceOffset(_ s: BalloonSnapshot) -> Double {
            (s.liquidSurfaces ?? []).map { l in
                abs(sin(atan2(Double(l.normal.x), Double(l.normal.y)))) * 0.5 * Double(l.waveLength) + abs(Double(l.waveAmplitude))
            }.max() ?? 0
        }
        for onlyWater in [false, true] {
            let label = "\(family) \(onlyWater ? "only water" : "water and gas")"
            let (p, id) = try Self.grabRouteWorld(family)
            func waterPuff() throws {
                try p.world.validateSharedWaterInput(balloonID: id)
                try p.step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)])
                for _ in 0..<59 { try p.step() }
            }
            for _ in 0..<3 { try waterPuff() }
            if onlyWater {
                try p.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
                for _ in 0..<239 { try p.step() }
                for _ in 0..<2 { try waterPuff() }
                #expect(try p.gas(id).totalMoles == 0, "\(label): not a pure-water body")
            }
            #expect(try p.gas(id).totalLiquidVolume > 0)
            var asleepAt: Int? = nil, asleep: BalloonSnapshot? = nil, layers = Set<String>()
            for k in 0..<1200 {
                let s = try #require(try p.step().balloons.first { $0.id == id })
                layers.insert("\(s.layer)")
                if s.isAsleep { asleepAt = k; asleep = s; break }
            }
            #expect(layers == ["normal"], "\(label): left the normal layer with no window near it: \(layers.sorted())")
            let first = try #require(asleep, "\(label): not asleep 1200 frames after the puffs")
            #expect(surfaceOffset(first) <= PhysicsWorld.sleepMaxSpeed / 60,
                    "\(label): fell asleep with its surface \(surfaceOffset(first) * 1000) mm off level")
            for _ in 0..<60 {
                let s = try #require(try p.step().balloons.first { $0.id == id })
                #expect(s.isAsleep && s.vertices == first.vertices && s.liquidSurfaces == first.liquidSurfaces,
                        "\(label): moved or woke while asleep")
                if !(s.isAsleep && s.vertices == first.vertices) { break }
            }
            print("[watersleep] \(label): asleep \(asleepAt ?? -1) frames after the puffs, surface \(surfaceOffset(first) * 1e6) um off level")
        }
    }
