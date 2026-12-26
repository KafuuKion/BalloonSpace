import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import BalloonCore

public enum SVGOutlineError: Error, Equatable, LocalizedError {
    case inputTooLarge(limit: Int)
    case geometryTooLarge(limit: Int)
    case nestingTooDeep(limit: Int)
    case malformedXML(String)
    case malformedPath(String)
    case unsupportedPathCommand(String)
    case malformedTransform(String)
    case unsupportedTransform(String)
    case invalidViewBox
    case nonFiniteGeometry
    case invalidGeometry(String)
    public var errorDescription: String? {
        switch self {
        case .inputTooLarge(let limit): return "SVG input exceeds the \(limit)-byte limit."
        case .geometryTooLarge(let limit): return "SVG outline exceeds the \(limit)-point limit."
        case .nestingTooDeep(let limit): return "SVG element nesting exceeds the depth limit of \(limit)."
        case .malformedXML(let reason): return "Invalid SVG XML: \(reason)"
        case .malformedPath(let reason): return "Invalid SVG path: \(reason)"
        case .unsupportedPathCommand(let command): return "Unsupported SVG path command: \(command). Supported commands are M, L, H, V, C, Q and Z (absolute or relative)."
        case .malformedTransform(let value): return "Invalid SVG transform: \(value)"
        case .unsupportedTransform(let name): return "Unsupported SVG transform: \(name). Supported transforms are matrix, translate, scale and rotate."
        case .invalidViewBox: return "SVG viewBox must contain four finite values and positive width and height."
        case .nonFiniteGeometry: return "SVG coordinates or derived geometry exceed the finite numeric range."
        case .invalidGeometry(let reason): return "Invalid SVG outline: \(reason)"
        }
    }
}

/// Original SVG user coordinates, y up. These values are not meters.
public struct SVGExtractedOutline: Equatable, Sendable {
    public let outer: [Vector2]
    public let holes: [[Vector2]]
    public let nozzleBase: Vector2
    public let nozzleDirection: Vector2
    public let decalFound: Bool
    public let bodyAreaPx: Double
    public let decalWidthPx: Double?
    public let decalHeightPx: Double?
}

public struct SVGOutlinePreview: Equatable, Sendable {
    public enum Basis: String, Sendable { case svgViewBox, resolvedDrawingBounds }
    /// Selected body loops in resolved SVG user coordinates, x right / y down.
    public let outer: [Vector2]
    public let holes: [[Vector2]]
    public let frame: BoardRect
    public let basis: Basis
}

public struct SVGOutlineDocument: Equatable, Sendable {
    public let outline: SVGExtractedOutline
    public let preview: SVGOutlinePreview
}

/// One parser implementation for the CLI and App; bounded to interactive outline inputs.
/// Legacy filled-path and clipPath interpretation is intentionally preserved.
public enum SVGOutlineReader {
    public static let maxSourceBytes = 8 * 1024 * 1024
    public static let maxFlattenedPoints = 200_000
    public static let maxNestingDepth = 256
    public static func read(fileURL: URL) throws -> SVGOutlineDocument {
        try read(data: readSourceData(at: fileURL))
    }
    /// Read bounded original bytes without rebuilding geometry for exact-source recovery.
    public static func readSourceData(at fileURL: URL) throws -> Data {
        let resolved = fileURL.resolvingSymlinksInPath()
        let vals = try resolved.resourceValues(forKeys: [.isRegularFileKey])
        guard vals.isRegularFile == true else {
            throw SVGOutlineError.malformedXML("SVG source must be a regular file")
        }
        let handle = try FileHandle(forReadingFrom: resolved)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= maxSourceBytes {
            guard let part = try handle.read(upToCount: maxSourceBytes + 1 - data.count), !part.isEmpty else { break }
            data.append(part)
        }
        guard data.count <= maxSourceBytes else { throw SVGOutlineError.inputTooLarge(limit: maxSourceBytes) }
        return data
    }
    public static func read(data: Data) throws -> SVGOutlineDocument {
        guard data.count <= maxSourceBytes else { throw SVGOutlineError.inputTooLarge(limit: maxSourceBytes) }
        let parser = try SVGOutlineParser.parse(data: data)
        let outline = try parser.extract()
        let frame = try parser.previewFrame()
        return SVGOutlineDocument(outline: outline, preview: SVGOutlinePreview(outer: outline.outer.map { Vector2(x: $0.x, y: -$0.y) }, holes: outline.holes.map { $0.map { Vector2(x: $0.x, y: -$0.y) } }, frame: frame, basis: parser.viewBox == nil ? .resolvedDrawingBounds : .svgViewBox))
    }
}

