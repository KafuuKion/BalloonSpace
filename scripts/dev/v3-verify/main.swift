import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
import BalloonCore
import BalloonMeshKit
import BalloonSolverV3

// MARK: - CLI Entrypoint

@main
struct V3VerifyTool {
    static func main() throws {
        let args = CommandLine.arguments
        if args.contains("--rebuild-interiors") {
            try runRebuildV2Interiors()
        } else if args.contains("--qa-verify") {
            try runQAVerify()
        } else if args.contains("--phase5") {
            try runPhase5()
        } else if args.contains("--phase2") {
            try runPhase2()
        } else if args.contains("--phase1") {
            try runPhase1()
        } else {
            print("Usage: v3-verify [--phase1 | --phase2 | --phase5 | --qa-verify | --rebuild-interiors]")
        }
    }
}

private func runRebuildV2Interiors() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: fm.currentDirectoryPath)
    let dir = root.appendingPathComponent("Resources/meshes-v2")
    let shapes = ["round", "donut", "heart", "bunny", "rabbit-cookie", "notes", "treble"]
    for sh in shapes {
        let url = dir.appendingPathComponent("\(sh).balloonmesh2")
        var v2 = try BalloonMeshAssetV2.load(Data(contentsOf: url))
        let std = v2.referenceOutlines.standard
        let rebuilt = try Triangulator.buildV2(positions: std, loops: v2.loops)
        var negW = 0
        var maxRepro = 0.0
        for (ii, w) in rebuilt.meanValueWeights.enumerated() {
            var p = Vector2.zero
            for (idx, wt) in zip(w.indices, w.weights) {
                if wt < -1e-9 { negW += 1 }
                p += std[idx] * wt
            }
            maxRepro = max(maxRepro, p.distance(to: rebuilt.interiorPoints[ii]))
        }
        let allV = std + rebuilt.interiorPoints
        var minTri = Double.infinity
        for t in rebuilt.triangles {
            let a = 0.5 * (allV[t[1]] - allV[t[0]]).cross(allV[t[2]] - allV[t[0]])
            if a < minTri { minTri = a }
        }
        precondition(negW == 0, "\(sh) negative harmonic weights: \(negW)")
        precondition(minTri > 0, "\(sh) inverted triangle: \(minTri)")
        v2.interior = rebuilt
        v2.uvCentroid = BalloonMeshAssetV2.areaWeightedUVCentroid(standardPositions: std, loops: v2.loops)
        try v2.jsonData().write(to: url, options: .atomic)
        print(String(format: "Rebuilt %@: intPts=%3d tris=%4d negW=%d maxRepro=%.2e minTri=%.2e",
                     sh, rebuilt.interiorPoints.count, rebuilt.triangles.count, negW, maxRepro, minTri))
    }
}

// MARK: - Phase 1 Verification, Asset Generation & Rendering

private struct FamilySource {
    let name: String
    let path: String
}

private let allFamilies: [FamilySource] = [
    FamilySource(name: "round", path: "Resources/NC7/assets/round.nc7geometry.json"),
    FamilySource(name: "heart", path: "Resources/NC7/assets/heart.nc7geometry.json"),
    FamilySource(name: "bunny", path: "Resources/NC7/assets/bunny.nc7geometry.json"),
    FamilySource(name: "notes", path: "Resources/NC7/assets/notes.nc7geometry.json"),
    FamilySource(name: "rabbit-cookie", path: "Resources/NC7/assets/rabbit-cookie.nc7geometry.json"),
    FamilySource(name: "donut", path: "Resources/R141Owned/donut.nc7geometry.json"),
    FamilySource(name: "treble", path: "Resources/R141Owned/treble.nc7geometry.json"),
]

private struct NC7RawEnvelope: Decodable {
    let family: String
    let geometry_payload: BalloonMeshAsset
}

private struct FamilyMetrics {
    let name: String
    let oldVerts: Int
    let v2Verts: Int
    let oldIntPts: Int
    let v2IntPts: Int
    let v2Tris: Int
    let oldOuterMinMM: Double
    let v2OuterMinMM: Double
    let oldHoleMinMM: Double?
    let v2HoleMinMM: Double?
    let oldAdjRatio: Double
    let v2AdjRatio: Double
    let v2HoleAdjRatio: Double?
    let v2NeckMaxTurnDeg: Double
    let oldNegWeights: Int
    let v2NegWeights: Int
    let v2MaxWeightSumErr: Double
    let v2MaxReproErr: Double
    let v2InvertedTris: Int
    let v2LegacyAreaTableOK: Bool
    let uvShift: Double
    let centerlineCount: Int
}

