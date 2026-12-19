import Foundation
import Testing
@testable import BalloonCore

@Suite(.serialized) struct FillProgressionTests {
    private struct SavedBody: Decodable {
        struct Auxiliary: Decodable {
            struct LocalFill: Decodable {
                let delay: [Double]?
                let lag: [Double]?
            }
            let localFill: LocalFill?
        }
        let auxiliary: Auxiliary?
    }

    private func savedFill(of body: SoftBalloon) throws -> SavedBody.Auxiliary.LocalFill? {
        let checkpoint = try body.captureOwnedCheckpointBody(frame: 0)
        return try JSONDecoder().decode(SavedBody.self, from: checkpoint).auxiliary?.localFill
    }

    @Test func defaultPressureModelRecordsOnlyTheSelectedCursorInlet() throws {
        #expect(SoftBalloon.localFillPressureModel)
        #expect(SoftBalloon.localFillSectionPlacement)
        #expect(SoftBalloon.localFillPressureEdgeChange == 0.10)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 6, height: 4))
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.inflatePlacement = .cursor
        settings.allowOverInflation = true
        let world = try ProductionWorld(settings, seed: 917, display: display)
        let id = try world.spawn(.notes, at: display.frame.center)
        let body = try world.body(id)
        let outline = body.positions
        let head = outline[115]
        let center = outline.reduce(Vector2.zero, +) * (1 / Double(outline.count))
        let cursor = head + (center - head) * 0.25
        let distances = outline.map { $0.distance(to: cursor) }
        let expectedInlet = try #require(distances.indices.min { distances[$0] < distances[$1] })

        try world.step([.inflate(id: id, mode: .once, cursor: cursor)])

        // The saved inlet is used when a local fill resumes after restoring a world.
        let fill = try savedFill(of: body)
        let delays = try #require(fill?.delay)
        let inlets = delays.indices.filter { delays[$0] == 0 }
        #expect(inlets == [expectedInlet])
        #expect(delays.allSatisfy { $0 == 0 || $0 == 1 })
    }

