import Foundation
import BalloonCore

/// 放气态专用的渲染轮廓低通。只改每帧渲染副本，不回写`PhysicsWorld`快照。
enum DeflatedRenderSmoothing {
    /// 真实A/B参数：固定快照上比较2、6、12遍后选定，生产默认值由调查结果决定。
    static var additionalIterations = 6
    static var laplacianWeight: Float = 0.35

    /// 对已有生产预平滑的结果追加低通，并把每个环的面积拉回物理轮廓面积。
    /// `strengths`取0时逐点不动，取1时完整应用；固定点始终不动。
    static func smoothedBoundary(_ input: [SIMD2<Float>], loops: [LoopInfo], fixed: Set<Int>,
                                 strengths: [Float], physicalBoundary: [SIMD2<Float>],
                                 iterations: Int) -> [SIMD2<Float>] {
        guard input.count == strengths.count, input.count == physicalBoundary.count,
              iterations > 0, strengths.contains(where: { $0 > 0 }) else { return input }
        var points = input
        var next = input
        for _ in 0..<iterations {
            next = points
            for loop in loops where loop.count >= 3 {
                for k in 0..<loop.count {
                    let i = loop.start + k
                    guard !fixed.contains(i) else { continue }
                    let p = loop.start + (k - 1 + loop.count) % loop.count
                    let q = loop.start + (k + 1) % loop.count
                    let amount = laplacianWeight * min(max(strengths[i], 0), 1)
                    let midpoint = (points[p] + points[q]) * 0.5
                    next[i] = points[i] + (midpoint - points[i]) * amount
                }
            }
            points = next
        }

        // 低通会缩面积。逐环沿鞋带面积梯度做最小位移，把面积恢复到物理轮廓与旧渲染轮廓之间
        // 由放气强度插值得到的目标；g趋近0时目标和位移都连续趋近旧输出。
        for loop in loops where loop.count >= 3 {
            let ids = Array(loop.start..<(loop.start + loop.count))
            let movable = ids.filter { !fixed.contains($0) }
            guard !movable.isEmpty else { continue }
            let g = ids.reduce(Float(0)) { $0 + min(max(strengths[$1], 0), 1) } / Float(ids.count)
            let oldArea = signedArea(input, ids)
            let physicalArea = signedArea(physicalBoundary, ids)
            let targetArea = oldArea + (physicalArea - oldArea) * Double(g)
            restoreArea(&points, ids: ids, movable: movable, target: targetArea)
        }
        return points
    }

    /// 把附加平滑产生的边界差量通过资产的均值坐标传给内部点，再按新三角形重算法线。
    /// 法线按放气强度混合，保证g趋近0时恢复旧值。
    @discardableResult
    static func apply(to vertices: inout [BalloonMeshBuffers.Vertex], from base: Int,
                      asset: BalloonMeshAsset, mesh: BalloonRenderMesh,
                      physicalBoundary: [SIMD2<Float>], fixed: Set<Int>,
                      iterations: Int = additionalIterations) -> Float {
        let n = mesh.boundaryCount
        guard n == asset.vertexCount, physicalBoundary.count == n,
              vertices.count >= base + n + mesh.interiorCount else { return 0 }
        let before = (0..<n).map { vertices[base + $0].position }
        let strengths = (0..<n).map { min(max(-vertices[base + $0].regionShape, 0), 1) }
        let strength = strengths.max() ?? 0
        guard strength > 0, iterations > 0 else { return 0 }
        let after = smoothedBoundary(before, loops: mesh.loops, fixed: fixed, strengths: strengths,
                                     physicalBoundary: physicalBoundary, iterations: iterations)
        for i in 0..<n { vertices[base + i].position = after[i] }

        for (k, weights) in asset.interior.meanValueWeights.enumerated() {
            var delta = SIMD2<Float>.zero
            for (index, weight) in zip(weights.indices, weights.weights) {
                delta += (after[index] - before[index]) * Float(weight)
            }
            vertices[base + n + k].position += delta
        }
        updateNormals(&vertices, from: base, asset: asset, vertexCount: n + mesh.interiorCount,
                      blend: strength)
        return strength
    }

