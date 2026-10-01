import Foundation
import BalloonCore

/// 资产SVG的最小解析：只处理`<path>`的M/L/C/Q/Z（绝对坐标）与`<g transform>`的translate/scale/rotate（含rotate(a cx cy)），
/// 贝塞尔展平后按子路径分环；主体path = 面积最大的填充path，其面积最大的环为外环、其余在外环内的为孔（evenodd）；
/// 结口装饰 = 主体之外最小的闭合填充path，其包围盒中心给出气嘴基点与朝向。渐变、高光、clipPath留给渲染。
final class SVGOutlineParser: NSObject, XMLParserDelegate {
    struct Transform {
        var a = 1.0, b = 0.0, c = 0.0, d = 1.0, e = 0.0, f = 0.0
        func apply(_ p: Vector2) -> Vector2 { Vector2(x: a * p.x + c * p.y + e, y: b * p.x + d * p.y + f) }
        func concat(_ t: Transform) -> Transform {
            // self ∘ t（先t后self）
            Transform(a: a * t.a + c * t.b, b: b * t.a + d * t.b, c: a * t.c + c * t.d, d: b * t.c + d * t.d,
                      e: a * t.e + c * t.f + e, f: b * t.e + d * t.f + f)
        }
        static func parse(_ s: String) -> Transform {
            var result = Transform()
            let scanner = Scanner(string: s)
            scanner.charactersToBeSkipped = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ","))
            while !scanner.isAtEnd {
                guard let name = scanner.scanCharacters(from: .letters), scanner.scanString("(") != nil else { break }
                var nums: [Double] = []
                while let v = scanner.scanDouble() { nums.append(v) }
                _ = scanner.scanString(")")
                var t = Transform()
                switch name {
                case "translate": t.e = nums.first ?? 0; t.f = nums.count > 1 ? nums[1] : 0
                case "scale": t.a = nums.first ?? 1; t.d = nums.count > 1 ? nums[1] : t.a
                case "rotate":
                    let ang = (nums.first ?? 0) * Double.pi / 180
                    let cs = cos(ang), sn = sin(ang)
                    var r = Transform(a: cs, b: sn, c: -sn, d: cs, e: 0, f: 0)
                    if nums.count >= 3 {
                        let cx = nums[1], cy = nums[2]
                        r = Transform(a: 1, b: 0, c: 0, d: 1, e: cx, f: cy).concat(r).concat(Transform(a: 1, b: 0, c: 0, d: 1, e: -cx, f: -cy))
                    }
                    t = r
                default: continue
                }
                result = result.concat(t)
            }
            return result
        }
    }

    struct PathElement {
        var loops: [[Vector2]]   // 已展平并变换的子路径（像素坐标，y向下）
        var isFilled: Bool
        var fillRule: String
        var bbox: BoardRect
    }

    private var stack: [Transform] = [Transform()]
    private(set) var paths: [PathElement] = []

    static func parse(fileURL: URL) throws -> SVGOutlineParser {
        let data = try Data(contentsOf: fileURL)
        let p = SVGOutlineParser()
        let xml = XMLParser(data: data)
        xml.delegate = p
        if !xml.parse(), let e = xml.parserError { throw e }
        return p
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        var t = stack.last!
        if let ts = attributes["transform"] { t = t.concat(Transform.parse(ts)) }
        stack.append(t)
        if name == "path", let d = attributes["d"] {
            let fill = attributes["fill"] ?? "black"
            let loops = SVGOutlineParser.flatten(d).map { $0.map { t.apply($0) } }.filter { $0.count >= 3 }
            if loops.isEmpty { return }
            var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
            for l in loops { for p in l { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) } }
            paths.append(PathElement(loops: loops, isFilled: fill != "none", fillRule: attributes["fill-rule"] ?? "nonzero",
                                     bbox: BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)))
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        if stack.count > 1 { stack.removeLast() }
    }

    /// 展平路径数据为子路径折线（每段贝塞尔按长度取16到48段）。
    static func flatten(_ d: String) -> [[Vector2]] {
        var loops: [[Vector2]] = []
        var current: [Vector2] = []
        var pos = Vector2.zero
        var start = Vector2.zero
        let scanner = Scanner(string: d)
        scanner.charactersToBeSkipped = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ","))
        var command: Character = "M"
        func readNumbers(_ n: Int) -> [Double]? {
            var out: [Double] = []
            for _ in 0..<n { guard let v = scanner.scanDouble() else { return nil }; out.append(v) }
            return out
        }
        func closeCurrent() {
            if current.count >= 3 { loops.append(current) }
            current = []
        }
        while !scanner.isAtEnd {
            if let letter = scanner.scanCharacters(from: .letters), let c = letter.last {
                command = c
                if c == "Z" || c == "z" {
                    closeCurrent()
                    pos = start
                    continue
                }
            }
            switch command {
            case "M", "m":
                guard let n = readNumbers(2) else { return loops }
                var p = Vector2(x: n[0], y: n[1])
                if command == "m" { p = pos + p }
                closeCurrent()
                current = [p]; pos = p; start = p
                command = command == "m" ? "l" : "L"
            case "L", "l":
                guard let n = readNumbers(2) else { return loops }
                var p = Vector2(x: n[0], y: n[1])
                if command == "l" { p = pos + p }
                current.append(p); pos = p
            case "H", "h":
                guard let n = readNumbers(1) else { return loops }
                let p = Vector2(x: command == "h" ? pos.x + n[0] : n[0], y: pos.y)
                current.append(p); pos = p
            case "V", "v":
                guard let n = readNumbers(1) else { return loops }
                let p = Vector2(x: pos.x, y: command == "v" ? pos.y + n[0] : n[0])
                current.append(p); pos = p
            case "C", "c":
                guard let n = readNumbers(6) else { return loops }
                var c1 = Vector2(x: n[0], y: n[1]), c2 = Vector2(x: n[2], y: n[3]), p = Vector2(x: n[4], y: n[5])
                if command == "c" { c1 = pos + c1; c2 = pos + c2; p = pos + p }
                let segs = max(16, min(48, Int((pos.distance(to: c1) + c1.distance(to: c2) + c2.distance(to: p)) / 4)))
                for k in 1...segs {
                    let t = Double(k) / Double(segs), u = 1 - t
                    let q = pos * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + p * (t * t * t)
                    current.append(q)
                }
                pos = p
            case "Q", "q":
                guard let n = readNumbers(4) else { return loops }
                var c1 = Vector2(x: n[0], y: n[1]), p = Vector2(x: n[2], y: n[3])
                if command == "q" { c1 = pos + c1; p = pos + p }
                let segs = max(12, min(40, Int((pos.distance(to: c1) + c1.distance(to: p)) / 4)))
                for k in 1...segs {
                    let t = Double(k) / Double(segs), u = 1 - t
                    current.append(pos * (u * u) + c1 * (2 * u * t) + p * (t * t))
                }
                pos = p
            default:
                _ = scanner.scanDouble()
            }
        }
        closeCurrent()
        return loops
    }

    /// 提取主体外环、孔与结口装饰。像素y向下，这里翻成y向上并按`metersPerPixel`换米。
    struct Extracted {
        var outer: [Vector2]
        var holes: [[Vector2]]
        var nozzleBase: Vector2
        var nozzleDirection: Vector2
        var decalFound: Bool
        var bodyAreaPx: Double
        /// 结口装饰宽度与高度（像素），无装饰时为nil。
        var decalWidthPx: Double?
        var decalHeightPx: Double?
    }

    func extract() throws -> Extracted {
        let filled = paths.filter { $0.isFilled }
        guard let body = filled.max(by: { $0.bbox.width * $0.bbox.height < $1.bbox.width * $1.bbox.height }) else {
            throw NSError(domain: "balloonc", code: 1, userInfo: [NSLocalizedDescriptionKey: "no filled path"])
        }
        let flipped = body.loops.map { $0.map { Vector2(x: $0.x, y: -$0.y) } }
        guard let outerIdx = flipped.indices.max(by: { abs(PolygonMath.signedArea(flipped[$0])) < abs(PolygonMath.signedArea(flipped[$1])) }) else {
            throw NSError(domain: "balloonc", code: 2, userInfo: [NSLocalizedDescriptionKey: "body path has no loops"])
        }
        let outer = flipped[outerIdx]
        var holes: [[Vector2]] = []
        for (i, loop) in flipped.enumerated() where i != outerIdx {
            let c = loop.reduce(Vector2.zero, +) * (1.0 / Double(loop.count))
            if SVGOutlineParser.pointInPolygon(c, outer) { holes.append(loop) }
        }
        var bodyArea = abs(PolygonMath.signedArea(outer))
        for h in holes { bodyArea -= abs(PolygonMath.signedArea(h)) }
        // 结口装饰：主体之外最小的闭合填充path
        let decals = filled.filter { $0.bbox != body.bbox && $0.bbox.width * $0.bbox.height < body.bbox.width * body.bbox.height * 0.05 }
        let outerCentroid = outer.reduce(Vector2.zero, +) * (1.0 / Double(outer.count))
        var base = outer.min(by: { $0.y < $1.y })!
        var direction = Vector2(x: 0, y: -1)
        var found = false
        var decalWidth: Double? = nil
        var decalHeight: Double? = nil
        if let decal = decals.min(by: { $0.bbox.width * $0.bbox.height < $1.bbox.width * $1.bbox.height }) {
            let dc = Vector2(x: decal.bbox.center.x, y: -decal.bbox.center.y)
            // 基点：外环上离装饰中心最近的点；朝向：从外环质心指向装饰中心
            base = outer.min(by: { $0.distance(to: dc) < $1.distance(to: dc) })!
            // 颈的方向取主体轮廓在基点处的外法向（基点两侧各取约3%的点求切向），而不是质心到装饰的方向：
            // 颈斜着长在倾斜的轮廓上时一侧成锐角，极限时该侧内折成尖刺（notes复现，需求方2026-09-15建议调方向）。
            let radial = (dc - outerCentroid).normalized(or: Vector2(x: 0, y: -1))
            direction = radial
            if outer.count >= 8 {
                var bi = 0
                var best = Double.infinity
                for (i, p) in outer.enumerated() { let d = p.distance(to: base); if d < best { best = d; bi = i } }
                let k = max(2, outer.count * 3 / 100)
                let pA = outer[(bi - k + outer.count) % outer.count], pB = outer[(bi + k) % outer.count]
                let tangent = pB - pA
                if tangent.length > 1e-9 {
                    var normal = Vector2(x: tangent.y, y: -tangent.x).normalized(or: radial)
                    if normal.dot(radial) < 0 { normal = normal * -1 }
                    direction = normal
                }
            }
            found = true
            decalWidth = decal.bbox.width
            decalHeight = decal.bbox.height
        }
        return Extracted(outer: outer, holes: holes, nozzleBase: base, nozzleDirection: direction, decalFound: found, bodyAreaPx: bodyArea,
                         decalWidthPx: decalWidth, decalHeightPx: decalHeight)
    }

    static func pointInPolygon(_ p: Vector2, _ poly: [Vector2]) -> Bool {
        var inside = false
        var j = poly.count - 1
        for i in 0..<poly.count {
            let a = poly[i], b = poly[j]
            if (a.y > p.y) != (b.y > p.y) {
                let x = a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x)
                if p.x < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }
}
