import Testing
import Foundation
@testable import BalloonCore

/// P3-TEMP (never committed): the wet route of WaterPuffReproTests.waterPuffsSettleGrabAndEmptyWithoutRefusal
/// (three App water puffs, 300 settle frames, grab and drag, full deflate) with a hash of every frame's
/// vertex bits, water volume, moles and any refusal, and the wall time of wet and dry frames.
/// Runs only with BS_P3_WET=1 (BS_P3_WET_REPEAT=<n> repeats each family n times for timing).
@Suite(.serialized) final class P3WetHashTests {
    @Test(arguments: ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"])
    func wetRouteHash(family: String) throws {
        let env = ProcessInfo.processInfo.environment
        guard env["BS_P3_WET"] == "1" else { return }
        let repeats = Int(env["BS_P3_WET_REPEAT"] ?? "") ?? 1
        for r in 0..<repeats {
            let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
            var hash: UInt64 = 0xcbf29ce484222325
            func fold(_ x: UInt64) { hash = (hash ^ x) &* 0x100000001b3 }
            var wetNs: UInt64 = 0, dryNs: UInt64 = 0, wetFrames = 0, dryFrames = 0, refusals = 0
            func step(_ commands: [WorldCommand] = []) {
                let wet = ((try? p.gas(id).totalLiquidVolume) ?? 0) > 0
                let t0 = DispatchTime.now().uptimeNanoseconds
                do { try p.step(commands) } catch { refusals += 1; for b in "\(error)".utf8 { fold(UInt64(b)) } }
                let dt = DispatchTime.now().uptimeNanoseconds - t0
                if wet { wetNs += dt; wetFrames += 1 } else { dryNs += dt; dryFrames += 1 }
                if let body = p.world.body(of: id) { for v in body.positions { fold(v.x.bitPattern); fold(v.y.bitPattern) } }
                if let g = try? p.gas(id) { fold(g.totalLiquidVolume.bitPattern); fold(g.totalMoles.bitPattern) }
            }
            for _ in 0..<3 {
                try? p.world.validateSharedWaterInput(balloonID: id)
                step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)])
                for _ in 0..<59 { step() }
            }
            for _ in 0..<300 { step() }
            var cursor = (try? p.body(id).centroid) ?? .zero
            step([.grabBegin(id: id, worldPoint: cursor)])
            for _ in 0..<29 { step() }
            for _ in 0..<60 { cursor += Vector2(x: 0.3 / 60, y: 0); step([.grabMove(worldPoint: cursor)]) }
            step([.grabEnd])
            step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
            for _ in 0..<239 { step() }
            print(String(format: "[p3wet] %@ run %d hash %016llx wet %d frames %.3f ms/frame dry %d frames %.3f ms/frame refusals %d",
                family, r, hash, wetFrames, Double(wetNs) / 1e6 / Double(max(wetFrames, 1)),
                dryFrames, Double(dryNs) / 1e6 / Double(max(dryFrames, 1)), refusals))
        }
    }
}
