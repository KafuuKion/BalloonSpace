import Foundation
import CoreGraphics
import ImageIO
import BalloonCore

/// 运行时形态与关键形态的对照预览（决策79验收用）：把气球在产品路径（`PhysicsWorld`，含膜跨度与弯曲约束）上
/// 稳定下来的轮廓，与资产里的关键形态轮廓叠在一起画，供需求方判断三个关键状态是否仍然符合预期。
/// 关键形态本身由资产管线生成，不受膜约束影响（`SolverOptions.membraneBendingScale`默认0），因此`preview/`下的图不变；
/// 这里画的是运行时的样子。
enum RuntimePreview {
    struct Sample {
        var label: String
        var runtime: [Vector2]
        var keyframe: [Vector2]
        var rms: Double
        var worst: Double
        var runtimeExtent: Double
        var keyframeExtent: Double
    }

    /// 让气球在无重力、无漏气的世界里稳定到三个状态，返回对齐后的轮廓对照。
    static func samples(asset: BalloonMeshAsset) throws -> [Sample] {
        guard let shape = BalloonShape(rawValue: asset.shape) else { return [] }
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))],
                                         windows: [])
        let dt = 1.0 / 60.0
        var snapshot = try world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.registerMesh(asset), .addBalloon(shape: shape, color: .ice, count: 1)])
        for _ in 0..<240 { snapshot = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        guard let id = snapshot.balloons.first?.id else { return [] }

        func settle(_ mode: InflateMode?, frames: Int) throws {
            var commands: [WorldCommand] = mode.map { [.tieNozzle(id: id), .inflate(id: id, mode: $0, cursor: nil)] } ?? []
            for _ in 0..<frames {
                _ = try world.step(realElapsed: dt, obstacles: obstacles, commands: commands)
                commands = []
            }
        }
        func capture(_ label: String, _ keyframe: [Vector2]) -> Sample? {
            guard let body = world.debugBody(of: id) else { return nil }
            return align(label: label, runtime: body.positions, keyframe: keyframe)
        }

        var out: [Sample] = []
        if let s = capture("standard", asset.keyframes.standard) { out.append(s) }
        try settle(.toMax, frames: 480)
        if let s = capture("max", asset.keyframes.max) { out.append(s) }
        try settle(.toEmpty, frames: 480)
        if let s = capture("deflated", asset.keyframes.deflated) { out.append(s) }
        return out
    }

    /// 平移与旋转对齐（气球在世界里会漂移与转动，形态差异才是要看的）。
    static func align(label: String, runtime: [Vector2], keyframe: [Vector2]) -> Sample {
        let n = min(runtime.count, keyframe.count)
        var cp = Vector2.zero, cg = Vector2.zero
        for i in 0..<n { cp += runtime[i]; cg += keyframe[i] }
        cp *= 1.0 / Double(n)
        cg *= 1.0 / Double(n)
        var a11 = 0.0, a12 = 0.0, a21 = 0.0, a22 = 0.0
        for i in 0..<n {
            let p = runtime[i] - cp, q = keyframe[i] - cg
            a11 += p.x * q.x; a12 += p.x * q.y; a21 += p.y * q.x; a22 += p.y * q.y
        }
        let ang = atan2(a21 - a12, a11 + a22)
        let cs = cos(ang), sn = sin(ang)
        var alignedRuntime: [Vector2] = []
        var alignedKey: [Vector2] = []
        var rms = 0.0, worst = 0.0, extentP = 0.0, extentG = 0.0
        for i in 0..<n {
            // 把关键形态旋到运行时的朝向上，两者都以各自质心为原点
            let q = keyframe[i] - cg
            let g = Vector2(x: cs * q.x - sn * q.y, y: sn * q.x + cs * q.y)
            let p = runtime[i] - cp
            alignedRuntime.append(p)
            alignedKey.append(g)
            let d = (p - g).length
            rms += d * d
            worst = max(worst, d)
            extentP = max(extentP, p.length)
            extentG = max(extentG, g.length)
        }
        return Sample(label: label, runtime: alignedRuntime, keyframe: alignedKey,
                      rms: (rms / Double(n)).squareRoot(), worst: worst,
                      runtimeExtent: extentP, keyframeExtent: extentG)
    }

    /// 画一张对照图：关键形态填充为浅灰、运行时形态描边为蓝，右下角标注偏离。
    static func render(_ sample: Sample, shape: String, loops: [Int], to url: URL) throws {
        let w = 1000, h = 1000
        guard let ctx = Preview.makeContext(width: w, height: h) else { return }
        var bounds = BoardRect(x: 0, y: 0, width: 0, height: 0)
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for p in sample.runtime + sample.keyframe {
            minX = min(minX, p.x); minY = min(minY, p.y); maxX = max(maxX, p.x); maxY = max(maxY, p.y)
        }
        bounds = BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        let m = Preview.Mapper.fit(bounds, width: w, height: h, margin: 60)

        func path(_ pts: [Vector2]) {
            var start = 0
            for count in loops where count > 2 {
                ctx.beginPath()
                ctx.move(to: m.map(pts[start]))
                for k in 1..<count { ctx.addLine(to: m.map(pts[start + k])) }
                ctx.closePath()
                ctx.drawPath(using: .fillStroke)
                start += count
            }
        }
        // 关键形态：浅灰填充
        ctx.setFillColor(CGColor(red: 0.85, green: 0.85, blue: 0.87, alpha: 1))
        ctx.setStrokeColor(CGColor(red: 0.55, green: 0.55, blue: 0.58, alpha: 1))
        ctx.setLineWidth(2)
        path(sample.keyframe)
        // 运行时形态：蓝色描边
        ctx.setFillColor(CGColor(red: 0.25, green: 0.5, blue: 0.9, alpha: 0.18))
        ctx.setStrokeColor(CGColor(red: 0.15, green: 0.4, blue: 0.85, alpha: 1))
        ctx.setLineWidth(3)
        path(sample.runtime)

        let text = String(format: "%@ %@  灰=关键形态 蓝=运行时  RMS %.2f mm  最大 %.2f mm  外接半径 %.1f→%.1f mm",
                          shape, sample.label, sample.rms * 1000, sample.worst * 1000,
                          sample.keyframeExtent * 1000, sample.runtimeExtent * 1000)
        Preview.drawLabel(ctx, text, at: CGPoint(x: 24, y: 24))
        try Preview.write(ctx, to: url)
    }
}
