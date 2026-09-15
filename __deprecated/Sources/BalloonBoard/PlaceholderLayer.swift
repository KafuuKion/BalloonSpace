// Metal渲染管线（P3外围，2026-09-15）接入前的CoreGraphics占位绘制，已由`BalloonRenderer`取代。
// 保留原因：项目规范要求删除即归档；若将来需要一个不依赖Metal的退路，可从这里取回。
// 原位置：Sources/BalloonBoard/LayerManager.swift

import AppKit
import QuartzCore
import BalloonCore

extension LayerManagerArchive {
    private final class PlaceholderLayer: CALayer {
        var buffers: [BalloonMeshBuffers] = []
        var polygons: [(points: [NSPoint], color: NSColor, alpha: CGFloat)] = []
        var connections: [(NSPoint, NSPoint)] = []

        override func draw(in ctx: CGContext) {
            ctx.setLineJoin(.round)
            for poly in polygons where poly.points.count >= 3 {
                ctx.beginPath()
                ctx.move(to: poly.points[0])
                for p in poly.points.dropFirst() { ctx.addLine(to: p) }
                ctx.closePath()
                ctx.setFillColor(poly.color.withAlphaComponent(poly.alpha).cgColor)
                ctx.fillPath()
                ctx.beginPath()
                ctx.move(to: poly.points[0])
                for p in poly.points.dropFirst() { ctx.addLine(to: p) }
                ctx.closePath()
                ctx.setStrokeColor(poly.color.blended(withFraction: 0.35, of: .black)?.withAlphaComponent(0.9).cgColor ?? NSColor.black.cgColor)
                ctx.setLineWidth(1.5)
                ctx.strokePath()
            }
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.7).cgColor)
            ctx.setLineWidth(1.2)
            for (a, b) in connections {
                ctx.beginPath()
                ctx.move(to: a)
                ctx.addLine(to: b)
                ctx.strokePath()
            }
        }
    }

}

enum LayerManagerArchive {}