/// M/L/H/V/C/Q/Z paths (absolute/relative), matrix/translate/scale/rotate transforms.
/// The legacy body choice uses filled-path bounding-box area; clipPath paths are still read.
/// Gradients/ellipse/strokes are not interpreted as outline geometry. This is not a full SVG renderer.
final class SVGOutlineParser: NSObject, XMLParserDelegate {
    struct Transform {
        var a = 1.0, b = 0.0, c = 0.0, d = 1.0, e = 0.0, f = 0.0
        func apply(_ p: Vector2) -> Vector2 { Vector2(x: a * p.x + c * p.y + e, y: b * p.x + d * p.y + f) }
        func concat(_ t: Transform) -> Transform {
            // self ∘ t（先t后self）
            Transform(a: a * t.a + c * t.b, b: b * t.a + d * t.b, c: a * t.c + c * t.d, d: b * t.c + d * t.d,
                      e: a * t.e + c * t.f + e, f: b * t.e + d * t.f + f)
        }
        var isFinite: Bool { [a, b, c, d, e, f].allSatisfy(\.isFinite) }
        static func parse(_ s: String) throws -> Transform {
            var result = Transform()
            let scanner = Scanner(string: s)
            scanner.charactersToBeSkipped = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ","))
            while !scanner.isAtEnd {
                guard let name = scanner.scanCharacters(from: .letters), scanner.scanString("(") != nil else { throw SVGOutlineError.malformedTransform(s) }
                var nums: [Double] = []
                let maxParameters = name == "matrix" ? 6 : 3
                while let v = scanner.scanDouble() {
                    guard v.isFinite else { throw SVGOutlineError.nonFiniteGeometry }
                    nums.append(v)
                    guard nums.count <= maxParameters else { throw SVGOutlineError.malformedTransform(s) }
                }
                guard scanner.scanString(")") != nil else { throw SVGOutlineError.malformedTransform(s) }
                var t = Transform()
                switch name {
                case "matrix":
                    guard nums.count == 6 else { throw SVGOutlineError.malformedTransform(s) }
                    t = Transform(a: nums[0], b: nums[1], c: nums[2], d: nums[3], e: nums[4], f: nums[5])
                case "translate":
                    guard (1...2).contains(nums.count) else { throw SVGOutlineError.malformedTransform(s) }
                    t.e = nums[0]; t.f = nums.count > 1 ? nums[1] : 0
                case "scale":
                    guard (1...2).contains(nums.count) else { throw SVGOutlineError.malformedTransform(s) }
                    t.a = nums[0]; t.d = nums.count > 1 ? nums[1] : t.a
                case "rotate":
                    guard nums.count == 1 || nums.count == 3 else { throw SVGOutlineError.malformedTransform(s) }
                    let ang = nums[0] * Double.pi / 180
                    guard ang.isFinite else { throw SVGOutlineError.nonFiniteGeometry }
                    let cs = cos(ang), sn = sin(ang)
                    var r = Transform(a: cs, b: sn, c: -sn, d: cs, e: 0, f: 0)
                    if nums.count >= 3 {
                        let cx = nums[1], cy = nums[2]
                        r = Transform(a: 1, b: 0, c: 0, d: 1, e: cx, f: cy).concat(r).concat(Transform(a: 1, b: 0, c: 0, d: 1, e: -cx, f: -cy))
                    }
                    t = r
                default: throw SVGOutlineError.unsupportedTransform(name)
                }
                result = result.concat(t)
                guard result.isFinite else { throw SVGOutlineError.nonFiniteGeometry }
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
    private(set) var viewBox: BoardRect?
    private var failure: Error?
    private var totalPoints = 0

    static func parse(data: Data) throws -> SVGOutlineParser {
        // Reject XML DTD / ENTITY declarations upfront to eliminate Billion Laughs entity expansion DoS.
        if let ascii = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
            let upper = ascii.uppercased()
            if upper.contains("<!ENTITY") || upper.contains("<!DOCTYPE") {
                throw SVGOutlineError.malformedXML("DTD and ENTITY declarations are not permitted in SVG input")
            }
        }
        let p = SVGOutlineParser()
        let xml = XMLParser(data: data)
        xml.shouldResolveExternalEntities = false   // the one SVG parse point: no external files or network
        xml.delegate = p
        let succeeded = xml.parse()
        if let failure = p.failure { throw failure }
        guard succeeded else { throw SVGOutlineError.malformedXML(xml.parserError?.localizedDescription ?? "Invalid XML") }
        return p
    }

    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) {
        failure = SVGOutlineError.malformedXML("Internal XML entity declarations are not permitted")
        parser.abortParsing()
    }

    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) {
        failure = SVGOutlineError.malformedXML("External XML entity declarations are not permitted")
        parser.abortParsing()
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        guard failure == nil else { return }
        do {
        guard stack.count <= SVGOutlineReader.maxNestingDepth else { throw SVGOutlineError.nestingTooDeep(limit: SVGOutlineReader.maxNestingDepth) }
        if name == "svg", stack.count == 1, let value = attributes["viewBox"] {
            let scanner = Scanner(string: value)
            scanner.charactersToBeSkipped = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ","))
            var values: [Double] = []
            while let value = scanner.scanDouble() {
                values.append(value)
                guard values.count <= 4 else { throw SVGOutlineError.invalidViewBox }
            }
            guard values.count == 4, scanner.isAtEnd, values.allSatisfy(\.isFinite), values[2] > 0, values[3] > 0, (values[0] + values[2]).isFinite, (values[1] + values[3]).isFinite else { throw SVGOutlineError.invalidViewBox }
            viewBox = BoardRect(x: values[0], y: values[1], width: values[2], height: values[3])
        }
        var t = stack.last!
        if let ts = attributes["transform"] { t = t.concat(try Transform.parse(ts)) }
        guard t.isFinite else { throw SVGOutlineError.nonFiniteGeometry }
        stack.append(t)
        if name == "path", let d = attributes["d"] {
            let fill = attributes["fill"] ?? "black"
            let flattened = try SVGOutlineParser.flatten(d, maxPoints: SVGOutlineReader.maxFlattenedPoints - totalPoints)
            totalPoints += flattened.reduce(0) { $0 + $1.count }
            let loops = flattened.map { $0.map { t.apply($0) } }.filter { $0.count >= 3 }
            guard loops.allSatisfy({ $0.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) }) else { throw SVGOutlineError.nonFiniteGeometry }
            if loops.isEmpty { return }
            var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
            for l in loops { for p in l { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) } }
            guard (maxX - minX).isFinite, (maxY - minY).isFinite else { throw SVGOutlineError.nonFiniteGeometry }
            paths.append(PathElement(loops: loops, isFilled: fill != "none", fillRule: attributes["fill-rule"] ?? "nonzero",
                                     bbox: BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)))
        }
        } catch { failure = error; parser.abortParsing() }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        if stack.count > 1 { stack.removeLast() }
    }

    /// 展平路径数据为子路径折线（每段贝塞尔按长度取16到48段）。
    static func flatten(_ d: String, maxPoints: Int) throws -> [[Vector2]] {
        var loops: [[Vector2]] = []
        var current: [Vector2] = []
        var pos = Vector2.zero
        var start = Vector2.zero
        let scanner = Scanner(string: d)
        scanner.charactersToBeSkipped = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ","))
        var command: Character = "M"
        var hasCommand = false
        var pointCount = 0
        func append(_ point: Vector2) throws {
            guard point.x.isFinite, point.y.isFinite else { throw SVGOutlineError.nonFiniteGeometry }
            guard pointCount < maxPoints else { throw SVGOutlineError.geometryTooLarge(limit: SVGOutlineReader.maxFlattenedPoints) }
            pointCount += 1
            current.append(point)
        }
        func readNumbers(_ n: Int) throws -> [Double] {
            var out: [Double] = []
            for _ in 0..<n {
                guard let v = scanner.scanDouble() else { throw SVGOutlineError.malformedPath("Missing parameters for \(command)") }
                guard v.isFinite else { throw SVGOutlineError.nonFiniteGeometry }
                out.append(v)
            }
            return out
        }
        func closeCurrent() {
            if current.count >= 3 { loops.append(current) }
            current = []
        }
        while !scanner.isAtEnd {
            if let letter = scanner.scanCharacters(from: .letters), let c = letter.first {
                // Consume one command; adjacent commands such as ZM need no whitespace.
                if letter.count > 1 { scanner.currentIndex = d.index(scanner.currentIndex, offsetBy: -(letter.count - 1)) }
                guard "MmLlHhVvCcQqZz".contains(c) else { throw SVGOutlineError.unsupportedPathCommand(String(c)) }
                guard hasCommand || c == "M" || c == "m" else { throw SVGOutlineError.malformedPath("Path must begin with M or m") }
                hasCommand = true
                command = c
                if c == "Z" || c == "z" {
                    closeCurrent()
                    pos = start
                    continue
                }
            }
            guard hasCommand else { throw SVGOutlineError.malformedPath("Path must begin with M or m") }
            switch command {
            case "M", "m":
                let n = try readNumbers(2)
                var p = Vector2(x: n[0], y: n[1])
                if command == "m" { p = pos + p }
                closeCurrent()
                try append(p); pos = p; start = p
                command = command == "m" ? "l" : "L"
            case "L", "l":
                let n = try readNumbers(2)
                var p = Vector2(x: n[0], y: n[1])
                if command == "l" { p = pos + p }
                try append(p); pos = p
            case "H", "h":
                let n = try readNumbers(1)
                let p = Vector2(x: command == "h" ? pos.x + n[0] : n[0], y: pos.y)
                try append(p); pos = p
            case "V", "v":
                let n = try readNumbers(1)
                let p = Vector2(x: pos.x, y: command == "v" ? pos.y + n[0] : n[0])
                try append(p); pos = p
            case "C", "c":
                let n = try readNumbers(6)
                var c1 = Vector2(x: n[0], y: n[1]), c2 = Vector2(x: n[2], y: n[3]), p = Vector2(x: n[4], y: n[5])
                if command == "c" { c1 = pos + c1; c2 = pos + c2; p = pos + p }
                let length = pos.distance(to: c1) + c1.distance(to: c2) + c2.distance(to: p)
                guard length.isFinite else { throw SVGOutlineError.nonFiniteGeometry }
                let segs = Int(max(16, min(48, length / 4)))
                for k in 1...segs {
                    let t = Double(k) / Double(segs), u = 1 - t
                    let q = pos * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + p * (t * t * t)
                    try append(q)
                }
                pos = p
            case "Q", "q":
                let n = try readNumbers(4)
                var c1 = Vector2(x: n[0], y: n[1]), p = Vector2(x: n[2], y: n[3])
                if command == "q" { c1 = pos + c1; p = pos + p }
                let length = pos.distance(to: c1) + c1.distance(to: p)
                guard length.isFinite else { throw SVGOutlineError.nonFiniteGeometry }
                let segs = Int(max(12, min(40, length / 4)))
                for k in 1...segs {
                    let t = Double(k) / Double(segs), u = 1 - t
                    try append(pos * (u * u) + c1 * (2 * u * t) + p * (t * t))
                }
                pos = p
            default:
                throw SVGOutlineError.malformedPath("Unexpected parameters after \(command)")
            }
        }
        closeCurrent()
        return loops
    }

    /// Extract resolved SVG user coordinates and flip y; the CLI applies metersPerPixel.
    typealias Extracted = SVGExtractedOutline

    func previewFrame() throws -> BoardRect {
        if let viewBox { return viewBox }
        let filled = paths.filter(\.isFilled)
        guard !filled.isEmpty else { throw SVGOutlineError.invalidGeometry("No filled path for preview") }
        let minX = filled.map { $0.bbox.minX }.min()!
        let minY = filled.map { $0.bbox.minY }.min()!
        let maxX = filled.map { $0.bbox.maxX }.max()!
        let maxY = filled.map { $0.bbox.maxY }.max()!
        guard [minX, minY, maxX, maxY, maxX - minX, maxY - minY].allSatisfy(\.isFinite), maxX > minX, maxY > minY else { throw SVGOutlineError.invalidGeometry("Invalid drawing bounds") }
        return BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    func extract() throws -> Extracted {
        let filled = paths.filter { $0.isFilled }
        guard filled.allSatisfy({ ($0.bbox.width * $0.bbox.height).isFinite }) else { throw SVGOutlineError.nonFiniteGeometry }
        guard let body = filled.max(by: { $0.bbox.width * $0.bbox.height < $1.bbox.width * $1.bbox.height }) else {
            throw SVGOutlineError.invalidGeometry("No filled path")
        }
        let flipped = body.loops.map { $0.map { Vector2(x: $0.x, y: -$0.y) } }
        guard let outerIdx = flipped.indices.max(by: { abs(PolygonMath.signedArea(flipped[$0])) < abs(PolygonMath.signedArea(flipped[$1])) }) else {
            throw SVGOutlineError.invalidGeometry("Body path has no loops")
        }
        let outer = flipped[outerIdx]
        var holes: [[Vector2]] = []
        for (i, loop) in flipped.enumerated() where i != outerIdx {
            let c = loop.reduce(Vector2.zero, +) * (1.0 / Double(loop.count))
            guard c.x.isFinite, c.y.isFinite else { throw SVGOutlineError.nonFiniteGeometry }
            if SVGOutlineParser.pointInPolygon(c, outer) { holes.append(loop) }
        }
        var bodyArea = abs(PolygonMath.signedArea(outer))
        for h in holes { bodyArea -= abs(PolygonMath.signedArea(h)) }
        guard bodyArea.isFinite else { throw SVGOutlineError.nonFiniteGeometry }
        guard bodyArea > 0 else { throw SVGOutlineError.invalidGeometry("Body area must be positive") }
        // 结口装饰：主体之外最小的闭合填充path
        let decals = filled.filter { $0.bbox != body.bbox && $0.bbox.width * $0.bbox.height < body.bbox.width * body.bbox.height * 0.05 }
        let outerCentroid = outer.reduce(Vector2.zero, +) * (1.0 / Double(outer.count))
        guard outerCentroid.x.isFinite, outerCentroid.y.isFinite else { throw SVGOutlineError.nonFiniteGeometry }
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
        guard base.x.isFinite, base.y.isFinite, direction.x.isFinite, direction.y.isFinite, hypot(direction.x, direction.y).isFinite, hypot(direction.x, direction.y) > 0 else { throw SVGOutlineError.nonFiniteGeometry }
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
