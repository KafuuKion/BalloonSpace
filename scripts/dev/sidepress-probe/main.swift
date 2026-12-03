// Headless side-press probe (Batch B): Round + Heart on the normal layer, pressed
// between a moving side window and the right screen edge, on the same World
// construction the app uses (R141OwnedAppRuntime.makeRuntimeWorld +
// NC7OrdinaryWorldConstruction.prepareDaily). Measures same-layer overlap area of
// the two physical outlines per frame and renders a few PNG frames.
//
// Usage: sidepress-probe <repo-root> <out-dir> [gapFraction=0.6] [speed=0.4] [hold=3] [channel=0] [mode]
// "gdonut" also births a Donut far left, outside the press, so its per-frame cost
// is in the physics step timing; overlap and jumps still cover only Round+Heart.
// "feel" (mode 0 with gap/speed/hold/channel placeholders) drops a Round from 1.6 m and
// drags it; BS_FRAMES=<dir> BS_LABEL=<text> writes its frames, BS_FEEL_CSV=<file> the
// per-frame samples, BS_KNOBS="vib=0,..." overrides public solver statics (diagnosis).
// Release build only. Writes nothing into the repository.
import Foundation
import CoreGraphics
import ImageIO
import CoreText
import UniformTypeIdentifiers
import BalloonCore
import simd

let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: sidepress-probe <repo-root> <out-dir> [gapFraction] [speed] [hold]"); exit(2) }
let root = URL(fileURLWithPath: args[1], isDirectory: true)
let out = URL(fileURLWithPath: args[2], isDirectory: true)
let gapFraction = args.count > 3 ? Double(args[3])! : 0.6
let speed = args.count > 4 ? Double(args[4])! : 0.4
let hold = args.count > 5 ? Double(args[5])! : 3.0
// >0: a static ceiling window from the first frame, its lower edge this many
// metres above the bottom, so the pair cannot escape by stacking (1-D corridor).
let channel = args.count > 6 ? Double(args[6])! : 0
// "gdonut" (or "donut"): the approved Donut asset on the general single-cavity
// route, as every Donut is born. Suffix "-press" puts the Donut into the press
// instead of the Heart.
let donutMode = args.count > 7 ? args[7] : ""
let generalDonut = donutMode.hasPrefix("gdonut") || donutMode == "donut" || donutMode == "donut-press"

let donutInPress = donutMode.hasSuffix("-press")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

// Same daily material selection as NC7OrdinaryWorldConstruction.prepareDaily.
let resources = root.appendingPathComponent("Resources")
let index = try Data(contentsOf: resources.appendingPathComponent("NC7/accepted-index.json"))
var policies: [BalloonShape: OrdinaryBirthMaterialPolicy] = [:]
var assets: [BalloonMeshAsset] = []
for policy in [NC7LegacyGeometryAdapter.CompatibilityPolicy.current1xSingleBodyV1] + NC7OrdinaryFamilyGeometry.addedPolicies {
    let family = policy.descriptor.family
    let recipe = try LocalNeckMaterialRecipe.prepare(indexData: index,
        resourceData: Data(contentsOf: resources.appendingPathComponent("NC7/assets/\(family).nc7geometry.json")),
        family: family, policy: policy)
    policies[BalloonShape(rawValue: family)!] = .authenticatedLocalNeck(recipe)
    assets.append(recipe.sourceBoundAsset)
}

// BS_KNOBS="name=value,...": diagnostic overrides of public solver statics (feel investigation).
var settings = PhysicsSettings()
var knobSubsteps = 4
for item in (ProcessInfo.processInfo.environment["BS_KNOBS"] ?? "").split(separator: ",") {
    let kv = item.split(separator: "="), key = String(kv[0]), value = Double(kv.count > 1 ? String(kv[1]) : "") ?? .nan
    switch key {
    case "vib": PhysicsWorld.vibrationDamping = value
    case "vibtau": PhysicsWorld.vibrationDampingTau = value
    case "vmax": PhysicsWorld.maxVertexSpeed = value
    case "cnd": PhysicsWorld.contactNormalDamping = value
    case "bend": PhysicsWorld.membraneBendingScale = value
    case "iters": PhysicsWorld.membraneIterations = Int(value)
    case "sub": knobSubsteps = Int(value)
    case "soft": settings.softness = value
    case "tonp": SoftBalloon.transportOnlyNewPenetration = value != 0
    default: print("unknown knob \(key)"); exit(2)
    }
}
if let k = ProcessInfo.processInfo.environment["BS_KNOBS"] { print("knobs:", k) }
let world = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
    birthMaterialPolicies: policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
    selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
world.transactionalFrames = true
/// The approved Donut geometry payload on the general single-cavity route (as the app loads it).
func generalDonutAsset() throws -> BalloonMeshAsset {
    let r141 = resources.appendingPathComponent("R141Owned")
    let prepared = try PreparedApprovedHoleGeometry.prepare(indexData: Data(contentsOf: r141.appendingPathComponent("accepted-index.json")),
        resourceData: Data(contentsOf: r141.appendingPathComponent("donut.nc7geometry.json")), family: .donut)
    let raw = try JSONSerialization.jsonObject(with: prepared.content.rawResource) as! [String: Any]
    let donutAsset = try BalloonMeshAsset.load(JSONSerialization.data(withJSONObject: raw["geometry_payload"]!))
    return donutAsset.singleCavity() ?? donutAsset
}
if generalDonut { assets.append(try generalDonutAsset()) }
// Treble as the app registers it (approved geometry, general single-cavity route).
do {
    let r141 = resources.appendingPathComponent("R141Owned")
    let prepared = try PreparedApprovedHoleGeometry.prepare(indexData: Data(contentsOf: r141.appendingPathComponent("accepted-index.json")),
        resourceData: Data(contentsOf: r141.appendingPathComponent("treble.nc7geometry.json")), family: .treble)
    let raw = try JSONSerialization.jsonObject(with: prepared.content.rawResource) as! [String: Any]
    assets.append(try BalloonMeshAsset.load(JSONSerialization.data(withJSONObject: raw["geometry_payload"]!)))
}
// BS_PRESS_SHAPE=<shape> replaces the Heart in the press (e.g. treble).
let pressShape = ProcessInfo.processInfo.environment["BS_PRESS_SHAPE"].flatMap { BalloonShape(rawValue: $0) }
// Typical 1512x982 pt display mapped to 3.32 m, backing scale 2.
let display = BoardRect(x: 0, y: 0, width: 3.32, height: 2.16)
let pointsPerMeter = 1512.0 / display.width
world.numericalContactMetersPerPixel = 1 / (pointsPerMeter * 2)
let dt = 1.0 / 60, substeps = knobSubsteps

