// Ordered JSON value, parser and serializer for .balloonmesh assets and SSF sidecars.
// Foundation only. Object key order is preserved (the Python generator keeps the input order), integers stay integers,
// doubles are written with Swift's shortest round-trip description, which uses the same digits and the same
// exponent thresholds as Python's float repr, so a compact dump has the same layout as json.dump(separators=(',', ':')).
// NaN and +-Infinity are read and written as the Python json module does (NaN, Infinity, -Infinity).

import Foundation

enum JSON: Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSON])
    case object([(String, JSON)])

    static func == (a: JSON, b: JSON) -> Bool {
        switch (a, b) {
        case (.null, .null): return true
        case let (.bool(x), .bool(y)): return x == y
        case let (.string(x), .string(y)): return x == y
        case let (.array(x), .array(y)): return x == y
        case let (.object(x), .object(y)):
            // Python dict equality: same key set, equal values (order ignored)
            if x.count != y.count { return false }
            for (k, v) in x {
                guard let w = y.first(where: { $0.0 == k })?.1 else { return false }
                if v != w { return false }
            }
            return true
        default:
            if let x = a.number, let y = b.number { return x == y }   // Python: 1 == 1.0
            return false
        }
    }

    var number: Double? {
        switch self {
        case let .int(i): return Double(i)
        case let .double(d): return d
        case let .bool(b): return b ? 1 : 0
        default: return nil
        }
    }
    var double: Double { number ?? .nan }
    var int: Int {
        switch self {
        case let .int(i): return i
        case let .double(d): return Int(d)
        default: return 0
        }
    }
    var bool: Bool {
        if case let .bool(b) = self { return b }
        return false
    }
    var string: String? {
        if case let .string(s) = self { return s }
        return nil
    }
    var array: [JSON] {
        if case let .array(a) = self { return a }
        return []
    }
    var isNull: Bool {
        if case .null = self { return true }
        return false
    }
    var object: [(String, JSON)] {
        if case let .object(o) = self { return o }
        return []
    }
    subscript(key: String) -> JSON? {
        if case let .object(o) = self { return o.first(where: { $0.0 == key })?.1 }
        return nil
    }
    subscript(index: Int) -> JSON {
        if case let .array(a) = self { return a[index] }
        return .null
    }
    var keys: [String] { object.map { $0.0 } }

    mutating func set(_ key: String, _ value: JSON) {
        guard case var .object(o) = self else { return }
        if let i = o.firstIndex(where: { $0.0 == key }) { o[i].1 = value } else { o.append((key, value)) }
        self = .object(o)
    }

    // convenience constructors
    static func num(_ d: Double) -> JSON { .double(d) }
    static func nums(_ a: [Double]) -> JSON { .array(a.map { .double($0) }) }
    static func ints(_ a: [Int]) -> JSON { .array(a.map { .int($0) }) }
    static func obj(_ pairs: [(String, JSON)]) -> JSON { .object(pairs) }
    static func opt(_ d: Double?) -> JSON { d.map { .double($0) } ?? .null }
}

// MARK: - parser

struct JSONParseError: Error, CustomStringConvertible {
    let message: String
    let offset: Int
    var description: String { "JSON parse error at \(offset): \(message)" }
}

struct JSONParser {
    private let b: [UInt8]
    private var i = 0

    init(_ data: Data) { b = [UInt8](data) }

    static func parse(_ data: Data) throws -> JSON {
        var p = JSONParser(data)
        p.ws()
        let v = try p.value()
        p.ws()
        if p.i != p.b.count { throw JSONParseError(message: "trailing data", offset: p.i) }
        return v
    }

    static func parse(file path: String) throws -> JSON {
        try parse(Data(contentsOf: URL(fileURLWithPath: path)))
    }

    private mutating func ws() {
        while i < b.count, b[i] == 0x20 || b[i] == 0x0A || b[i] == 0x0D || b[i] == 0x09 { i += 1 }
    }

    private func fail(_ m: String) -> JSONParseError { JSONParseError(message: m, offset: i) }

    private mutating func lit(_ s: String) -> Bool {
        let u = Array(s.utf8)
        if i + u.count <= b.count, Array(b[i..<(i + u.count)]) == u { i += u.count; return true }
        return false
    }

    private mutating func value() throws -> JSON {
        guard i < b.count else { throw fail("unexpected end") }
        switch b[i] {
        case UInt8(ascii: "{"):
            i += 1
            var o: [(String, JSON)] = []
            ws()
            if i < b.count, b[i] == UInt8(ascii: "}") { i += 1; return .object(o) }
            while true {
                ws()
                guard i < b.count, b[i] == UInt8(ascii: "\"") else { throw fail("expected key") }
                let k = try str()
                ws()
                guard i < b.count, b[i] == UInt8(ascii: ":") else { throw fail("expected :") }
                i += 1
                ws()
                o.append((k, try value()))
                ws()
                guard i < b.count else { throw fail("unexpected end in object") }
                if b[i] == UInt8(ascii: ",") { i += 1; continue }
                if b[i] == UInt8(ascii: "}") { i += 1; return .object(o) }
                throw fail("expected , or }")
            }
        case UInt8(ascii: "["):
            i += 1
            var a: [JSON] = []
            ws()
            if i < b.count, b[i] == UInt8(ascii: "]") { i += 1; return .array(a) }
            while true {
                ws()
                a.append(try value())
                ws()
                guard i < b.count else { throw fail("unexpected end in array") }
                if b[i] == UInt8(ascii: ",") { i += 1; continue }
                if b[i] == UInt8(ascii: "]") { i += 1; return .array(a) }
                throw fail("expected , or ]")
            }
        case UInt8(ascii: "\""):
            return .string(try str())
        case UInt8(ascii: "t"):
            if lit("true") { return .bool(true) }
        case UInt8(ascii: "f"):
            if lit("false") { return .bool(false) }
        case UInt8(ascii: "n"):
            if lit("null") { return .null }
        case UInt8(ascii: "N"):
            if lit("NaN") { return .double(.nan) }
        case UInt8(ascii: "I"):
            if lit("Infinity") { return .double(.infinity) }
        default:
            if b[i] == UInt8(ascii: "-"), lit("-Infinity") { return .double(-.infinity) }
            return try numberToken()
        }
        throw fail("bad literal")
    }

