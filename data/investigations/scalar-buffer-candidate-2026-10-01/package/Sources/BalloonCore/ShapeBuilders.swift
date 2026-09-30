import Foundation

/// 程序化生成的测试与原型形状（P1用；正式形状来自资产管线）。
public enum ShapeBuilders {
    /// 逆时针圆形顶点环。
    public static func circle(vertexCount n: Int, radius r: Double, center: Vector2 = .zero) -> [Vector2] {
        (0..<n).map { k in
            let ang = 2.0 * Double.pi * Double(k) / Double(n)
            return Vector2(x: center.x + r * cos(ang), y: center.y + r * sin(ang))
        }
    }

    /// 哑铃形几何：两圆加直颈，颈部每侧细分。与试验脚本`make_dumbbell`逐步对应。
    public struct Dumbbell {
        public var points: [Vector2]
        public var leftIDs: [Int]
        public var neckIDs: [Int]
        public var rightIDs: [Int]
    }

    public static func dumbbell(verticesPerLobe m: Int, radius r: Double, neckHalfWidth: Double, gap: Double,
                                neckSubdivisions subdiv: Int = 4) -> Dumbbell {
        let theta0 = asin(neckHalfWidth / r)
        let cxR = gap / 2.0 + r
        let cxL = -gap / 2.0 - r
        var pts: [Vector2] = []
        var rightIDs: [Int] = []
        for k in 0...m {
            let ang = (Double.pi - theta0) - Double(k) * (2.0 * Double.pi - 2.0 * theta0) / Double(m)
            rightIDs.append(pts.count)
            pts.append(Vector2(x: cxR + r * cos(ang), y: r * sin(ang)))
        }
        let xR = pts[rightIDs[rightIDs.count - 1]].x
        let xL = -xR
        let yBot = pts[rightIDs[rightIDs.count - 1]].y
        var bottomMid: [Int] = []
        for k in 1..<subdiv {
            bottomMid.append(pts.count)
            pts.append(Vector2(x: xR + (xL - xR) * Double(k) / Double(subdiv), y: yBot))
        }
        var leftIDs: [Int] = []
        for k in 0...m {
            let ang = -theta0 - Double(k) * (2.0 * Double.pi - 2.0 * theta0) / Double(m)
            leftIDs.append(pts.count)
            pts.append(Vector2(x: cxL + r * cos(ang), y: r * sin(ang)))
        }
        let yTop = pts[leftIDs[leftIDs.count - 1]].y
        var topMid: [Int] = []
        for k in 1..<subdiv {
            topMid.append(pts.count)
            pts.append(Vector2(x: xL + (xR - xL) * Double(k) / Double(subdiv), y: yTop))
        }
        let n = pts.count
        if PolygonMath.signedArea(pts) < 0 {
            pts.reverse()
            func remap(_ ids: [Int]) -> [Int] { ids.map { n - 1 - $0 }.reversed() }
            rightIDs = remap(rightIDs)
            leftIDs = remap(leftIDs)
            bottomMid = remap(bottomMid)
            topMid = remap(topMid)
        }
        func ringRun(_ set: [Int]) -> [Int] {
            let s = Set(set)
            guard let start = set.first(where: { !s.contains(positiveModulo($0 - 1, n)) }) else { return set }
            var run = [start]
            while s.contains((run[run.count - 1] + 1) % n) && run.count < s.count {
                run.append((run[run.count - 1] + 1) % n)
            }
            return run
        }
        func sideWithCorners(_ mid: [Int]) -> [Int] {
            let run = ringRun(mid)
            return [positiveModulo(run[0] - 1, n)] + run + [(run[run.count - 1] + 1) % n]
        }
        let neckIDs = sideWithCorners(bottomMid) + sideWithCorners(topMid)
        return Dumbbell(points: pts, leftIDs: leftIDs, neckIDs: neckIDs, rightIDs: rightIDs)
    }

    /// 去重保序合并（形状匹配簇：腔顶点 + 相邻喉道区顶点）。
    public static func mergedCluster(_ a: [Int], _ b: [Int]) -> [Int] {
        var seen = Set<Int>()
        var out: [Int] = []
        for v in a + b where !seen.contains(v) {
            seen.insert(v)
            out.append(v)
        }
        return out
    }
}

public extension ShapeBuilders {
    /// 带气嘴的圆形气球几何（P1程序化形状；正式形状来自资产管线）。
    struct RoundWithNozzle {
        public var points: [Vector2]
        /// 主腔顶点（含两个与气嘴共享的角点），闭合弦为气嘴根部。
        public var bodyIDs: [Int]
        /// 气嘴区顶点：[角点L, 结L, 唇L, 唇R, 结R, 角点R]，逆时针。
        public var nozzleIDs: [Int]
        public var knotA: Int
        public var knotB: Int
        public var lipA: Int
        public var lipB: Int
    }

    /// 生成主体圆 + 底部气嘴。`bodyVertexCount`为主体顶点数（含两个角点），气嘴区6顶点（Q15）。
    /// 气嘴根部宽`neckWidth`，结处宽`knotWidth`（在`neckLength`的55%处），唇宽`lipWidth`（Q26默认8 mm）。
    static func roundWithNozzle(bodyVertexCount n: Int, radius r: Double, center: Vector2 = .zero,
                                neckWidth: Double = 0.016, knotWidth: Double = 0.012, lipWidth: Double = 0.008,
                                neckLength: Double = 0.03) -> RoundWithNozzle {
        precondition(n >= 8, "body needs at least 8 vertices")
        let delta = asin(min(neckWidth / 2.0 / r, 0.5))
        let start = -Double.pi / 2.0 + delta
        let sweep = 2.0 * Double.pi - 2.0 * delta
        var pts: [Vector2] = []
        var bodyIDs: [Int] = []
        for k in 0..<n {
            let ang = start + sweep * Double(k) / Double(n - 1)
            bodyIDs.append(pts.count)
            pts.append(Vector2(x: center.x + r * cos(ang), y: center.y + r * sin(ang)))
        }
        let cornerR = bodyIDs[0]
        let cornerL = bodyIDs[n - 1]
        let yCorner = pts[cornerL].y
        let yKnot = yCorner - 0.55 * neckLength
        let yLip = yCorner - neckLength
        let knotL = pts.count
        pts.append(Vector2(x: center.x - knotWidth / 2.0, y: yKnot))
        let lipL = pts.count
        pts.append(Vector2(x: center.x - lipWidth / 2.0, y: yLip))
        let lipR = pts.count
        pts.append(Vector2(x: center.x + lipWidth / 2.0, y: yLip))
        let knotR = pts.count
        pts.append(Vector2(x: center.x + knotWidth / 2.0, y: yKnot))
        let nozzleIDs = [cornerL, knotL, lipL, lipR, knotR, cornerR]
        return RoundWithNozzle(points: pts, bodyIDs: bodyIDs, nozzleIDs: nozzleIDs,
                               knotA: knotL, knotB: knotR, lipA: lipL, lipB: lipR)
    }
}