let ceiling: [WindowObstacle] = channel > 0
    ? [WindowObstacle(id: 2, frame: BoardRect(x: -0.5, y: channel, width: display.width + 1, height: 1), layer: .normal, cornerRadius: 10 / 455.4)] : []
func snapshot(_ t: Double, _ windows: [WindowObstacle]) -> ObstacleSnapshot {
    ObstacleSnapshot(timestamp: t, displays: [DisplayRegion(id: 1, frame: display)], windows: windows + ceiling)
}

func birth(_ shape: BalloonShape, _ p: Vector2) -> WorldCommand {
    .positionedBirth(shape: shape, color: .ice, decor: .none, placement: .init(position: p, layer: .normal,
        neckSoftnessDefault: settings.neckSoftnessDefault(for: shape.rawValue),
        sizeScale: settings.sizeScale(for: shape.rawValue), initialFill: 1))
}

var t = 0.0
// With BS_PRESS_SHAPE and a ceiling, births start under the ceiling (inside the corridor).
let birthY = pressShape != nil && channel > 0 ? channel * 0.5 : display.height * 0.5
var frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []),
    commands: assets.map { .registerMesh($0) }, substepsPerFrame: substeps)
frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []),
    commands: [birth(pressShape ?? (donutInPress ? .donut : .heart), Vector2(x: display.maxX - 0.30, y: birthY)),
               birth(.round, Vector2(x: display.maxX - 0.85, y: birthY))]
        + (generalDonut && !donutInPress ? [birth(.donut, Vector2(x: 0.3, y: display.height * 0.5))] : []),
    substepsPerFrame: substeps)
world.setMaterialTailRowCandidateEnabled(true)

func bounds(_ p: [Vector2]) -> BoardRect {
    let xs = p.map(\.x), ys = p.map(\.y)
    return BoardRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
}
func inside(_ q: Vector2, _ poly: [Vector2]) -> Bool {
    var c = false, j = poly.count - 1
    for i in 0..<poly.count {
        let a = poly[i], b = poly[j]
        if (a.y > q.y) != (b.y > q.y), q.x < (b.x - a.x) * (q.y - a.y) / (b.y - a.y) + a.x { c.toggle() }
        j = i
    }
    return c
}
/// Area of the intersection of two outlines, by 1 mm raster.
func overlap(_ a: [Vector2], _ b: [Vector2]) -> Double {
    let ra = bounds(a), rb = bounds(b)
    let x0 = max(ra.minX, rb.minX), x1 = min(ra.maxX, rb.maxX), y0 = max(ra.minY, rb.minY), y1 = min(ra.maxY, rb.maxY)
    guard x1 > x0, y1 > y0 else { return 0 }
    let h = 0.001
    var n = 0
    var y = y0 + h / 2
    while y < y1 { var x = x0 + h / 2; while x < x1 { let q = Vector2(x: x, y: y); if inside(q, a) && inside(q, b) { n += 1 }; x += h }; y += h }
    return Double(n) * h * h
}

func outlines(_ f: OwnedWorldFrame) -> [(shape: BalloonShape, layer: BalloonLayer, outline: [Vector2])] {
    f.metadata.balloons.indices.filter { donutInPress || pressShape != nil || f.metadata.balloons[$0].shape != .donut }
        .map { i in (f.metadata.balloons[i].shape, f.metadata.balloons[i].layer, f.physicalBoundary(i)) }
}

func renderPNG(_ f: OwnedWorldFrame, window: BoardRect?, name: String) {
    let scale = 300.0, w = Int(display.width * scale), h = Int(display.height * scale)
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    for c in ceiling {
        ctx.setFillColor(CGColor(red: 0.75, green: 0.75, blue: 0.75, alpha: 1))
        ctx.fill(CGRect(x: c.frame.x * scale, y: c.frame.y * scale, width: c.frame.width * scale, height: c.frame.height * scale))
    }
    if let win = window {
        ctx.setFillColor(CGColor(red: 0.6, green: 0.6, blue: 0.6, alpha: 1))
        ctx.fill(CGRect(x: win.x * scale, y: win.y * scale, width: win.width * scale, height: win.height * scale))
    }
    let colors: [CGColor] = [CGColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 0.45), CGColor(red: 0.2, green: 0.3, blue: 0.9, alpha: 0.45)]
    for (k, o) in outlines(f).enumerated() {
        ctx.beginPath()
        for (i, p) in o.outline.enumerated() {
            let q = CGPoint(x: p.x * scale, y: p.y * scale)
            if i == 0 { ctx.move(to: q) } else { ctx.addLine(to: q) }
        }
        ctx.closePath()
        ctx.setFillColor(colors[k % 2]); ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1)); ctx.setLineWidth(1.5)
        ctx.drawPath(using: .fillStroke)
    }
    guard let img = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(out.appendingPathComponent(name) as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
}