    private mutating func numberToken() throws -> JSON {
        let s = i
        var isFloat = false
        while i < b.count {
            let c = b[i]
            if (c >= 0x30 && c <= 0x39) || c == UInt8(ascii: "-") || c == UInt8(ascii: "+") {
                i += 1
            } else if c == UInt8(ascii: ".") || c == UInt8(ascii: "e") || c == UInt8(ascii: "E") {
                isFloat = true
                i += 1
            } else { break }
        }
        guard i > s, let tok = String(bytes: b[s..<i], encoding: .ascii) else { throw fail("bad number") }
        if !isFloat, let v = Int(tok) { return .int(v) }
        guard let d = Double(tok) else { throw fail("bad number \(tok)") }
        return .double(d)
    }

    private mutating func hex4() throws -> UInt32 {
        guard i + 4 <= b.count, let s = String(bytes: b[i..<(i + 4)], encoding: .ascii), let v = UInt32(s, radix: 16) else {
            throw fail("bad \\u escape")
        }
        i += 4
        return v
    }

    private mutating func str() throws -> String {
        i += 1   // opening quote
        var out = [UInt8]()
        while i < b.count {
            let c = b[i]
            if c == UInt8(ascii: "\"") { i += 1; return String(decoding: out, as: UTF8.self) }
            if c == UInt8(ascii: "\\") {
                i += 1
                guard i < b.count else { break }
                let e = b[i]
                i += 1
                switch e {
                case UInt8(ascii: "n"): out.append(0x0A)
                case UInt8(ascii: "t"): out.append(0x09)
                case UInt8(ascii: "r"): out.append(0x0D)
                case UInt8(ascii: "b"): out.append(0x08)
                case UInt8(ascii: "f"): out.append(0x0C)
                case UInt8(ascii: "u"):
                    var cp = try hex4()
                    if cp >= 0xD800, cp < 0xDC00, lit("\\u") {
                        let lo = try hex4()
                        cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00)
                    }
                    out.append(contentsOf: Array(String(Character(Unicode.Scalar(cp) ?? "?")).utf8))
                default: out.append(e)
                }
                continue
            }
            out.append(c)
            i += 1
        }
        throw fail("unterminated string")
    }
}

// MARK: - serializer

enum JSONWriter {
    static func number(_ d: Double) -> String {
        if d.isNaN { return "NaN" }
        if d.isInfinite { return d > 0 ? "Infinity" : "-Infinity" }
        return d.description
    }

    static func string(_ s: String) -> String {
        var o = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": o += "\\\""
            case "\\": o += "\\\\"
            case "\n": o += "\\n"
            case "\r": o += "\\r"
            case "\t": o += "\\t"
            case "\u{08}": o += "\\b"
            case "\u{0C}": o += "\\f"
            default:
                if u.value < 0x20 || u.value > 0x7E {
                    if u.value > 0xFFFF {
                        let v = u.value - 0x10000
                        o += String(format: "\\u%04x\\u%04x", 0xD800 + (v >> 10), 0xDC00 + (v & 0x3FF))
                    } else {
                        o += String(format: "\\u%04x", u.value)
                    }
                } else {
                    o.unicodeScalars.append(u)
                }
            }
        }
        return o + "\""
    }

    /// compact form, separators (',', ':') as the Python generator writes assets
    static func compact(_ v: JSON) -> String {
        var s = ""
        s.reserveCapacity(1 << 20)
        write(v, &s, indent: nil, level: 0)
        return s
    }

    /// indented form (json.dump indent=n)
    static func pretty(_ v: JSON, indent: Int = 1) -> String {
        var s = ""
        write(v, &s, indent: indent, level: 0)
        return s
    }

    private static func write(_ v: JSON, _ s: inout String, indent: Int?, level: Int) {
        switch v {
        case .null: s += "null"
        case let .bool(b): s += b ? "true" : "false"
        case let .int(i): s += String(i)
        case let .double(d): s += number(d)
        case let .string(t): s += string(t)
        case let .array(a):
            if a.isEmpty { s += "[]"; return }
            s += "["
            for (k, e) in a.enumerated() {
                if k > 0 { s += indent == nil ? "," : "," }
                if let n = indent { s += "\n" + String(repeating: " ", count: n * (level + 1)) }
                write(e, &s, indent: indent, level: level + 1)
            }
            if let n = indent { s += "\n" + String(repeating: " ", count: n * level) }
            s += "]"
        case let .object(o):
            if o.isEmpty { s += "{}"; return }
            s += "{"
            for (k, (key, e)) in o.enumerated() {
                if k > 0 { s += "," }
                if let n = indent { s += "\n" + String(repeating: " ", count: n * (level + 1)) }
                s += string(key)
                s += indent == nil ? ":" : ": "
                write(e, &s, indent: indent, level: level + 1)
            }
            if let n = indent { s += "\n" + String(repeating: " ", count: n * level) }
            s += "}"
        }
    }

    static func save(_ v: JSON, to path: String, pretty p: Bool = false) throws {
        let text = p ? pretty(v) : compact(v)
        try text.write(toFile: path, atomically: true, encoding: .utf8)
    }
}
