import Foundation
import BalloonCore

// P3-D1 1.x oracle, built against the unchanged Sources/BalloonCore (Swift 5 module, run-oracle.sh). Two outputs:
// 1. registration-1x.json: the 1.x construction constants of the six single-chamber shapes (MeshInstantiation.makeBalloon,
//    the Region fields after GasNetwork.init) and GasNetwork.standardMolesPerChamber / maxMolesPerChamber.
// 2. cycle-1x.ndjson: a 1.x PhysicsWorld round with gravity 0 and default gas settings (leaks off, over-inflation recovery
//    at its default slider, 0.5 s transitions): spawned standard and tied, toEmpty, 3 s rest (the Q24 untie fires), then at
//    t = 0 toStandard, t = 1.5 s toMax, t = 3.0 s toEmpty, until t = 4.5 s. One record per 1/120 s frame (2 substeps of
//    1/240 s): moles, fillRatio, the snapshot pressureDeltaPa (A_eq on the current shape) and the same equilibrium solved on
//    the reference geometry (perimeterNow = l0, areaNow = A_defl, the 2.x declared path, P3-M GM3), knot state, chamber area.
// 3. recovery-1x.ndjson: a second 1.x round, spawned standard and tied, gravity 0, default gas settings; toMax at
//    t = 0.1 s and toStandard at t = 0.8 s (while the over-inflation recovery is still draining), until t = 1.5 s; one
//    record per 1/120 s frame (the gas schedule of the 2.x coast run, whose pieces are the 1/240 s substeps).
// Usage: oracle <repository root> <output directory>

struct RegionRecord: Codable {
    let name: String
    let isThroat: Bool
    let standardArea: Double
    let deflatedArea: Double
    let lambdaStd: Double
    let perimeter0: Double
    let thicknessScale: Double
    let volumeCoefficient: Double
    let tube: Bool
    let standardVolume: Double
}

struct ShapeRecord: Codable {
    let shape: String
    let regions: [RegionRecord]
    let standardMoles: Double
    let maxMoles: Double
}

struct CycleRecord: Codable {
    let frame: Int
    let time: Double
    let command: String?
    let moles: Double
    let fillRatio: Double
    let pressureDeltaPa: Double
    let referencePressureDeltaPa: Double
    let tied: Bool
    let chamberArea: Double
}

struct RecoveryRecord: Codable {
    let frame: Int
    let time: Double
    let command: String?
    let moles: Double
    let fillRatio: Double
    let pressureDeltaPa: Double
    let tied: Bool
}

let arguments = CommandLine.arguments
let root = URL(fileURLWithPath: arguments[1])
let output = URL(fileURLWithPath: arguments[2])
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]

func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
    try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\(shape).balloonmesh")))
}

var shapes: [ShapeRecord] = []
for shape in ["round", "heart", "notes", "treble", "bunny", "rabbit-cookie"] {
    let (soft, gas) = MeshInstantiation.makeBalloon(asset: try loadAsset(shape))
    let regions = soft.regions.map { r in
        RegionRecord(name: r.name, isThroat: r.isThroat, standardArea: r.standardArea, deflatedArea: r.deflatedArea, lambdaStd: r.lambdaStd,
                     perimeter0: r.perimeter0, thicknessScale: r.thicknessScale, volumeCoefficient: r.volumeCoefficient,
                     tube: r.volumeModel == .tube, standardVolume: r.volume(area: r.standardArea))
    }
    let ci = gas.chamberIndices[0]
    shapes.append(ShapeRecord(shape: shape, regions: regions, standardMoles: gas.standardMolesPerChamber[ci], maxMoles: gas.maxMolesPerChamber[ci]))
}
try encoder.encode(shapes).write(to: output.appendingPathComponent("registration-1x.json"))