private func runPhase1() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: fm.currentDirectoryPath)
    let outDir = root.appendingPathComponent("Resources/meshes-v2")
    try fm.createDirectory(at: outDir, withIntermediateDirectories: true)

    let tmpBase = ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp"
    let artifactDir = URL(fileURLWithPath: tmpBase).appendingPathComponent("balloonspace-phase1-verify")
    try fm.createDirectory(at: artifactDir, withIntermediateDirectories: true)

    var pairs: [(raw: BalloonMeshAsset, v2: BalloonMeshAssetV2, metrics: FamilyMetrics)] = []
    var allPassed = true

    print("=== Phase 1: Unified 7-Family Resample + Positive Harmonic InteriorMesh ===")
    func pad(_ s: String, _ w: Int) -> String { s.count >= w ? s : s + String(repeating: " ", count: w - s.count) }
    print("\(pad("Family", 14)) | \(pad("V(old/v2)", 9)) | \(pad("Int(o/v2)", 11)) | \(pad("MinE_mm", 11)) | \(pad("AdjRatio", 10)) | \(pad("NeckDeg", 8)) | \(pad("NegW(o/v)", 9)) | \(pad("ReproErr", 10)) | LegacyTbl")
    print(String(repeating: "-", count: 116))

    for fam in allFamilies {
        let url = root.appendingPathComponent(fam.path)
        let data = try Data(contentsOf: url)
        let env = try JSONDecoder().decode(NC7RawEnvelope.self, from: data)
        let raw = env.geometry_payload
        let v2 = try SmoothAssetResampler.resample(rawAsset: raw, shapeOverride: fam.name)

        let v2URL = outDir.appendingPathComponent("\(fam.name).balloonmesh2")
        try v2.jsonData(prettyPrinted: false).write(to: v2URL)

        let m = evaluateMetrics(name: fam.name, raw: raw, v2: v2)
        pairs.append((raw, v2, m))

        let holeOK = (m.v2HoleMinMM ?? 1.0) >= 0.40 && (m.v2HoleAdjRatio ?? 1.0) <= 1.20
        let passed = m.v2OuterMinMM >= 0.40 &&
            holeOK &&
            m.v2AdjRatio <= 1.20 &&
            m.v2NeckMaxTurnDeg <= 15.0 &&
            m.v2NegWeights == 0 &&
            m.v2MaxWeightSumErr < 1e-6 &&
            m.v2MaxReproErr < 1e-4 &&
            m.v2InvertedTris == 0 &&
            m.v2LegacyAreaTableOK
        if !passed { allPassed = false }

        let holeSuffix = m.v2HoleMinMM.map { String(format: "/%.2f", $0) } ?? ""
        let minEStr = String(format: "%.2f%@", m.v2OuterMinMM, holeSuffix)
        let rowStr = "\(pad(m.name, 14)) | " +
            String(format: "%4d/%4d | %5d/%5d | ", m.oldVerts, m.v2Verts, m.oldIntPts, m.v2IntPts) +
            "\(pad(minEStr, 11)) | " +
            String(format: "%4.2f->%4.2f | %6.2f° | %5d/%3d | %10.2e | ",
                   m.oldAdjRatio, m.v2AdjRatio, m.v2NeckMaxTurnDeg, m.oldNegWeights, m.v2NegWeights, m.v2MaxReproErr) +
            (m.v2LegacyAreaTableOK ? "OK" : "FAIL") +
            String(format: " (uvΔ=%.3f, cl=%d)", m.uvShift, m.centerlineCount)
        print(rowStr)
    }

    let contourPNG = artifactDir.appendingPathComponent("phase1-all7-contours.png")
    let interiorPNG = artifactDir.appendingPathComponent("phase1-all7-interior-mesh.png")
    let morphMP4 = artifactDir.appendingPathComponent("phase1-7family-morph.mp4")

    try renderContoursProofSheet(pairs: pairs, outURL: contourPNG)
    try renderInteriorMeshProofSheet(pairs: pairs, outURL: interiorPNG)
    try renderMorphVideo(pairs: pairs, outURL: morphMP4)

    print("\nArtifacts:")
    print("  Contours PNG : \(contourPNG.path)")
    print("  Interior PNG : \(interiorPNG.path)")
    print("  Morph MP4    : \(morphMP4.path)")

    if !allPassed {
        fputs("ERROR: One or more Phase 1 invariants failed!\n", stderr)
        exit(1)
    }
    print("ALL PHASE 1 INVARIANTS PASSED!")
}

