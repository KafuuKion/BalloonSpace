import Foundation

// P3-D2a fixtures: loads the SSF-Q67 balloonmesh assets and their SSF sidecars into P3LFMesh (read only).

struct LFAssetPoint: Decodable { let x: Double; let y: Double; var v: Vec2 { Vec2(x: x, y: y) } }
struct LFAssetLoop: Decodable { let count: Int; let kind: String; let start: Int }
struct LFAssetFile: Decodable {
    struct Keyframes: Decodable { let deflated: [LFAssetPoint]; let standard: [LFAssetPoint]; let max: [LFAssetPoint] }
    struct Nozzle: Decodable { let axis: LFAssetPoint; let knot: [Int]; let lips: [Int]; let vertices: [Int] }
    struct MVW: Decodable { let indices: [Int]; let weights: [Double] }
    struct Interior: Decodable { let meanValueWeights: [MVW]; let triangles: [[Int]] }
    struct Chamber: Decodable { let lambdaStd: Double; let maxLambdaFraction: Double? }
    let shape: String
    let vertexCount: Int
    let loops: [LFAssetLoop]
    let keyframes: Keyframes
    let nozzle: Nozzle
    let interior: Interior
    let chambers: [Chamber]
    let lambdaMax: Double
    let maxNeckDisplacement: [LFAssetPoint]?
}
struct LFSidecar: Decodable {
    struct Neck: Decodable { let O: [Double]; let uJ: Double; let u_r: Double; let neckVertices: [Int] }
    let lambdaRef: Double
    let neck: Neck?
}

enum LFAssets {
    static let shapes = ["round", "notes", "bunny", "donut", "heart", "treble", "rabbit-cookie"]

    static func load(_ dir: URL, _ shape: String, mirror: Bool = false) throws -> P3LFMesh {
        let file = try JSONDecoder().decode(LFAssetFile.self, from: Data(contentsOf: dir.appendingPathComponent("\(shape).balloonmesh")))
        let side = try? JSONDecoder().decode(LFSidecar.self, from: Data(contentsOf: dir.appendingPathComponent("\(shape).ssf.json")))
        let mx: (Vec2) -> Vec2 = { mirror ? Vec2(x: -$0.x, y: $0.y) : $0 }
        func full(_ b: [Vec2]) -> [Vec2] {
            var p = b
            for w in file.interior.meanValueWeights {
                var v = Vec2.zero
                for (i, c) in zip(w.indices, w.weights) { v = v + b[i] * c }
                p.append(v)
            }
            return p
        }
        let D = file.keyframes.deflated.map { mx($0.v) }, N = file.keyframes.standard.map { mx($0.v) }, M = file.keyframes.max.map { mx($0.v) }
        var MS = M
        if let d = file.maxNeckDisplacement { MS = zip(M, d).map { $0.0 - mx($0.1.v) } }
        var loops: [[Int]] = []
        for l in file.loops {
            var ids = Array(l.start..<(l.start + l.count))
            if mirror { ids.reverse() }
            loops.append(ids)
        }
        var frame: P3LFNeckFrame? = nil
        if let n = side?.neck {
            frame = P3LFNeckFrame(origin: mx(Vec2(x: n.O[0], y: n.O[1])), axis: mx(file.nozzle.axis.v), junction: n.uJ, knotRamp: n.u_r,
                                  neckVertices: n.neckVertices)
        }
        let lambdaRef = side?.lambdaRef ?? ((file.chambers.first?.maxLambdaFraction ?? 0.985) * file.lambdaMax)
        return P3LFMesh(shape: shape + (mirror ? "-mirror" : ""), boundaryCount: file.vertexCount, deflated: full(D), normal: full(N),
                        max: full(M), maxStretch: full(MS), triangles: file.interior.triangles, loops: loops,
                        lips: (file.nozzle.lips[0], file.nozzle.lips[1]), knot: (file.nozzle.knot[0], file.nozzle.knot[1]),
                        nozzleVertices: file.nozzle.vertices, neckFrame: frame, lambdaStd: file.chambers[0].lambdaStd,
                        lambdaRef: lambdaRef)
    }
}