var settings = PhysicsSettings()
settings.gravity = 0
settings.maxBalloonCount = 1
let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260924))
let obstacles = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))], windows: [])
let frame = 2.0 * PhysicsWorld.substepDuration
var names = (try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Resources/meshes").path)).filter { $0.hasSuffix(".balloonmesh") }
names.sort()
var commands = try names.map { WorldCommand.registerMesh(try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\($0)")))) }
commands.append(.addBalloon(shape: .round, color: .ice, count: 1))
var snapshot = world.step(realElapsed: frame, obstacles: obstacles, commands: commands)
while snapshot.balloons.isEmpty { snapshot = world.step(realElapsed: frame, obstacles: obstacles, commands: []) }
let id = snapshot.balloons[0].id
snapshot = world.step(realElapsed: frame, obstacles: obstacles, commands: [.inflate(id: id, mode: .toEmpty, cursor: nil)])
for _ in 0..<360 { snapshot = world.step(realElapsed: frame, obstacles: obstacles, commands: []) }

let schedule: [Int: (String, InflateMode)] = [0: ("toStandard", .toStandard), 180: ("toMax", .toMax), 360: ("toEmpty", .toEmpty)]
let handle = try FileHandle(forWritingTo: {
    let url = output.appendingPathComponent("cycle-1x.ndjson")
    FileManager.default.createFile(atPath: url.path, contents: nil)
    return url
}())
for k in 0...540 {
    let command = schedule[k]
    if k > 0 || command != nil {
        snapshot = world.step(realElapsed: frame, obstacles: obstacles, commands: command.map { [.inflate(id: id, mode: $0.1, cursor: nil)] } ?? [])
    }
    guard let body = world.debugBody(of: id), let b = snapshot.balloons.first else { fatalError("round missing") }
    let chamber = body.regions.first { !$0.isThroat }!
    // The same equilibrium on the reference geometry (the 2.x declared path, P3-M GM3).
    let env = GasEnvironment.standardAir
    let aRef = chamber.equilibriumArea(perimeterNow: chamber.perimeter0, areaNow: chamber.deflatedArea, env: env, law: .calibrated, tensionScale: 1.0)
    let referenceDelta = chamber.moles > 0 ? chamber.moles * env.rt / (chamber.volume(area: aRef) - chamber.liquidVolume) - env.pressure : 0
    let record = CycleRecord(frame: k, time: Double(k) * frame, command: command?.0, moles: b.totalMoles, fillRatio: b.fillRatio,
                             pressureDeltaPa: b.pressureDeltaPa, referencePressureDeltaPa: referenceDelta, tied: b.nozzle.isTied,
                             chamberArea: chamber.area)
    handle.write(try encoder.encode(record))
    handle.write("\n".data(using: .utf8)!)
}
try handle.close()

// Protocol 3: toStandard while the recovery drains (1.x rampTotal counts the moles at the command; the recovery keeps
// removing while n > n_std, so the two overlap).
let world2 = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260924))
var snapshot2 = world2.step(realElapsed: frame, obstacles: obstacles, commands: try names.map { WorldCommand.registerMesh(try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\($0)")))) } + [.addBalloon(shape: .round, color: .ice, count: 1)])
while snapshot2.balloons.isEmpty { snapshot2 = world2.step(realElapsed: frame, obstacles: obstacles, commands: []) }
let id2 = snapshot2.balloons[0].id
let schedule2: [Int: (String, InflateMode)] = [12: ("toMax", .toMax), 96: ("toStandard", .toStandard)]
let url2 = output.appendingPathComponent("recovery-1x.ndjson")
FileManager.default.createFile(atPath: url2.path, contents: nil)
let handle2 = try FileHandle(forWritingTo: url2)
for k in 0...180 {
    let command = schedule2[k]
    if k > 0 || command != nil {
        snapshot2 = world2.step(realElapsed: frame, obstacles: obstacles, commands: command.map { [.inflate(id: id2, mode: $0.1, cursor: nil)] } ?? [])
    }
    guard let b = snapshot2.balloons.first else { fatalError("round missing") }
    let record = RecoveryRecord(frame: k, time: Double(k) * frame, command: command?.0, moles: b.totalMoles, fillRatio: b.fillRatio,
                                pressureDeltaPa: b.pressureDeltaPa, tied: b.nozzle.isTied)
    handle2.write(try encoder.encode(record))
    handle2.write("\n".data(using: .utf8)!)
}
try handle2.close()
print("oracle done: \(shapes.count) shapes, 541 cycle records, 181 recovery records")