// Settle without a window.
for _ in 0..<90 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
if args.count > 7 && args[7] == "feel" {
    // Drop and drag a single Round; same scenario as the 1.2.2 comparison probe.
    let ids = frame.metadata.balloons.map(\.id)
    frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []), commands: [.removeBalloon(id: ids[0])] + (ids.count > 1 ? [.removeBalloon(id: ids[1])] : []), substepsPerFrame: substeps)
    for _ in 0..<120 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
    frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []), commands: [birth(.round, Vector2(x: 1.66, y: 1.6))], substepsPerFrame: substeps)
    func sample() -> FeelSample {
        let b = frame.metadata.balloons[0], o = b.vertices.prefix(b.loopSizes.first ?? b.vertices.count)
        let xs = o.map { Double($0.x) }, ys = o.map { Double($0.y) }
        return FeelSample(t: t, c: SIMD2(Double(b.centroid.x), Double(b.centroid.y)), h: ys.max()! - ys.min()!, w: xs.max()! - xs.min()!, ymin: ys.min()!)
    }
    // BS_FRAMES=<dir> BS_LABEL=<text>: one PNG per frame of the drop and drag (same layout as probe122).
    let env = ProcessInfo.processInfo.environment
    let feelFrames = env["BS_FRAMES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    var feelCSV = "t,phase,cx,cy,h,w,ymin,cursor\n", feelIndex = 0
    func record(_ phase: String, _ cursorX: Double?, _ cursorY: Double) {
        let s = sample(), b = frame.metadata.balloons[0], o = b.vertices.prefix(b.loopSizes.first ?? b.vertices.count)
        feelCSV += String(format: "%.4f,%@,%.5f,%.5f,%.5f,%.5f,%.5f,%@\n", s.t, phase, s.c.x, s.c.y, s.h, s.w, o.map { Double($0.y) }.min()!, cursorX.map { String(format: "%.5f", $0) } ?? "")
        guard let dir = feelFrames else { return }
        feelIndex += 1
        renderFeelFrame(dir: dir, index: feelIndex, label: env["BS_LABEL"] ?? "current", time: s.t, phase: phase, hw: s.h / s.w,
            loops: frame.metadata.balloons.map { b in (b.vertices.map { SIMD2(Double($0.x), Double($0.y)) }, b.loopSizes) },
            cursor: cursorX.map { SIMD2($0, cursorY) })
    }
    var drop: [FeelSample] = []
    // BS_DROP_FRAMES: frames between the drop and the grab (default 360).
    let dropFrames = Int(ProcessInfo.processInfo.environment["BS_DROP_FRAMES"] ?? "") ?? 360
    for _ in 0..<dropFrames { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps); drop.append(sample()); record("drop", nil, 0) }
    let id = frame.metadata.balloons[0].id, start = sample().c
    var drag: [FeelSample] = [], cursor: [Double] = []
    var x = start.x
    for k in 0..<(36 + 90 + 120) {
        var cmds: [WorldCommand] = []
        if k == 0 { cmds = [.grabBegin(id: id, worldPoint: Vector2(x: x, y: start.y))] }
        else if k < 36 { x += 1.0 * dt; cmds = [.grabMove(worldPoint: Vector2(x: x, y: start.y))] }
        else if k == 126 { cmds = [.grabEnd] }
        t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: cmds, substepsPerFrame: substeps)
        drag.append(sample()); cursor.append(x); record(k < 126 ? "drag" : "release", k < 126 ? x : nil, start.y)
        if env["BS_GRAB_TRACE"] != nil, k < 60, k % 3 == 0 {
            print(String(format: "grab k=%d lag %.1f mm ymin %.1f mm deformBrake %.3f penFade %.3f pressureGain %.3f force %.3f N",
                k, (x - drag.last!.c.x) * 1000, drag.last!.ymin * 1000, PhysicsWorld.diagnosticGrabDeformBrake,
                PhysicsWorld.diagnosticGrabPenFade, world.diagnosticPressureGrabGain, PhysicsWorld.diagnosticGrabForce))
        }
    }
    if let path = env["BS_FEEL_CSV"] { try feelCSV.write(toFile: path, atomically: true, encoding: .utf8) }
    feelReport("current", drop: drop, drag: drag, cursor: cursor, moveEnd: 36, release: 126)
    exit(0)
}
/// Per-body summary read from checkpoint bytes: id, shape, colour, decor, layer, tied,
/// per-chamber moles, water volume and the saved outline centroid.
func checkpointSummary(_ data: Data) -> [String] {
    guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let bodies = top["bodies"] as? [[String: Any]] else { return ["unreadable checkpoint"] }
    return bodies.map { b in
        func inner(_ key: String) -> [String: Any] {
            guard let s = b[key] as? String, let d = Data(base64Encoded: s) else { return [:] }
            return (try? JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
        }
        let gas = inner("gas"), body = inner("body")
        let mixtures = (gas["mixtures"] as? [[String: Any]]) ?? []
        let moles = mixtures.map { m in ((m["moles"] as? [Double]) ?? []).map { String(format: "%.6g", $0) }.joined(separator: "/") }
        let water = mixtures.map { ($0["liquidVolume"] as? Double) ?? 0 }.reduce(0, +)
        let pts: [(Double, Double)] = ((body["positions"] as? [Any]) ?? []).compactMap { p in
            if let d = p as? [String: Double] { return (d["x"] ?? 0, d["y"] ?? 0) }
            if let a = p as? [Double], a.count == 2 { return (a[0], a[1]) }
            return nil }
        let cx = pts.map(\.0).reduce(0, +) / Double(max(pts.count, 1)), cy = pts.map(\.1).reduce(0, +) / Double(max(pts.count, 1))
        let route = ((b["construction"] as? [String: Any])?["donutRoute"] as? String) ?? "-"
        return String(format: "id %@ %@ colour %@ decor %@ layer %@ route %@ tied %@ vertices %d centroid (%.4f, %.4f) moles [%@] species %@ water %.6g m3",
            "\(b["id"] ?? "?")", "\(b["shape"] ?? "?")", "\(b["color"] ?? "?")", "\(b["decor"] ?? "?")", "\(b["layer"] ?? "?")", route,
            "\(body["tied"] ?? "?")", pts.count, cx, cy, moles.joined(separator: " | "), "\(gas["speciesIDs"] ?? "-")", water)
    }
}
func appLikeWorld() -> PhysicsWorld {
    let w = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
        birthMaterialPolicies: policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
        selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
    w.transactionalFrames = true; w.numericalContactMetersPerPixel = world.numericalContactMetersPerPixel
    return w
}
if args.count > 7 && args[7] == "fixturerestore" {
    // Restore every saved fixture (<out-dir>/fixtures/*.ckpt) into an app-like world
    // with the general Donut registered, run 60 frames, and re-save.
    let dir = out.appendingPathComponent("fixtures", isDirectory: true)
    let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "ckpt" }.sorted { $0.path < $1.path }
    let catalog = assets.filter { $0.shape != "donut" } + [try generalDonutAsset()]
    for file in files {
        let saved = try Data(contentsOf: file)
        print("\(file.lastPathComponent): saved")
        checkpointSummary(saved).forEach { print("  ", $0) }
        do {
            let b = appLikeWorld()
            var g = try b.restoreOwnedCheckpoint(saved, obstacles: snapshot(1, []), assets: catalog)
            print("  restored:", g.metadata.balloons.map { String(format: "%d %@ moles %.6g fill %.4f centroid (%.4f, %.4f)", $0.id, $0.shape.rawValue, $0.totalMoles, $0.fillRatio, $0.centroid.x, $0.centroid.y) })
            for k in 0..<60 { g = try b.stepOwned(realElapsed: dt, obstacles: snapshot(1 + Double(k) * dt, []), commands: [], substepsPerFrame: substeps) }
            print("  after 60 frames:", g.metadata.balloons.map { String(format: "%d %@ moles %.6g fill %.4f centroid (%.4f, %.4f)", $0.id, $0.shape.rawValue, $0.totalMoles, $0.fillRatio, $0.centroid.x, $0.centroid.y) })
            let again = try b.captureOwnedCheckpoint()
            print("  re-saved:"); checkpointSummary(again).forEach { print("  ", $0) }
            let c = appLikeWorld()
            _ = try c.restoreOwnedCheckpoint(again, obstacles: snapshot(2, []), assets: catalog)
            let n = try c.stepOwned(realElapsed: 0, obstacles: snapshot(2, []), commands: [birth(.donut, Vector2(x: 0.6, y: 1.0))], substepsPerFrame: substeps)
            print("  re-saved file restores; new Donut after restore ok (\(n.metadata.balloons.count) bodies)")
        } catch { print("  FAILED \(error)") }
    }
    exit(0)
}
// "donutfixture" (removed with the dedicated Donut recipe) wrote the recipe-era
// fixture <out-dir>/fixtures/recipe-donut-dry.ckpt that "fixturerestore" reads.
if args.count > 7 && args[7] == "donutsave" {
    // Save/restore a general Donut and a Round in an app-like world (recipe-era
    // Donut saves: see "fixturerestore").
    let general = try generalDonutAsset()
    let catalog = assets.filter { $0.shape != "donut" } + [general]
    do {
        let a = appLikeWorld()
        _ = try a.stepOwned(realElapsed: 0, obstacles: snapshot(0, []), commands: catalog.map { .registerMesh($0) }, substepsPerFrame: substeps)
        var f = try a.stepOwned(realElapsed: 0, obstacles: snapshot(0, []), commands: [birth(.donut, Vector2(x: 1.6, y: 1.0)), birth(.round, Vector2(x: 2.4, y: 1.0))], substepsPerFrame: substeps)
        for k in 0..<60 { f = try a.stepOwned(realElapsed: dt, obstacles: snapshot(Double(k) * dt, []), commands: [], substepsPerFrame: substeps) }
        let saved = try a.captureOwnedCheckpoint()
        let b = appLikeWorld()
        var g = try b.restoreOwnedCheckpoint(saved, obstacles: snapshot(1, []), assets: catalog)
        for k in 0..<30 { g = try b.stepOwned(realElapsed: dt, obstacles: snapshot(1 + Double(k) * dt, []), commands: [], substepsPerFrame: substeps) }
        let n = try b.stepOwned(realElapsed: 0, obstacles: snapshot(2, []), commands: [birth(.donut, Vector2(x: 0.6, y: 1.0))], substepsPerFrame: substeps)
        print("general Donut: saved \(saved.count) bytes, restored \(g.metadata.balloons.map(\.shape.rawValue)), new Donut after restore ok (\(n.metadata.balloons.count) bodies)")
    } catch { print("general Donut: FAILED \(error)") }
    exit(0)
}
if args.count > 7 && args[7].hasPrefix("many") {
    // Physics cost with N mixed balloons resting on screen (no window).
    let count = Int(args[7].dropFirst(4)) ?? 5
    let families: [BalloonShape] = [.round, .heart, .bunny, .notes, .rabbitCookie, .treble] + (generalDonut ? [.donut] : [])
    let extra = (0..<max(0, count - 2)).map { k in
        birth(families[(k + 2) % families.count], Vector2(x: 0.3 + Double(k % 6) * 0.45, y: 0.5 + Double(k / 6) * 0.5)) }
    frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []), commands: extra, substepsPerFrame: substeps)
    for _ in 0..<120 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
    var total = 0.0, worst = 0.0
    for _ in 0..<300 {
        t += dt
        let c0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps)
        let ms = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - c0) / 1e6
        total += ms; worst = max(worst, ms)
    }
    print(String(format: "%d balloons (%@): physics CPU %.2f ms/frame mean, %.2f max over 300 frames",
        frame.metadata.balloons.count, frame.metadata.balloons.map(\.shape.rawValue).joined(separator: ","), total / 300, worst))
    exit(0)
}
if args.count > 7 && args[7] == "refuse" {
    // A refusal recoverRefusedFrame cannot recover (retreat switched off), forced through the package fault hook
    // in the frame that releases a grab, handled as R141OwnedAppRuntime.advance does: Core rolls it back unlatched,
    // the frame is dropped, its commands that survive a dropped frame go first into the next frame, and only
    // `limit` (3 s) consecutive drops fall back to the runtime's pause (fail).
    let limit = Int((3 / dt).rounded())
    var carried: [WorldCommand] = [], consecutive = 0, lastOutcome = ""
    func tick(_ commands: [WorldCommand], refuse: BalloonID? = nil) -> String {
        if let refuse { world.txnFixtureRefusal = (bodyID: refuse, reason: "probe-refusal") }
        let all = carried + commands; carried = []
        t += dt
        do {
            frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: all, substepsPerFrame: substeps)
            consecutive = 0; return "accepted"
        } catch {
            let r = world.recoverRefusedFrame(realElapsed: dt, obstacles: snapshot(t, []), commands: all, substepsPerFrame: substeps)
            lastOutcome = r.event.outcome
            if let f = r.frame { frame = f; consecutive = 0; return "recovered" }
            guard r.event.rolledBack, consecutive < limit else { return "fail" }
            consecutive += 1; carried = all.filter(\.survivesDroppedFrame)
            return "dropped"
        }
    }
    var noRetreat = settings; noRetreat.retreatFrontEnabled = false; noRetreat.retreatBehindEnabled = false
    _ = tick([.applySettings(noRetreat)])
    let round = frame.metadata.balloons.first { $0.shape == .round }!
    let id = round.id, c = Vector2(x: Double(round.centroid.x), y: Double(round.centroid.y))
    func held() -> Bool { frame.metadata.balloons.first { $0.id == id }!.isGrabbed }
    func cursor(_ k: Int) -> Vector2 { Vector2(x: c.x - 0.01 * Double(k), y: c.y + 0.02 * Double(k)) }
    _ = tick([.grabBegin(id: id, worldPoint: c)])
    for k in 1...20 { _ = tick([.grabMove(worldPoint: cursor(k))]) }
    let tickHeld = frame.metadata.tick, heldBefore = held()
    let release = tick([.grabMove(worldPoint: cursor(21)), .grabEnd], refuse: id)
    let carriedAfterDrop = carried, latchedAfterDrop = world.ownedFailure
    let next = tick([])
    print("refused release frame: \(release) (\(lastOutcome)); held before \(heldBefore) at tick \(tickHeld); carried \(carriedAfterDrop); latched \(latchedAfterDrop ?? "nil")")
    print("next frame: \(next) at tick \(frame.metadata.tick); held \(held())")
    let y0 = frame.metadata.balloons.first { $0.id == id }!.centroid.y
    var accepted = 0
    for _ in 0..<120 where tick([]) == "accepted" { accepted += 1 }
    let y1 = frame.metadata.balloons.first { $0.id == id }!.centroid.y
    print("then \(accepted)/120 frames accepted, tick \(frame.metadata.tick), released Round centroid y \(y0) -> \(y1)")
    var drops = 0, result = ""
    repeat { result = tick([], refuse: id); if result == "dropped" { drops += 1 } } while result == "dropped"
    print("persistent refusal: \(drops) consecutive frames dropped (limit \(limit)), then \(result) (\(lastOutcome)); tick \(frame.metadata.tick), latched \(world.ownedFailure ?? "nil")")
    // A positioned birth with no free space for its actual prewarmed bounds (a window blocking every layer over
    // the whole display, fresh world) is not born; the frame is accepted.
    let fresh = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
        birthMaterialPolicies: policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
        selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
    fresh.transactionalFrames = true; fresh.numericalContactMetersPerPixel = world.numericalContactMetersPerPixel
    let covered = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: display)], windows: [WindowObstacle(id: 3,
        frame: BoardRect(x: -0.1, y: -0.1, width: display.width + 0.2, height: display.height + 0.2), blocksAllBalloonLayers: true)])
    do {
        _ = try fresh.stepOwned(realElapsed: 0, obstacles: covered, commands: assets.map { .registerMesh($0) }, substepsPerFrame: substeps)
        let f = try fresh.stepOwned(realElapsed: 0, obstacles: covered, commands: [birth(.round, Vector2(x: 1.66, y: 1.0))], substepsPerFrame: substeps)
        let g = try fresh.stepOwned(realElapsed: dt, obstacles: covered, commands: [], substepsPerFrame: substeps)
        print("birth with no free space: frame accepted with \(f.metadata.balloons.count) balloons; next frame tick \(g.metadata.tick)")
    } catch { print("birth with no free space: refused \(error)") }
    exit(0)
}
if args.count > 7 && args[7] == "commands" {
    // Exercise pin / unpin / bindForever and global softness 0 on the live route.
    let ids = frame.metadata.balloons.map(\.id)
    func run(_ label: String, _ commands: [WorldCommand], frames: Int = 90) {
        let before = frame.metadata.balloons.map { $0.centroid }
        do {
            for k in 0..<frames {
                t += dt
                frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: k == 0 ? commands : [], substepsPerFrame: substeps)
            }
            let moved = zip(before, frame.metadata.balloons.map { $0.centroid }).map { simd_distance($0, $1) }
            print("\(label): ok, centroid moved \(moved.map { String(format: "%.3f", $0) }) m, pinned \(frame.metadata.balloons.map(\.isPinned)), connections \(frame.metadata.connections.count)")
        } catch { print("\(label): FAILED \(error)") }
    }
    func radii() -> [[Float]] { frame.metadata.balloons.map { b in
        let n = b.loopSizes.first ?? b.vertices.count
        return b.vertices.prefix(n).map { simd_distance($0, b.centroid) } } }
    do {
        var frozen = settings; frozen.softness = 0
        t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [.applySettings(frozen)], substepsPerFrame: substeps)
        for _ in 0..<60 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
        let r0 = radii(), c0 = frame.metadata.balloons.map(\.centroid)
        for _ in 0..<120 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
        let change = zip(r0, radii()).map { a, b in zip(a, b).map { abs($0 - $1) }.max() ?? 0 }
        let moved = zip(c0, frame.metadata.balloons.map(\.centroid)).map { simd_distance($0, $1) }
        print("softness 0 (2 s, 2 balloons): max shape change \(change.map { String(format: "%.4f", $0) }) m, centroid moved \(moved.map { String(format: "%.3f", $0) }) m")
        t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [.applySettings(settings)], substepsPerFrame: substeps)
        for _ in 0..<90 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
        print("softness back to default: ok")
    } catch { print("softness 0 (2 balloons): FAILED \(error)") }
    let c = frame.metadata.balloons[0].centroid
    run("pin", [.pin(id: ids[0], worldPoint: Vector2(x: Double(c.x), y: Double(c.y)))])
    do {
        let saved = try world.captureOwnedCheckpoint()
        let copy = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
            birthMaterialPolicies: policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        copy.numericalContactMetersPerPixel = world.numericalContactMetersPerPixel
        var restored = try copy.restoreOwnedCheckpoint(saved, obstacles: snapshot(t, []), assets: assets)
        for _ in 0..<30 { restored = try copy.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
        print("pinned save/restore: ok, \(saved.count) bytes, pinned after restore \(restored.metadata.balloons.map(\.isPinned))")
    } catch { print("pinned save/restore: FAILED \(error)") }
    run("unpin", [.unpin(id: ids[0])])
    run("bindForever", [.bindForever(ids: ids)])
    do {
        var noGravity = settings; noGravity.gravity = 0
        frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [.applySettings(noGravity)], substepsPerFrame: substeps)
        for _ in 0..<60 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
        let target = frame.metadata.balloons[0].id
        var visible = 0
        t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [.removeBalloon(id: target)], substepsPerFrame: substeps)
        while frame.metadata.balloons.contains(where: { $0.id == target }) && visible < 600 {
            visible += 1; t += dt
            frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps)
        }
        print("remove with gravity 0: visible while exiting for \(visible) frames")
        frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [.applySettings(settings)], substepsPerFrame: substeps)
    } catch { print("remove with gravity 0: FAILED \(error)") }
    var frozen = settings; frozen.softness = 0
    run("softness 0", [.applySettings(frozen)], frames: 120)
    run("softness back", [.applySettings(settings)], frames: 120)
    // Natural exit with gravity: a removal sent in a zero-time step (an edit while
    // paused) keeps the balloon where it is; once time runs it leaves the display
    // without jumps, and the published outline matches the snapshot.
    do {
        guard let target = frame.metadata.balloons.last?.id else { throw NSError(domain: "probe", code: 1) }
        func centroid() -> SIMD2<Float>? { frame.metadata.balloons.first { $0.id == target }?.centroid }
        let c0 = centroid()!
        frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []), commands: [.removeBalloon(id: target)], substepsPerFrame: substeps)
        for _ in 0..<3 { frame = try world.stepOwned(realElapsed: 0, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps) }
        let held = centroid().map { simd_distance($0, c0) }
        print("remove in zero-time steps: still shown \(held != nil), moved \(held.map { String(format: "%.4f", $0) } ?? "-") m")
        var visible = 0, maxJump: Float = 0, mismatch: Float = 0, last = centroid() ?? c0
        while let c = centroid(), visible < 900 {
            maxJump = max(maxJump, simd_distance(c, last)); last = c
            if let i = frame.metadata.balloons.firstIndex(where: { $0.id == target }), let v = frame.metadata.balloons[i].vertices.first {
                let p = frame.physicalBoundary(i)[0]
                mismatch = max(mismatch, simd_distance(v, SIMD2(Float(p.x), Float(p.y))))
            }
            visible += 1; t += dt
            frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, []), commands: [], substepsPerFrame: substeps)
        }
        print("remove with gravity: visible while exiting for \(visible) frames, last centroid y \(String(format: "%.3f", last.y)) m, max per-frame move \(String(format: "%.4f", maxJump)) m, outline/snapshot mismatch \(mismatch) m, gone \(centroid() == nil)")
    } catch { print("remove with gravity: FAILED \(error)") }
    exit(0)
}
let settled = outlines(frame)
let widths = settled.map { bounds($0.outline).width }
let combined = widths.reduce(0, +)
let leftMost = settled.map { bounds($0.outline).minX }.min()!