private func evaluateMetrics(name: String, raw: BalloonMeshAsset, v2: BalloonMeshAssetV2) -> FamilyMetrics {
    let oldOC = raw.loops[0].count
    let oldLens = BalloonMeshAssetV2.computeEdgeLengths(positions: raw.keyframes.deflated, loops: raw.loops)
    let oldOuterMinMM = (oldLens[0..<oldOC].min() ?? 0.0) * 1000.0
    var oldHoleMinMM: Double? = nil
    if raw.loops.count > 1 {
        let hStart = raw.loops[1].start
        let hEnd = hStart + raw.loops[1].count
        oldHoleMinMM = (oldLens[hStart..<hEnd].min() ?? 0.0) * 1000.0
    }
    var oldAdj = 1.0
    for i in 3..<(oldOC - 4) {
        let a = oldLens[i], b = oldLens[i + 1]
        oldAdj = max(oldAdj, max(a / max(b, 1e-12), b / max(a, 1e-12)))
    }
    var oldNegW = 0
    for row in raw.interior.meanValueWeights {
        for wt in row.weights where wt < 0 { oldNegW += 1 }
    }

    let v2OC = v2.loops[0].count
    let v2Lens = v2.restEdgeLengths
    let v2OuterMinMM = (v2Lens[3..<(v2OC - 3)].min() ?? 0.0) * 1000.0
    var v2HoleMinMM: Double? = nil
    var v2HoleAdj: Double? = nil
    if v2.loops.count > 1 {
        let hs = v2.loops[1].start, hc = v2.loops[1].count
        let hSlice = Array(v2Lens[hs..<(hs + hc)])
        v2HoleMinMM = (hSlice.min() ?? 0.0) * 1000.0
        var hr = 1.0
        for k in 0..<hc {
            let a = hSlice[k], b = hSlice[(k + 1) % hc]
            hr = max(hr, max(a / max(b, 1e-12), b / max(a, 1e-12)))
        }
        v2HoleAdj = hr
    }
    var v2Adj = 1.0
    for i in 3..<(v2OC - 4) {
        if v2.designCornerMask[i] || v2.designCornerMask[i + 1] {
            // Check edge ratio along non-knot smooth sections too (j=3..oc-4 overall)
        }
        let a = v2Lens[i], b = v2Lens[i + 1]
        v2Adj = max(v2Adj, max(a / max(b, 1e-12), b / max(a, 1e-12)))
    }

    // Max non-corner turning angle in neck/shoulder zone across deflated/standard/max (vertices 4..v2OC-5 where !designCornerMask)
    var maxNeckTurnDeg = 0.0
    for pose in [v2.referenceOutlines.deflated, v2.referenceOutlines.standard, v2.referenceOutlines.max] {
        for i in 4..<(v2OC - 4) where !v2.designCornerMask[i] {
            let em = pose[i] - pose[i - 1]
            let ep = pose[i + 1] - pose[i]
            let deg = abs(atan2(em.cross(ep), em.dot(ep)) * 180.0 / Double.pi)
            // Check neck-shoulder region specifically (first/last 18% of outer vertices, excluding body lobes)
            if i < (v2OC / 6) || i > (v2OC - v2OC / 6) {
                maxNeckTurnDeg = max(maxNeckTurnDeg, deg)
            }
        }
    }

    // Interior harmonic quality
    var v2NegW = 0
    var maxSumErr = 0.0
    var maxReproErr = 0.0
    let std = v2.referenceOutlines.standard
    for (ii, row) in v2.interior.meanValueWeights.enumerated() {
        var s = 0.0
        var recon = Vector2.zero
        for (idx, wt) in zip(row.indices, row.weights) {
            if wt < -1e-12 { v2NegW += 1 }
            s += wt
            recon += std[idx] * wt
        }
        maxSumErr = max(maxSumErr, abs(s - 1.0))
        maxReproErr = max(maxReproErr, recon.distance(to: v2.interior.interiorPoints[ii]))
    }

    let allStd = std + v2.interior.interiorPoints
    var inverted = 0
    for t in v2.interior.triangles {
        let a = allStd[t[0]], b = allStd[t[1]], c = allStd[t[2]]
        if (b - a).cross(c - a) <= 0 { inverted += 1 }
    }

    let legacy = v2.toLegacyAsset()
    var tblOK = legacy.areaTables.count == 2
    for tbl in legacy.areaTables {
        for k in 1..<tbl.values.count where tbl.values[k] <= tbl.values[k - 1] { tblOK = false }
    }
    let defNet = abs(BalloonMeshAssetV2.netSignedArea(positions: v2.referenceOutlines.deflated, loops: v2.loops))
    let maxNet = abs(BalloonMeshAssetV2.netSignedArea(positions: v2.referenceOutlines.max, loops: v2.loops))
    let sum0 = legacy.areaTables.reduce(0.0) { $0 + ($1.values.first ?? 0.0) }
    let sum1 = legacy.areaTables.reduce(0.0) { $0 + ($1.values.last ?? 0.0) }
    if abs(sum0 - defNet) > 1e-4 || abs(sum1 - maxNet) > 1e-4 { tblOK = false }

    let uvShift = raw.uvCentroid.distance(to: v2.uvCentroid)

    return FamilyMetrics(
        name: name,
        oldVerts: raw.vertexCount,
        v2Verts: v2.vertexCount,
        oldIntPts: raw.interior.interiorPoints.count,
        v2IntPts: v2.interior.interiorPoints.count,
        v2Tris: v2.interior.triangles.count,
        oldOuterMinMM: oldOuterMinMM,
        v2OuterMinMM: v2OuterMinMM,
        oldHoleMinMM: oldHoleMinMM,
        v2HoleMinMM: v2HoleMinMM,
        oldAdjRatio: oldAdj,
        v2AdjRatio: v2Adj,
        v2HoleAdjRatio: v2HoleAdj,
        v2NeckMaxTurnDeg: maxNeckTurnDeg,
        oldNegWeights: oldNegW,
        v2NegWeights: v2NegW,
        v2MaxWeightSumErr: maxSumErr,
        v2MaxReproErr: maxReproErr,
        v2InvertedTris: inverted,
        v2LegacyAreaTableOK: tblOK,
        uvShift: uvShift,
        centerlineCount: v2.centerlineNodes.count
    )
}