    @Test func tinyDeflationPreservesTheNearHeadAndAFullEmptyClearsTheInlet() throws {
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 6, height: 4))
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.inflatePlacement = .nozzle
        settings.singleDeflateVolume = 1e-7
        settings.singlePuffSmoothingDuration = 0.1
        let world = try ProductionWorld(settings, seed: 917, display: display)
        let id = try world.spawn(.notes, at: display.frame.center)
        let gas = try world.gas(id)
        let body = try world.body(id)

        try world.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
        for _ in 1..<180 { try world.step() }
        for _ in 0..<5 {
            try world.step([.inflate(id: id, mode: .once, cursor: nil)])
            for _ in 1..<24 { try world.step() }
        }
        let fillBefore = try savedFill(of: body)
        let initial = try #require(fillBefore?.lag)
        let near = (204...241)
        func headMean(_ field: [Double]) -> Double {
            near.reduce(0) { $0 + field[$1] } / Double(near.count)
        }
        let peakBefore = headMean(initial)
        let molesBefore = gas.totalMoles
        try #require(molesBefore > 0)

        try world.step([.inflate(id: id, mode: .deflateOnce, cursor: nil)])
        let removedMoles = molesBefore - gas.totalMoles
        #expect(removedMoles > 0)
        #expect(removedMoles < molesBefore * 0.01)
        let fillAfter = try savedFill(of: body)
        let after = try #require(fillAfter?.lag)
        #expect(headMean(after) > peakBefore - 0.08)

        try world.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
        for _ in 1..<180 { try world.step() }
        #expect(gas.totalMoles < 1e-8)
        let emptied = try savedFill(of: body)
        #expect(emptied == nil)

        try world.step([.inflate(id: id, mode: .once, cursor: nil)])
        for _ in 1..<24 { try world.step() }
        #expect(gas.totalMoles > 0)
        let recharged = try savedFill(of: body)
        #expect(recharged?.lag != nil)
        #expect(recharged?.delay?.contains(0) == true)
    }

    private struct NotesProfile {
        let leftHead: Double
        let leftStem: Double
        let leftBeam: Double
        let rightBeam: Double
        let rightStem: Double
        let rightHead: Double

        init(_ sections: [Double]) {
            leftHead = sections[0]
            leftStem = sections[1]
            leftBeam = sections[2]
            rightBeam = sections[3]
            rightStem = sections[4]
            rightHead = sections[5]
        }
    }

    private func notesPuffs(from placement: GasPlacement) throws -> [NotesProfile] {
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 6, height: 4))
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.inflatePlacement = placement
        let world = try ProductionWorld(settings, seed: 917, display: display)
        let id = try world.spawn(.notes, at: display.frame.center)
        let asset = try #require(world.asset(.notes))
        let knot = asset.nozzle.knot
        let frames = asset.keyframes
        let mouth = (frames.standard[knot[0]] + frames.standard[knot[1]]) * 0.5

        // The intervals follow the documented Notes outline sections. The first
        // 90 mm around the mouth measures the tube, which is not part of the head.
        let bands = [Array(200...266) + Array(0...49), Array(50...69) + Array(180...199),
                     Array(70...79) + Array(165...179), Array(80...89) + Array(150...164),
                     Array(90...99) + Array(130...149), Array(100...129)]
        let count = try #require(asset.loops.first?.count)
        let bandEdges = bands.map { band in
            let vertices = Set(band.filter { frames.standard[$0].distance(to: mouth) > 0.09 })
            return vertices.sorted().filter { vertices.contains(($0 + 1) % count) }
        }
        func lengths(of outline: [Vector2]) -> [Double] {
            bandEdges.map { band in
                band.reduce(0.0) { length, v in length + outline[v].distance(to: outline[(v + 1) % count]) }
            }
        }
        let empty = lengths(of: frames.deflated)
        let standard = lengths(of: frames.standard)
        let ranges = empty.indices.map { standard[$0] - empty[$0] }
        try #require(ranges.allSatisfy { $0 > 0 })

        for _ in 0..<60 { try world.step() }
        try world.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
        for _ in 1..<180 { try world.step() }
        var profile: [NotesProfile] = []
        for _ in 0..<25 {
            let outline = try world.body(id).positions
            var cursor: Vector2?
            if placement == .cursor {
                let centroid = outline.reduce(Vector2.zero, +) * (1 / Double(outline.count))
                let rightHead = outline[115]
                cursor = rightHead + (centroid - rightHead) * 0.25
            }
            for frame in 0..<24 {
                try world.step(frame == 0 ? [.inflate(id: id, mode: .once, cursor: cursor)] : [])
                let measured = lengths(of: try world.body(id).positions)
                profile.append(NotesProfile(measured.indices.map { (measured[$0] - empty[$0]) / ranges[$0] }))
            }
        }
        return profile
    }

    @Test func nozzleFillCrossesTheStemBeforeTheFarHeadOpens() throws {
        let profile = try notesPuffs(from: .nozzle)
        let near = try #require(profile.first { $0.leftHead >= 0.8 })
        #expect(near.rightHead < 0.42)
        #expect(near.leftStem > near.leftBeam)
        #expect(near.leftBeam > near.rightBeam)

        // Within half a second, the far head takes a visible share of the cavity
        // while the already inflated head can give some of its share back.
        let bursts = zip(profile, profile.dropFirst(30))
        let redistribution = bursts.contains { before, after in
            before.leftHead > 0.7 && after.rightHead - before.rightHead > 0.19 && after.leftHead < before.leftHead
        }
        #expect(redistribution)
    }

    @Test func cursorFillStartsAtTheSelectedHead() throws {
        let profile = try notesPuffs(from: .cursor)
        let near = try #require(profile.first { $0.rightHead >= 0.7 })
        #expect(near.leftHead < 0.42)
        #expect(near.rightStem > near.rightBeam)
        #expect(near.rightBeam > near.leftBeam)
    }
}