    /// A7激活后描边使用的有序最终边界。趋近g=0时几何连续趋近旧描边；
    /// g=1时与气球填充使用的Catmull-Rom最终边界相同。
    static func orderedOutline(vertices: [BalloonMeshBuffers.Vertex], from base: Int,
                               mesh: BalloonRenderMesh, physicalBoundary: [SIMD2<Float>],
                               strengths: [Float]) -> (vertices: [SIMD2<Float>], loopSizes: [Int]) {
        var insertedByEdge: [Int64: [(Float, Int)]] = [:]
        for (offset, point) in mesh.inserted.enumerated() {
            insertedByEdge[key(point.p1, point.p2), default: []]
                .append((point.t, mesh.boundaryCount + mesh.interiorCount + offset))
        }
        var outline: [SIMD2<Float>] = []
        var sizes: [Int] = []
        for loop in mesh.loops {
            let start = outline.count
            for k in 0..<loop.count {
                let i = loop.start + k
                let j = loop.start + (k + 1) % loop.count
                let gi = min(max(strengths[i], 0), 1)
                outline.append(physicalBoundary[i] + (vertices[base + i].position - physicalBoundary[i]) * gi)
                for (t, index) in insertedByEdge[key(i, j), default: []].sorted(by: { $0.0 < $1.0 }) {
                    let raw = physicalBoundary[i] + (physicalBoundary[j] - physicalBoundary[i]) * t
                    let g = (gi + min(max(strengths[j], 0), 1)) * 0.5
                    outline.append(raw + (vertices[base + index].position - raw) * g)
                }
            }
            sizes.append(outline.count - start)
        }
        return (outline, sizes)
    }

    private static func key(_ a: Int, _ b: Int) -> Int64 {
        Int64(a) << 32 | Int64(UInt32(bitPattern: Int32(b)))
    }

    private static func signedArea(_ points: [SIMD2<Float>], _ ids: [Int]) -> Double {
        var twice = 0.0
        for k in ids.indices {
            let p = points[ids[k]], q = points[ids[(k + 1) % ids.count]]
            twice += Double(p.x * q.y - q.x * p.y)
        }
        return twice * 0.5
    }

    /// 面积对顶点的梯度是相邻两点连线的右法向。沿梯度做四次Newton修正，
    /// 对本项目的96/144点环能把相对误差压到Float精度，同时固定点严格不动。
    private static func restoreArea(_ points: inout [SIMD2<Float>], ids: [Int], movable: [Int], target: Double) {
        let movableSet = Set(movable)
        for _ in 0..<4 {
            let error = target - signedArea(points, ids)
            if abs(error) <= max(abs(target), 1e-9) * 1e-7 { break }
            var gradients: [Int: SIMD2<Double>] = [:]
            var denominator = 0.0
            for k in ids.indices {
                let i = ids[k]
                guard movableSet.contains(i) else { continue }
                let prev = points[ids[(k - 1 + ids.count) % ids.count]]
                let next = points[ids[(k + 1) % ids.count]]
                let gradient = SIMD2(Double(next.y - prev.y) * 0.5,
                                     Double(prev.x - next.x) * 0.5)
                gradients[i] = gradient
                denominator += gradient.x * gradient.x + gradient.y * gradient.y
            }
            guard denominator > 1e-18 else { break }
            let scale = error / denominator
            for (i, gradient) in gradients {
                points[i] += SIMD2(Float(gradient.x * scale), Float(gradient.y * scale))
            }
        }
    }

    private static func updateNormals(_ vertices: inout [BalloonMeshBuffers.Vertex], from base: Int,
                                      asset: BalloonMeshAsset, vertexCount: Int, blend: Float) {
        var gradients = [SIMD2<Float>](repeating: .zero, count: vertexCount)
        for triangle in asset.interior.triangles where triangle.count >= 3 {
            let i0 = triangle[0], i1 = triangle[1], i2 = triangle[2]
            guard i0 < vertexCount, i1 < vertexCount, i2 < vertexCount else { continue }
            let p0 = vertices[base + i0].position, p1 = vertices[base + i1].position
            let p2 = vertices[base + i2].position
            let f0 = vertices[base + i0].boundaryDistance
            let f1 = vertices[base + i1].boundaryDistance
            let f2 = vertices[base + i2].boundaryDistance
            let e1 = p1 - p0, e2 = p2 - p0
            let determinant = e1.x * e2.y - e1.y * e2.x
            if abs(determinant) < 1e-12 { continue }
            let d1 = f1 - f0, d2 = f2 - f0
            let gradient = SIMD2<Float>((d1 * e2.y - d2 * e1.y) / determinant,
                                        (d2 * e1.x - d1 * e2.x) / determinant)
            let weight = abs(determinant) * 0.5
            gradients[i0] += gradient * weight
            gradients[i1] += gradient * weight
            gradients[i2] += gradient * weight
        }
        for i in 0..<vertexCount {
            let gradient = gradients[i]
            let length = (gradient.x * gradient.x + gradient.y * gradient.y).squareRoot()
            let fresh = length > 1e-9 ? -gradient / length : SIMD2<Float>.zero
            let mixed = vertices[base + i].inPlaneNormal * (1 - blend) + fresh * blend
            let mixedLength = (mixed.x * mixed.x + mixed.y * mixed.y).squareRoot()
            vertices[base + i].inPlaneNormal = mixedLength > 1e-9 ? mixed / mixedLength : .zero
        }
    }
}