// MARK: - CoreGraphics Proof Sheet & Video Rendering

func makeBitmapContext(width: Int, height: Int) -> CGContext? {
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )
    return ctx
}

func writePNG(_ ctx: CGContext, to url: URL) throws {
    guard let img = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "V3Verify", code: 1, userInfo: [NSLocalizedDescriptionKey: "PNG encode failed"])
    }
    CGImageDestinationAddImage(dest, img, nil)
    if !CGImageDestinationFinalize(dest) {
        throw NSError(domain: "V3Verify", code: 2, userInfo: [NSLocalizedDescriptionKey: "PNG write failed"])
    }
}

func worldBounds(_ loopsPts: [[Vector2]]) -> (min: Vector2, max: Vector2) {
    var lo = Vector2(x: Double.infinity, y: Double.infinity)
    var hi = Vector2(x: -Double.infinity, y: -Double.infinity)
    for arr in loopsPts {
        for p in arr {
            lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y)
            hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y)
        }
    }
    return (lo, hi)
}

func drawLoop(
    _ ctx: CGContext,
    points: [Vector2],
    loops: [LoopInfo],
    transform: (Vector2) -> CGPoint,
    strokeColor: CGColor,
    fillColor: CGColor?,
    lineWidth: CGFloat,
    dashed: Bool = false
) {
    ctx.saveGState()
    ctx.beginPath()
    for lp in loops where lp.count >= 3 {
        let first = transform(points[lp.start])
        ctx.move(to: first)
        for k in 1..<lp.count {
            ctx.addLine(to: transform(points[lp.start + k]))
        }
        ctx.closePath()
    }
    if let fillColor {
        ctx.setFillColor(fillColor)
        ctx.fillPath(using: .evenOdd)
        // Rebuild path for stroke
        ctx.beginPath()
        for lp in loops where lp.count >= 3 {
            ctx.move(to: transform(points[lp.start]))
            for k in 1..<lp.count { ctx.addLine(to: transform(points[lp.start + k])) }
            ctx.closePath()
        }
    }
    ctx.setStrokeColor(strokeColor)
    ctx.setLineWidth(lineWidth)
    if dashed { ctx.setLineDash(phase: 0, lengths: [6, 4]) }
    ctx.strokePath()
    ctx.restoreGState()
}

func drawLabel(_ ctx: CGContext, text: String, at point: CGPoint, fontSize: CGFloat = 14, color: CGColor) {
    let attrs: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(rawValue: kCTFontAttributeName as String): CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil),
        NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String): color,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    ctx.saveGState()
    ctx.textMatrix = .identity
    ctx.textPosition = point
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}

