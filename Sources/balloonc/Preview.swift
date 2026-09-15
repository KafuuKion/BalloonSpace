import Foundation
import CoreGraphics
import CoreText
import ImageIO
import BalloonCore
import BalloonMeshKit

/// 预览PNG（供美术审阅）：区域划分图与三帧形态图。CoreGraphics位图，坐标按包围盒适配。
enum Preview {
    static let palette: [(Double, Double, Double)] = [(0.55, 0.80, 0.95), (0.95, 0.72, 0.80), (0.80, 0.90, 0.60), (0.98, 0.85, 0.55),
                                                       (0.75, 0.70, 0.95), (0.60, 0.90, 0.85)]

    static func makeContext(width: Int, height: Int) -> CGContext? {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx?.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx
    }

    static func write(_ ctx: CGContext, to url: URL) throws {
        guard let image = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
            throw NSError(domain: "balloonc", code: 3, userInfo: [NSLocalizedDescriptionKey: "cannot create PNG \(url.path)"])
        }
        CGImageDestinationAddImage(dest, image, nil)
        if !CGImageDestinationFinalize(dest) { throw NSError(domain: "balloonc", code: 4, userInfo: [NSLocalizedDescriptionKey: "PNG finalize failed"]) }
    }

    /// 把一组米制点映射到画布：统一缩放使`bounds`落进画布留边。
    struct Mapper {
        var scale: Double
        var offset: Vector2
        func map(_ p: Vector2) -> CGPoint { CGPoint(x: (p.x - offset.x) * scale, y: (p.y - offset.y) * scale) }
        static func fit(_ bounds: BoardRect, width: Int, height: Int, margin: Double = 30) -> Mapper {
            let s = min((Double(width) - 2 * margin) / max(bounds.width, 1e-9), (Double(height) - 2 * margin) / max(bounds.height, 1e-9))
            let cx = bounds.minX + bounds.width / 2, cy = bounds.minY + bounds.height / 2
            return Mapper(scale: s, offset: Vector2(x: cx - Double(width) / 2 / s, y: cy - Double(height) / 2 / s))
        }
    }

    static func bounds(_ pts: [Vector2]) -> BoardRect {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for p in pts { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        return BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    static func polygon(_ ctx: CGContext, _ pts: [CGPoint]) {
        guard let first = pts.first else { return }
        ctx.beginPath()
        ctx.move(to: first)
        for p in pts.dropFirst() { ctx.addLine(to: p) }
        ctx.closePath()
    }

    /// 区域划分图：腔按色块、喉道灰、气嘴红，膜边黑线，顶点编号每8个标一次，骨架脚点小点。
    static func regions(plan: RegionPlan, to url: URL) throws {
        let w = 1200, h = 1200
        guard let ctx = makeContext(width: w, height: h) else { return }
        let m = Mapper.fit(bounds(plan.positions), width: w, height: h)
        for (i, ch) in plan.chambers.enumerated() {
            let c = palette[i % palette.count]
            ctx.setFillColor(CGColor(red: c.0, green: c.1, blue: c.2, alpha: 0.85))
            polygon(ctx, ch.vertexIDs.map { m.map(plan.positions[$0]) })
            ctx.fillPath()
        }
        for th in plan.throats {
            ctx.setFillColor(th.isNozzle ? CGColor(red: 0.9, green: 0.3, blue: 0.3, alpha: 0.85) : CGColor(red: 0.6, green: 0.6, blue: 0.6, alpha: 0.85))
            polygon(ctx, th.vertexIDs.map { m.map(plan.positions[$0]) })
            ctx.fillPath()
        }
        ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        ctx.setLineWidth(1.5)
        for lp in plan.loops {
            polygon(ctx, (0..<lp.count).map { m.map(plan.positions[lp.start + $0]) })
            ctx.strokePath()
        }
        ctx.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.6, alpha: 0.9))
        for f in plan.skeletonFeet {
            let p = m.map(f)
            ctx.fillEllipse(in: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3))
        }
        // 顶点编号
        for i in stride(from: 0, to: plan.positions.count, by: 8) {
            let p = m.map(plan.positions[i])
            drawLabel(ctx, "\(i)", at: CGPoint(x: p.x + 4, y: p.y + 4))
        }
        drawLabel(ctx, "regions: chambers=\(plan.chambers.count) throats=\(plan.throats.count - 1) nozzle=\(plan.nozzle.vertices)", at: CGPoint(x: 10, y: Double(h) - 20))
        try write(ctx, to: url)
    }

    /// 单帧形态图（三帧用同一比例：由调用方传入bounds）。
    static func keyframe(_ pts: [Vector2], plan: RegionPlan, bounds b: BoardRect, label: String, to url: URL) throws {
        let w = 1200, h = 1200
        guard let ctx = makeContext(width: w, height: h) else { return }
        let m = Mapper.fit(b, width: w, height: h)
        for (i, ch) in plan.chambers.enumerated() {
            let c = palette[i % palette.count]
            ctx.setFillColor(CGColor(red: c.0, green: c.1, blue: c.2, alpha: 0.7))
            polygon(ctx, ch.vertexIDs.map { m.map(pts[$0]) })
            ctx.fillPath()
        }
        for th in plan.throats {
            ctx.setFillColor(th.isNozzle ? CGColor(red: 0.9, green: 0.3, blue: 0.3, alpha: 0.7) : CGColor(red: 0.6, green: 0.6, blue: 0.6, alpha: 0.7))
            polygon(ctx, th.vertexIDs.map { m.map(pts[$0]) })
            ctx.fillPath()
        }
        ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        ctx.setLineWidth(1.5)
        for lp in plan.loops {
            polygon(ctx, (0..<lp.count).map { m.map(pts[lp.start + $0]) })
            ctx.strokePath()
        }
        // 标准形态轮廓作为参考（虚线）
        ctx.setStrokeColor(CGColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 0.6))
        ctx.setLineDash(phase: 0, lengths: [4, 4])
        for lp in plan.loops {
            polygon(ctx, (0..<lp.count).map { m.map(plan.positions[lp.start + $0]) })
            ctx.strokePath()
        }
        ctx.setLineDash(phase: 0, lengths: [])
        drawLabel(ctx, label, at: CGPoint(x: 10, y: Double(h) - 20))
        try write(ctx, to: url)
    }

    static func drawLabel(_ ctx: CGContext, _ text: String, at p: CGPoint) {
        let attrs: [CFString: Any] = [kCTFontAttributeName: CTFontCreateWithName("Helvetica" as CFString, 12, nil),
                                      kCTForegroundColorAttributeName: CGColor(red: 0, green: 0, blue: 0, alpha: 1)]
        let str = CFAttributedStringCreate(nil, text as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(str)
        ctx.textPosition = p
        CTLineDraw(line, ctx)
    }
}
