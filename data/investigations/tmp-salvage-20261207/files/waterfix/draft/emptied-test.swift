
    /// Every family on the App's World and water route: fill, full deflate, then water into the emptied body. The
    /// water holds its own volume: the puff takes effect, the pure-water body settles under gravity, a second water
    /// puff and an air puff are taken, and a full deflate empties it again. No command or frame may be refused.
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func waterIntoAnEmptiedBodyHoldsTheWater(family: String) throws {
        let (p, id) = try Self.grabRouteWorld(family)
        var frames = 0, pureWaterFrames = 0
        func step(_ commands: [WorldCommand] = [], _ phase: String) throws {
            do { try p.step(commands) }
            catch {
                let crossings = p.world.body(of: id).map(Self.outlineCrossings) ?? []
                throw FrameRefused(description: "\(family) \(phase) frame \(frames): \(error) in phase \(p.world.lastRefusal?.phase ?? "-"); outline crossings \(crossings)")
            }
            frames += 1
            let gas = try p.gas(id)
            if gas.totalLiquidVolume > 0 && gas.totalMoles == 0 { pureWaterFrames += 1 }
        }
        func waterPuff(_ phase: String) throws {
            try p.world.validateSharedWaterInput(balloonID: id)
            try step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)], phase)
            for _ in 0..<59 { try step([], phase) }
        }
        func deflate(_ phase: String) throws {
            try step([.inflate(id: id, mode: .toEmpty, cursor: nil)], phase)
            for _ in 0..<239 { try step([], phase) }
            let gas = try p.gas(id)
            #expect(gas.totalLiquidVolume < gas.standardVolume * 1e-3, "\(family) \(phase): water left \(gas.totalLiquidVolume)")
            #expect(gas.totalMoles < gas.standardMoles * 1e-3, "\(family) \(phase): gas left \(gas.totalMoles)")
        }
        for k in 0..<3 { try waterPuff("fill \(k)") }
        try deflate("first deflate")
        let puff = p.world.settings.singleInflateVolume
        try waterPuff("water into the emptied body")
        for _ in 0..<60 { try step([], "water into the emptied body") }
        let first = try p.gas(id)
        #expect(abs(first.totalLiquidVolume - puff) <= puff * 0.05, "\(family): the water puff into the emptied body took \(first.totalLiquidVolume) of \(puff)")
        #expect(first.totalMoles == 0, "\(family): gas appeared in the pure-water body")
        try waterPuff("second water puff")
        for _ in 0..<180 { try step([], "pure-water settle") }
        let water = try p.gas(id).totalLiquidVolume
        #expect(abs(water - 2 * puff) <= puff * 0.1, "\(family): two water puffs hold \(water) of \(2 * puff)")
        try step([.setNextGas(species: .air), .inflate(id: id, mode: .once, cursor: nil)], "air into the pure-water body")
        for _ in 0..<119 { try step([], "air into the pure-water body") }
        #expect(try p.gas(id).totalMoles > 0, "\(family): the air puff into the pure-water body took no gas")
        try deflate("second deflate")
        print("[waterfix] emptied \(family): first puff \(first.totalLiquidVolume) m^3 of \(puff), two puffs \(water) m^3, pure-water frames \(pureWaterFrames) of \(frames)")
    }