private func renderContoursProofSheet(
    pairs: [(raw: BalloonMeshAsset, v2: BalloonMeshAssetV2, metrics: FamilyMetrics)],
    outURL: URL
) throws {
    let W = 2400, H = 1600
    guard let ctx = makeBitmapContext(width: W, height: H) else { return }
    ctx.setFillColor(CGColor(red: 0.98, green: 0.98, blue: 0.99, alpha: 1.0))
    ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

    let titleColor = CGColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1.0)
    drawLabel(ctx, text: "Phase 1: Unified 7-Family Resampling (Red Dashed = Old NC7/R141 | Blue Solid = Schema v2)",
              at: CGPoint(x: 36, y: CGFloat(H - 36)), fontSize: 22, color: titleColor)

    let cols = 4, rows = 2
    let marginX: CGFloat = 24, topY: CGFloat = CGFloat(H - 60)
    let cellW = (CGFloat(W) - marginX * 2) / CGFloat(cols)
    let cellH = (topY - 24) / CGFloat(rows)

    let oldCol = CGColor(red: 0.85, green: 0.18, blue: 0.18, alpha: 0.78)
    let v2Col = CGColor(red: 0.08, green: 0.38, blue: 0.85, alpha: 0.95)
    let v2Fill = CGColor(red: 0.08, green: 0.38, blue: 0.85, alpha: 0.07)

    for (idx, item) in pairs.enumerated() {
        let r = idx / cols, c = idx % cols
        let x0 = marginX + CGFloat(c) * cellW + 10
        let y0 = topY - CGFloat(r + 1) * cellH + 10
        let rect = CGRect(x: x0, y: y0, width: cellW - 20, height: cellH - 20)

        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(rect)
        ctx.setStrokeColor(CGColor(red: 0.85, green: 0.87, blue: 0.91, alpha: 1))
        ctx.setLineWidth(1.5)
        ctx.stroke(rect)

        let b = worldBounds([item.raw.keyframes.max, item.v2.referenceOutlines.max])
        let pad = 0.03
        let spanW = max(b.max.x - b.min.x, 1e-4) + pad * 2
        let spanH = max(b.max.y - b.min.y, 1e-4) + pad * 2
        let plotRect = rect.insetBy(dx: 16, dy: 46)
        let scale = min(plotRect.width / CGFloat(spanW), plotRect.height / CGFloat(spanH))
        let cx = (b.min.x + b.max.x) * 0.5
        let cy = (b.min.y + b.max.y) * 0.5
        let mapPt: (Vector2) -> CGPoint = { p in
            CGPoint(x: plotRect.midX + CGFloat(p.x - cx) * scale,
                    y: plotRect.midY + CGFloat(p.y - cy) * scale)
        }

        // Draw max, standard, deflated overlaid
        drawLoop(ctx, points: item.raw.keyframes.max, loops: item.raw.loops, transform: mapPt, strokeColor: oldCol, fillColor: nil, lineWidth: 1.4, dashed: true)
        drawLoop(ctx, points: item.raw.keyframes.standard, loops: item.raw.loops, transform: mapPt, strokeColor: oldCol, fillColor: nil, lineWidth: 1.4, dashed: true)
        drawLoop(ctx, points: item.raw.keyframes.deflated, loops: item.raw.loops, transform: mapPt, strokeColor: oldCol, fillColor: nil, lineWidth: 1.4, dashed: true)

        drawLoop(ctx, points: item.v2.referenceOutlines.max, loops: item.v2.loops, transform: mapPt, strokeColor: v2Col, fillColor: v2Fill, lineWidth: 1.8)
        drawLoop(ctx, points: item.v2.referenceOutlines.standard, loops: item.v2.loops, transform: mapPt, strokeColor: v2Col, fillColor: v2Fill, lineWidth: 1.8)
        drawLoop(ctx, points: item.v2.referenceOutlines.deflated, loops: item.v2.loops, transform: mapPt, strokeColor: v2Col, fillColor: nil, lineWidth: 2.0)

        // Zoomed neck/shoulder inset in top-right corner of card
        let insetRect = CGRect(x: rect.maxX - 170, y: rect.maxY - 190, width: 155, height: 155)
        ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 0.96))
        ctx.fill(insetRect)
        ctx.setStrokeColor(CGColor(red: 0.65, green: 0.70, blue: 0.78, alpha: 1))
        ctx.setLineWidth(1.2)
        ctx.stroke(insetRect)

        let lip = item.v2.referenceOutlines.max[0]
        let zoomHalf = 0.085
        let zScale = min(insetRect.width, insetRect.height) / CGFloat(zoomHalf * 2)
        let zMid = Vector2(x: lip.x, y: lip.y + 0.065)
        ctx.saveGState()
        ctx.clip(to: insetRect)
        let mapZoom: (Vector2) -> CGPoint = { p in
            CGPoint(x: insetRect.midX + CGFloat(p.x - zMid.x) * zScale,
                    y: insetRect.midY + CGFloat(p.y - zMid.y) * zScale)
        }
        drawLoop(ctx, points: item.raw.keyframes.max, loops: item.raw.loops, transform: mapZoom, strokeColor: oldCol, fillColor: nil, lineWidth: 1.8, dashed: true)
        drawLoop(ctx, points: item.v2.referenceOutlines.max, loops: item.v2.loops, transform: mapZoom, strokeColor: v2Col, fillColor: nil, lineWidth: 2.0)
        // Draw dots on V2 neck vertices
        ctx.setFillColor(v2Col)
        for i in 0..<min(28, item.v2.loops[0].count) {
            let pt = mapZoom(item.v2.referenceOutlines.max[i])
            ctx.fillEllipse(in: CGRect(x: pt.x - 2.0, y: pt.y - 2.0, width: 4.0, height: 4.0))
        }
        ctx.restoreGState()
        drawLabel(ctx, text: "max neck zoom", at: CGPoint(x: insetRect.minX + 6, y: insetRect.maxY - 14), fontSize: 10, color: titleColor)

        let m = item.metrics
        drawLabel(ctx, text: "\(m.name)  (\(m.oldVerts)->\(m.v2Verts) vtx)",
                  at: CGPoint(x: rect.minX + 14, y: rect.maxY - 26), fontSize: 16, color: titleColor)
        drawLabel(ctx, text: String(format: "adjRatio: %.2fx->%.2fx | minE: %.2fmm | neckMax: %.1f°",
                                    m.oldAdjRatio, m.v2AdjRatio, m.v2OuterMinMM, m.v2NeckMaxTurnDeg),
                  at: CGPoint(x: rect.minX + 14, y: rect.minY + 14), fontSize: 12,
                  color: CGColor(red: 0.12, green: 0.45, blue: 0.18, alpha: 1))
    }

    try writePNG(ctx, to: outURL)
}