let windowWidth = 1.0
var windowX = leftMost - 0.03 - windowWidth          // window minX
let targetMaxX = display.maxX - gapFraction * combined
print(String(format: "widths %@ combined %.3f m; window right edge %.3f -> %.3f (gap %.3f m)",
    widths.map { String(format: "%.3f", $0) }.joined(separator: ","), combined, windowX + windowWidth, targetMaxX, display.maxX - targetMaxX))

// Video frames (BS_FRAMES=<dir>): the press region, filled outlines (holes via
// even-odd), window and ceiling, with a label, time, overlap and recent jumps.
let videoDir = ProcessInfo.processInfo.environment["BS_FRAMES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
let videoLabel = ProcessInfo.processInfo.environment["BS_LABEL"] ?? ""
var videoFrame = 0, lastPop = (frames: 0, size: 0.0)
func renderVideoFrame(_ f: OwnedWorldFrame, window: BoardRect, time: Double, overlapPt2: Double, jumpPt: Double) {
    guard let dir = videoDir else { return }
    let x0 = 2.2, y0 = 0.0, scale = 760.0, w = 852, h = 380, header = 44
    guard let ctx = CGContext(data: nil, width: w, height: h + header, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h + header))
    func pt(_ p: Vector2) -> CGPoint { CGPoint(x: (p.x - x0) * scale, y: (p.y - y0) * scale) }
    func rect(_ r: BoardRect) -> CGRect { CGRect(x: (r.x - x0) * scale, y: (r.y - y0) * scale, width: r.width * scale, height: r.height * scale) }
    ctx.saveGState(); ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: h))
    for c in ceiling { ctx.setFillColor(CGColor(red: 0.8, green: 0.8, blue: 0.8, alpha: 1)); ctx.fill(rect(c.frame)) }
    ctx.setFillColor(CGColor(red: 0.62, green: 0.62, blue: 0.62, alpha: 1)); ctx.fill(rect(window))
    for b in f.metadata.balloons {
        ctx.beginPath()
        var k = 0
        for n in b.loopSizes {
            for i in 0..<n { let v = b.vertices[k + i]; let q = pt(Vector2(x: Double(v.x), y: Double(v.y)))
                if i == 0 { ctx.move(to: q) } else { ctx.addLine(to: q) } }
            ctx.closePath(); k += n
        }
        let c: CGColor = b.shape == .round ? CGColor(red: 0.2, green: 0.35, blue: 0.95, alpha: 0.45) : CGColor(red: 0.95, green: 0.2, blue: 0.2, alpha: 0.45)
        ctx.setFillColor(c); ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.85)); ctx.setLineWidth(1.2)
        ctx.drawPath(using: .eoFillStroke)
    }
    ctx.restoreGState()
    ctx.setFillColor(CGColor(red: 0.12, green: 0.12, blue: 0.12, alpha: 1)); ctx.fill(CGRect(x: 0, y: h, width: w, height: header))
    if jumpPt > 10 { lastPop = (30, jumpPt) } else if lastPop.frames > 0 { lastPop.frames -= 1 }
    func text(_ s: String, _ x: Double, _ y: Double, _ size: Double, _ color: CGColor) {
        let font = CTFontCreateWithName("PingFang SC" as CFString, size, nil)
        let attr = NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color])
        ctx.textPosition = CGPoint(x: x, y: y); CTLineDraw(CTLineCreateWithAttributedString(attr), ctx)
    }
    let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    text(videoLabel, 10, Double(h) + 14, 17, white)
    text(String(format: "t=%.2f s   重叠 %4.0f pt²", time, overlapPt2), Double(w) - 330, Double(h) + 14, 15,
         overlapPt2 > 50 ? CGColor(red: 1, green: 0.75, blue: 0.3, alpha: 1) : white)
    if lastPop.frames > 0 { text(String(format: "单帧跳动 %.0f pt", lastPop.size), Double(w) - 120, Double(h) + 14, 15, CGColor(red: 1, green: 0.3, blue: 0.3, alpha: 1)) }
    videoFrame += 1
    guard let img = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(dir.appendingPathComponent(String(format: "%04d.png", videoFrame)) as CFURL,
        UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
}
// Seam roughness: for every outer-loop vertex touching the peer (inside it or
// within 3 mm of its outer loop), the signed distance s_i of the vertex from
// the chord of its two neighbours is a local curvature; a smooth seam keeps s
// nearly constant, zigzag teeth alternate it. jag_i = |s_i - (s_{i-1}+s_{i+1})/2|.
// Hole loops (Donut) are measured over all their vertices. Hold phase only.
var seamJag = (sum: 0.0, n: 0, max: 0.0), holeJag = (sum: 0.0, n: 0, max: 0.0)
let outlineDump = ProcessInfo.processInfo.environment["BS_OUTLINES"]
var outlineText = ""
func loops(_ b: BalloonSnapshot) -> [[Vector2]] {
    var k = 0
    return b.loopSizes.map { n in defer { k += n }; return (0..<n).map { Vector2(x: Double(b.vertices[k + $0].x), y: Double(b.vertices[k + $0].y)) } }
}
func signedChord(_ l: [Vector2], _ i: Int) -> Double {
    let a = l[(i + l.count - 1) % l.count], b = l[(i + 1) % l.count], c = b - a
    let len = c.length
    return len > 1e-12 ? (c.x * (l[i].y - a.y) - c.y * (l[i].x - a.x)) / len : 0
}
func jag(_ l: [Vector2], _ i: Int) -> Double {
    let n = l.count
    return abs(signedChord(l, i) - 0.5 * (signedChord(l, (i + n - 1) % n) + signedChord(l, (i + 1) % n)))
}
func distanceToLoop(_ p: Vector2, _ l: [Vector2]) -> Double {
    var best = Double.infinity
    for i in l.indices { best = min(best, PolygonMath.closestPoint(on: l[i], l[(i + 1) % l.count], to: p).distance(to: p)) }
    return best
}
func measureSeam(_ f: OwnedWorldFrame) {
    let bodies = f.metadata.balloons.filter { donutInPress || pressShape != nil || $0.shape != .donut }
    guard bodies.count == 2, bodies[0].layer == bodies[1].layer else { return }
    let ls = bodies.map(loops)
    for k in 0..<2 {
        let own = ls[k][0], peer = ls[1 - k][0]
        for i in own.indices where inside(own[i], peer) || distanceToLoop(own[i], peer) < 0.003 {
            let j = jag(own, i) * 1000
            seamJag.sum += j; seamJag.n += 1; seamJag.max = max(seamJag.max, j)
        }
        for hole in ls[k].dropFirst() { for i in hole.indices {
            let j = jag(hole, i) * 1000
            holeJag.sum += j; holeJag.n += 1; holeJag.max = max(holeJag.max, j)
        } }
    }
}
var csv = "frame,t,phase,windowMaxX,overlap_m2,overlap_pt2,layers,centroids\n"
var peak = (area: 0.0, frame: -1)
var holdLeft = hold, retractLeft = 2.0, settleLeft = 1.0
var phase = "approach"
var n = 0
var lastCentroids: [Vector2] = []
var maxJump = 0.0
var bigJumps = 0
var lastJump: Double? = nil
var stepTotalMS = 0.0, stepMaxMS = 0.0, cpuTotalMS = 0.0, cpuMaxMS = 0.0
let started = Date()
while true {
    let prev = BoardRect(x: windowX, y: -0.5, width: windowWidth, height: display.height + 1)
    var vx = 0.0
    switch phase {
    case "approach":
        vx = speed; windowX = min(windowX + speed * dt, targetMaxX - windowWidth)
        if windowX + windowWidth >= targetMaxX - 1e-12 { phase = "hold" }
    case "hold":
        holdLeft -= dt; if holdLeft <= 0 { phase = "retract" }
    case "retract":
        vx = -speed; windowX -= speed * dt; retractLeft -= dt; if retractLeft <= 0 { phase = "settle" }
    default:
        settleLeft -= dt
    }
    if phase == "settle" && settleLeft <= 0 { break }
    let win = BoardRect(x: windowX, y: -0.5, width: windowWidth, height: display.height + 1)
    let obstacle = WindowObstacle(id: 1, frame: win, previousFrame: prev, velocity: Vector2(x: vx, y: 0), layer: .normal, cornerRadius: 10 / pointsPerMeter)
    t += dt
    let stepStarted = DispatchTime.now().uptimeNanoseconds, cpuStarted = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    frame = try world.stepOwned(realElapsed: dt, obstacles: snapshot(t, [obstacle]), commands: [], substepsPerFrame: substeps)
    let stepMS = Double(DispatchTime.now().uptimeNanoseconds - stepStarted) / 1e6
    let cpuMS = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpuStarted) / 1e6
    stepTotalMS += stepMS; stepMaxMS = max(stepMaxMS, stepMS)
    cpuTotalMS += cpuMS; cpuMaxMS = max(cpuMaxMS, cpuMS)
    n += 1
    let o = outlines(frame)
    let sameLayer = o.count == 2 && o[0].layer == o[1].layer
    let area = o.count == 2 && sameLayer ? overlap(o[0].outline, o[1].outline) : 0
    let centroids = frame.metadata.balloons.filter { donutInPress || $0.shape != .donut }.map { Vector2(x: Double($0.centroid.x), y: Double($0.centroid.y)) }
    if lastCentroids.count == centroids.count {
        let jump = zip(lastCentroids, centroids).map { ($0 - $1).length }.max() ?? 0
        lastJump = jump
        maxJump = max(maxJump, jump)
        if jump * pointsPerMeter > 10 { bigJumps += 1 }
    }
    lastCentroids = centroids
    if phase == "hold" { measureSeam(frame) }
    if outlineDump != nil {
        for (k, b) in frame.metadata.balloons.enumerated() { for (li, l) in loops(b).enumerated() {
            outlineText += "\(n),\(k),\(li)," + l.map { String(format: "%.6f %.6f", $0.x, $0.y) }.joined(separator: ";") + "\n" } }
    }
    renderVideoFrame(frame, window: win, time: t, overlapPt2: area * pointsPerMeter * pointsPerMeter,
        jumpPt: (lastJump ?? 0) * pointsPerMeter)
    if area > peak.area { peak = (area, n); renderPNG(frame, window: win, name: "peak.png") }
    if phase == "hold" && holdLeft < dt { renderPNG(frame, window: win, name: "hold-end.png") }
    csv += "\(n),\(String(format: "%.4f", t)),\(phase),\(String(format: "%.4f", windowX + windowWidth)),\(area),\(area * pointsPerMeter * pointsPerMeter),\(o.map { $0.layer.rawValue }.joined(separator: "/")),\(centroids.map { String(format: "%.4f:%.4f", $0.x, $0.y) }.joined(separator: " "))\n"
}
renderPNG(frame, window: nil, name: "final.png")
print("frames with a centroid jump > 10 pt: \(bigJumps)")
print(String(format: "seam jag (hold) mean %.3f mm, max %.2f mm over %d contact-vertex samples; hole jag mean %.3f mm, max %.2f mm",
    seamJag.sum / Double(max(seamJag.n, 1)), seamJag.max, seamJag.n, holeJag.sum / Double(max(holeJag.n, 1)), holeJag.max))