private func renderInteriorMeshProofSheet(
    pairs: [(raw: BalloonMeshAsset, v2: BalloonMeshAssetV2, metrics: FamilyMetrics)],
    outURL: URL
) throws {
    let W = 2400, H = 1400
    guard let ctx = makeBitmapContext(width: W, height: H) else { return }
    ctx.setFillColor(CGColor(red: 0.98, green: 0.98, blue: 0.99, alpha: 1.0))
    ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

    let titleColor = CGColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1.0)
    drawLabel(ctx, text: "Phase 1: Positive Hole-Aware Harmonic InteriorMesh & Area-Weighted uvCentroid (Red X = Old UV Mean | Green O = V2 Pinned)",
              at: CGPoint(x: 36, y: CGFloat(H - 36)), fontSize: 20, color: titleColor)

    let cols = 4, rows = 2
    let marginX: CGFloat = 24, topY: CGFloat = CGFloat(H - 60)
    let cellW = (CGFloat(W) - marginX * 2) / CGFloat(cols)
    let cellH = (topY - 24) / CGFloat(rows)

    for (idx, item) in pairs.enumerated() {
        let r = idx / cols, c = idx % cols
        let x0 = marginX + CGFloat(c) * cellW + 10
        let y0 = topY - CGFloat(r + 1) * cellH + 10
        let rect = CGRect(x: x0, y: y0, width: cellW - 20, height: cellH - 20)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(rect)
        ctx.setStrokeColor(CGColor(red: 0.85, green: 0.87, blue: 0.91, alpha: 1))
        ctx.setLineWidth(1.5)
        ctx.stroke(rect)

        let std = item.v2.referenceOutlines.standard
        let b = worldBounds([std])
        let pad = 0.02
        let spanW = max(b.max.x - b.min.x, 1e-4) + pad * 2
        let spanH = max(b.max.y - b.min.y, 1e-4) + pad * 2
        let plotRect = rect.insetBy(dx: 16, dy: 42)
        let scale = min(plotRect.width / CGFloat(spanW), plotRect.height / CGFloat(spanH))
        let cx = (b.min.x + b.max.x) * 0.5
        let cy = (b.min.y + b.max.y) * 0.5
        let mapPt: (Vector2) -> CGPoint = { p in
            CGPoint(x: plotRect.midX + CGFloat(p.x - cx) * scale,
                    y: plotRect.midY + CGFloat(p.y - cy) * scale)
        }

        let allPts = std + item.v2.interior.interiorPoints
        let bd = item.v2.interior.boundaryDistance
        for t in item.v2.interior.triangles where t.count >= 3 {
            let p0 = mapPt(allPts[t[0]]), p1 = mapPt(allPts[t[1]]), p2 = mapPt(allPts[t[2]])
            let avgBD = CGFloat((bd[t[0]] + bd[t[1]] + bd[t[2]]) / 3.0)
            ctx.beginPath()
            ctx.move(to: p0); ctx.addLine(to: p1); ctx.addLine(to: p2); ctx.closePath()
            ctx.setFillColor(CGColor(red: 0.15 + 0.70 * avgBD, green: 0.45 + 0.35 * (1.0 - abs(avgBD - 0.5)), blue: 0.85 - 0.65 * avgBD, alpha: 0.55))
            ctx.fillPath()
            ctx.beginPath()
            ctx.move(to: p0); ctx.addLine(to: p1); ctx.addLine(to: p2); ctx.closePath()
            ctx.setStrokeColor(CGColor(red: 0.15, green: 0.25, blue: 0.40, alpha: 0.35))
            ctx.setLineWidth(0.6)
            ctx.strokePath()
        }
        drawLoop(ctx, points: std, loops: item.v2.loops, transform: mapPt,
                 strokeColor: CGColor(red: 0.05, green: 0.12, blue: 0.28, alpha: 0.95), fillColor: nil, lineWidth: 1.8)

        // Plot UV centroids converted back to standard world coordinates
        let sb = item.v2.referenceOutlines.standard
        let sbBox = worldBounds([sb])
        let sw = sbBox.max.x - sbBox.min.x, sh = sbBox.max.y - sbBox.min.y
        let oldCWorld = Vector2(x: sbBox.min.x + item.raw.uvCentroid.x * sw, y: sbBox.min.y + (1.0 - item.raw.uvCentroid.y) * sh)
        let v2CWorld = Vector2(x: sbBox.min.x + item.v2.uvCentroid.x * sw, y: sbBox.min.y + (1.0 - item.v2.uvCentroid.y) * sh)
        let op = mapPt(oldCWorld), np = mapPt(v2CWorld)
        ctx.setStrokeColor(CGColor(red: 0.90, green: 0.15, blue: 0.15, alpha: 1))
        ctx.setLineWidth(2.4)
        ctx.move(to: CGPoint(x: op.x - 6, y: op.y - 6)); ctx.addLine(to: CGPoint(x: op.x + 6, y: op.y + 6))
        ctx.move(to: CGPoint(x: op.x - 6, y: op.y + 6)); ctx.addLine(to: CGPoint(x: op.x + 6, y: op.y - 6))
        ctx.strokePath()
        ctx.setStrokeColor(CGColor(red: 0.05, green: 0.65, blue: 0.18, alpha: 1))
        ctx.strokeEllipse(in: CGRect(x: np.x - 7, y: np.y - 7, width: 14, height: 14))

        // Draw 1D centerline nodes if present (e.g. `notes`)
        if !item.v2.centerlineNodes.isEmpty {
            ctx.setStrokeColor(CGColor(red: 0.95, green: 0.55, blue: 0.0, alpha: 0.95))
            ctx.setLineWidth(2.2)
            for (ni, nd) in item.v2.centerlineNodes.enumerated() {
                let pt = mapPt(nd.position)
                if ni > 0 {
                    let prev = mapPt(item.v2.centerlineNodes[ni - 1].position)
                    ctx.move(to: prev); ctx.addLine(to: pt); ctx.strokePath()
                }
                ctx.setFillColor(CGColor(red: 0.95, green: 0.55, blue: 0.0, alpha: 1))
                ctx.fillEllipse(in: CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8))
            }
        }

        let m = item.metrics
        drawLabel(ctx, text: "\(m.name)  (\(m.v2IntPts) int, \(m.v2Tris) tris)",
                  at: CGPoint(x: rect.minX + 14, y: rect.maxY - 26), fontSize: 15, color: titleColor)
        drawLabel(ctx, text: String(format: "negW: %d->%d | repro: %.1e | uvShift: %.3f",
                                    m.oldNegWeights, m.v2NegWeights, m.v2MaxReproErr, m.uvShift),
                  at: CGPoint(x: rect.minX + 14, y: rect.minY + 12), fontSize: 12,
                  color: CGColor(red: 0.12, green: 0.45, blue: 0.18, alpha: 1))
    }

    try writePNG(ctx, to: outURL)
}

private func renderMorphVideo(
    pairs: [(raw: BalloonMeshAsset, v2: BalloonMeshAssetV2, metrics: FamilyMetrics)],
    outURL: URL
) throws {
    let W = 1280, H = 720, fps = 60, totalFrames = 300
    guard let ctx = makeBitmapContext(width: W, height: H), let buffer = ctx.data else { return }

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
    proc.arguments = [
        "-y", "-f", "rawvideo", "-pixel_format", "rgba",
        "-video_size", "\(W)x\(H)", "-framerate", "\(fps)", "-i", "-",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "18", "-movflags", "+faststart",
        outURL.path,
    ]
    let pipe = Pipe()
    proc.standardInput = pipe
    proc.standardError = Pipe()
    try proc.run()
    let writeHandle = pipe.fileHandleForWriting

    let frameByteCount = W * H * 4
    let cols = 4, rows = 2
    let cellW = CGFloat(W) / CGFloat(cols)
    let cellH = CGFloat(H - 44) / CGFloat(rows)
    let titleColor = CGColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1.0)

    for frame in 0..<totalFrames {
        // Smooth cycle: 0..100 deflated->standard, 100..200 standard->max, 200..300 max->deflated
        let u = Double(frame) / Double(totalFrames)
        let s: Double
        let stageLabel: String
        if u < 1.0 / 3.0 {
            let t = 0.5 - 0.5 * cos(Double.pi * (u * 3.0))
            s = -1.0 + t
            stageLabel = "deflated -> standard"
        } else if u < 2.0 / 3.0 {
            let t = 0.5 - 0.5 * cos(Double.pi * ((u - 1.0 / 3.0) * 3.0))
            s = t
            stageLabel = "standard -> max"
        } else {
            let t = 0.5 - 0.5 * cos(Double.pi * ((u - 2.0 / 3.0) * 3.0))
            s = 1.0 - 2.0 * t
            stageLabel = "max -> deflated"
        }

        ctx.setFillColor(CGColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        drawLabel(ctx, text: "Phase 1 7-Family Harmonic Morph Check | \(stageLabel) " +
                             String(format: "(s = %+.2f) | f=%03d/%d", s, frame, totalFrames),
                  at: CGPoint(x: 20, y: CGFloat(H - 28)), fontSize: 16, color: titleColor)

        for (idx, item) in pairs.enumerated() {
            let r = idx / cols, c = idx % cols
            let rect = CGRect(x: CGFloat(c) * cellW + 6, y: CGFloat(H - 44) - CGFloat(r + 1) * cellH + 6,
                              width: cellW - 12, height: cellH - 12)
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(rect)
            ctx.setStrokeColor(CGColor(red: 0.85, green: 0.87, blue: 0.91, alpha: 1))
            ctx.setLineWidth(1.0)
            ctx.stroke(rect)

            let kf = item.v2.referenceOutlines
            let a = s < 0 ? kf.deflated : kf.standard
            let b = s < 0 ? kf.standard : kf.max
            let t = s < 0 ? (s + 1.0) : s
            var curBnd = [Vector2]()
            curBnd.reserveCapacity(a.count)
            for i in 0..<a.count { curBnd.append(a[i] * (1.0 - t) + b[i] * t) }

            // Reconstruct deformed interior vertices via positive harmonic weights
            var allCur = curBnd
            allCur.reserveCapacity(curBnd.count + item.v2.interior.interiorPoints.count)
            for w in item.v2.interior.meanValueWeights {
                var p = Vector2.zero
                for (bi, wt) in zip(w.indices, w.weights) { p += curBnd[bi] * wt }
                allCur.append(p)
            }

            let box = worldBounds([kf.max])
            let plotRect = rect.insetBy(dx: 10, dy: 24)
            let spanW = max(box.max.x - box.min.x, 1e-4) + 0.04
            let spanH = max(box.max.y - box.min.y, 1e-4) + 0.04
            let scale = min(plotRect.width / CGFloat(spanW), plotRect.height / CGFloat(spanH))
            let cx = (box.min.x + box.max.x) * 0.5
            let cy = (box.min.y + box.max.y) * 0.5
            let mapPt: (Vector2) -> CGPoint = { p in
                CGPoint(x: plotRect.midX + CGFloat(p.x - cx) * scale,
                        y: plotRect.midY + CGFloat(p.y - cy) * scale)
            }

            // Shade interior triangles & flag any inverted triangle in bright red
            let bd = item.v2.interior.boundaryDistance
            for tri in item.v2.interior.triangles where tri.count >= 3 {
                let va = allCur[tri[0]], vb = allCur[tri[1]], vc = allCur[tri[2]]
                let inv = (vb - va).cross(vc - va) <= 0
                let p0 = mapPt(va), p1 = mapPt(vb), p2 = mapPt(vc)
                ctx.beginPath()
                ctx.move(to: p0); ctx.addLine(to: p1); ctx.addLine(to: p2); ctx.closePath()
                if inv {
                    ctx.setFillColor(CGColor(red: 0.95, green: 0.1, blue: 0.1, alpha: 0.9))
                } else {
                    let avgBD = CGFloat((bd[tri[0]] + bd[tri[1]] + bd[tri[2]]) / 3.0)
                    ctx.setFillColor(CGColor(red: 0.25 + 0.55 * avgBD, green: 0.55, blue: 0.90 - 0.50 * avgBD, alpha: 0.45))
                }
                ctx.fillPath()
            }
            drawLoop(ctx, points: curBnd, loops: item.v2.loops, transform: mapPt,
                     strokeColor: CGColor(red: 0.06, green: 0.25, blue: 0.65, alpha: 1), fillColor: nil, lineWidth: 1.6)
            drawLabel(ctx, text: item.metrics.name, at: CGPoint(x: rect.minX + 8, y: rect.maxY - 18), fontSize: 13, color: titleColor)
        }

        // 8th panel: Donut & Round zoomed neck/hole closeup
        let zRect = CGRect(x: CGFloat(3) * cellW + 6, y: 6, width: cellW - 12, height: cellH - 12)
        ctx.setFillColor(CGColor(red: 0.99, green: 0.99, blue: 1, alpha: 1))
        ctx.fill(zRect)
        ctx.setStrokeColor(CGColor(red: 0.78, green: 0.80, blue: 0.86, alpha: 1))
        ctx.stroke(zRect)
        drawLabel(ctx, text: "Zoom: donut neck + hole", at: CGPoint(x: zRect.minX + 8, y: zRect.maxY - 18), fontSize: 13, color: titleColor)

        if let donut = pairs.first(where: { $0.metrics.name == "donut" }) {
            let kf = donut.v2.referenceOutlines
            let a = s < 0 ? kf.deflated : kf.standard
            let b = s < 0 ? kf.standard : kf.max
            let t = s < 0 ? (s + 1.0) : s
            var curBnd = [Vector2]()
            for i in 0..<a.count { curBnd.append(a[i] * (1.0 - t) + b[i] * t) }
            let box = worldBounds([curBnd])
            let zMid = Vector2(x: (box.min.x + box.max.x) * 0.5, y: box.min.y + 0.14 * (box.max.y - box.min.y) + 0.04)
            let zScale = min(zRect.width, zRect.height) / CGFloat(0.18)
            ctx.saveGState()
            ctx.clip(to: zRect.insetBy(dx: 4, dy: 20))
            let mapZ: (Vector2) -> CGPoint = { p in
                CGPoint(x: zRect.midX + CGFloat(p.x - zMid.x) * zScale,
                        y: zRect.midY + CGFloat(p.y - zMid.y) * zScale)
            }
            drawLoop(ctx, points: curBnd, loops: donut.v2.loops, transform: mapZ,
                     strokeColor: CGColor(red: 0.08, green: 0.35, blue: 0.85, alpha: 1), fillColor: nil, lineWidth: 2.0)
            ctx.restoreGState()
        }

        let rawData = Data(bytes: buffer, count: frameByteCount)
        try writeHandle.write(contentsOf: rawData)
    }

    try writeHandle.close()
    proc.waitUntilExit()
    if proc.terminationStatus != 0 {
        throw NSError(domain: "V3Verify", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "ffmpeg exited with \(proc.terminationStatus)"])
    }
}