if let path = outlineDump { try outlineText.write(toFile: path, atomically: true, encoding: .utf8) }
try csv.write(to: out.appendingPathComponent("frames.csv"), atomically: true, encoding: .utf8)
let finalLayers = outlines(frame).map { $0.layer.rawValue }
print(String(format: "frames %d in %.1f s; peak same-layer overlap %.6f m2 = %.0f pt2 at frame %d; max per-frame centroid jump %.4f m (%.1f pt); final layers %@",
    n, Date().timeIntervalSince(started), peak.area, peak.area * pointsPerMeter * pointsPerMeter, peak.frame, maxJump, maxJump * pointsPerMeter, finalLayers.joined(separator: "/")))
// Thread CPU time is the steadier number on a loaded machine.
print(String(format: "physics step wall %.2f ms/frame mean, %.2f max; thread CPU %.2f ms/frame mean, %.2f max (%d balloons)",
    stepTotalMS / Double(max(n, 1)), stepMaxMS, cpuTotalMS / Double(max(n, 1)), cpuMaxMS, frame.metadata.balloons.count))

// FEEL video frame (shared with probe122): region x 1.2..2.6 m, y 0..1.85 m, filled loops
// (even-odd), floor line, drag cursor, header with label, time, phase and h/w.
func renderFeelFrame(dir: URL, index: Int, label: String, time: Double, phase: String, hw: Double,
                     loops: [([SIMD2<Double>], [Int])], cursor: SIMD2<Double>?) {
    let x0 = 1.2, scale = 300.0, w = 420, h = 556, header = 40
    guard let ctx = CGContext(data: nil, width: w, height: h + header, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h + header))
    func pt(_ p: SIMD2<Double>) -> CGPoint { CGPoint(x: (p.x - x0) * scale, y: p.y * scale) }
    ctx.saveGState(); ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: h))
    ctx.setStrokeColor(CGColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1)); ctx.setLineWidth(1)
    for k in 1..<10 { let y = Double(k) * 0.2 * scale; ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: Double(w), y: y)) }
    ctx.strokePath()
    for (vertices, sizes) in loops {
        ctx.beginPath()
        var k = 0
        for n in sizes {
            for i in 0..<n { let q = pt(vertices[k + i]); if i == 0 { ctx.move(to: q) } else { ctx.addLine(to: q) } }
            ctx.closePath(); k += n
        }
        ctx.setFillColor(CGColor(red: 0.2, green: 0.35, blue: 0.95, alpha: 0.45)); ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.85)); ctx.setLineWidth(1.2)
        ctx.drawPath(using: .eoFillStroke)
    }
    if let c = cursor {
        let q = pt(c)
        ctx.setStrokeColor(CGColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)); ctx.setLineWidth(2)
        ctx.move(to: CGPoint(x: q.x - 8, y: q.y)); ctx.addLine(to: CGPoint(x: q.x + 8, y: q.y))
        ctx.move(to: CGPoint(x: q.x, y: q.y - 8)); ctx.addLine(to: CGPoint(x: q.x, y: q.y + 8)); ctx.strokePath()
    }
    ctx.setFillColor(CGColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: 3))
    ctx.restoreGState()
    ctx.setFillColor(CGColor(red: 0.12, green: 0.12, blue: 0.12, alpha: 1)); ctx.fill(CGRect(x: 0, y: h, width: w, height: header))
    func text(_ s: String, _ x: Double, _ y: Double, _ size: Double) {
        let font = CTFontCreateWithName("PingFang SC" as CFString, size, nil)
        let attr = NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: 1)])
        ctx.textPosition = CGPoint(x: x, y: y); CTLineDraw(CTLineCreateWithAttributedString(attr), ctx)
    }
    text(label, 8, Double(h) + 13, 16)
    text(String(format: "%@  t=%.2f s  h/w %.2f", phase, time, hw), Double(w) - 190, Double(h) + 13, 12)
    guard let img = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(dir.appendingPathComponent(String(format: "%04d.png", index)) as CFURL,
        UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
}

// FEEL: shared analysis, given per-frame samples (t, centroid, outline) and the drag cursor.
struct FeelSample { let t: Double; let c: SIMD2<Double>; let h: Double; let w: Double; let ymin: Double }
func feelReport(_ name: String, drop: [FeelSample], drag: [FeelSample], cursor: [Double], moveEnd: Int, release: Int) {
    let ys = drop.map { $0.c.y }
    let rest = ys.suffix(30).reduce(0, +) / 30
    print(name, "y every 0.25 s:", stride(from: 0, to: ys.count, by: 15).map { String(format: "%.2f", ys[$0]) }.joined(separator: " "))
    print(name, "w every 0.5 s:", stride(from: 0, to: drop.count, by: 30).map { String(format: "%.3f", drop[$0].w) }.joined(separator: " "))
    let contact = ys.firstIndex { $0 < rest + 0.02 } ?? 0
    var minima: [Int] = [contact], maxima: [Int] = []
    for i in max(contact, 1)..<(ys.count - 1) where ys[i] > ys[i - 1] && ys[i] >= ys[i + 1] { maxima.append(i) }
    let bounces = maxima.map { ys[$0] - rest }.filter { $0 > 0.002 }
    var settle = drop.count
    for i in stride(from: drop.count - 1, through: 0, by: -1) { if abs(ys[i] - rest) > 0.002 { settle = i + 1; break } }
    let squash = drop.map { $0.h / max($0.w, 1e-9) }.min() ?? 0
    let lags = (0..<moveEnd).map { cursor[$0] - drag[$0].c.x }
    let stopX = cursor[moveEnd - 1]
    let overshoot = (moveEnd..<release).map { drag[$0].c.x - stopX }.max() ?? 0
    let holdRest = drag[release - 1].c.x
    var dragSettle = release
    for i in stride(from: release - 1, through: moveEnd, by: -1) { if abs(drag[i].c.x - holdRest) > 0.002 { dragSettle = i + 1; break } }
    print(String(format: "%@ drop: first floor contact %.2f s, rebound heights %@ mm, settle %.2f s, min h/w %.3f | drag: lag mean %.1f max %.1f mm, overshoot %.1f mm, settle after stop %.2f s, swing after release %.1f mm",
        name, minima.first.map { drop[$0].t } ?? -1, bounces.prefix(4).map { String(format: "%.1f", $0 * 1000) }.joined(separator: ","),
        drop[min(settle, drop.count - 1)].t, squash,
        lags.reduce(0, +) / Double(max(lags.count, 1)) * 1000, (lags.max() ?? 0) * 1000, overshoot * 1000,
        drag[min(dragSettle, drag.count - 1)].t - drag[moveEnd].t,
        ((release..<drag.count).map { abs(drag[$0].c.x - holdRest) }.max() ?? 0) * 1000))
    // Like-for-like landing: the values above are relative to the final rest, which is
    // lying on its side once the balloon tips over (min h/w then reads the tip, not the
    // impact). Floor contact = outline within 1 mm of the floor; hops = floor clearance.
    let live = Array(drop.dropFirst(3))
    guard let first = live.firstIndex(where: { $0.ymin < 0.001 }), first >= 6 else { return }
    var end = first; while end < live.count && live[end].ymin < 0.001 { end += 1 }
    var hops: [Double] = [], k = end
    while k < live.count {
        var j = k; while j < live.count && live[j].ymin >= 0.001 { j += 1 }
        if j > k { hops.append(live[k..<j].map(\.ymin).max()!) }
        while j < live.count && live[j].ymin < 0.001 { j += 1 }
        k = j
    }
    let free = live[first - 6], dtf = live[1].t - live[0].t
    let tip = live.firstIndex(where: { $0.h < $0.w }).map { String(format: "%.2f s after first contact", live[$0].t - live[first].t) } ?? "no"
    print(String(format: "%@ landing: impact %.2f m/s, first contact %.3f s, height compression %.1f mm (h %.3f -> %.3f), width change %+.1f mm, floor-clearance hops %@ mm, lies on its side: %@",
        name, (live[first - 2].c.y - live[first - 1].c.y) / dtf, Double(end - first) * dtf,
        (free.h - live[first...min(end, live.count - 1)].map(\.h).min()!) * 1000, free.h, live[first...min(end, live.count - 1)].map(\.h).min()!,
        (live[first...min(end, live.count - 1)].map(\.w).max()! - free.w) * 1000,
        hops.prefix(4).map { String(format: "%.1f", $0 * 1000) }.joined(separator: ","), tip))
}
