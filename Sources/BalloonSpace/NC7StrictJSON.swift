import Foundation
import CryptoKit

public struct CandidateFailure: Error, Equatable, CustomStringConvertible, Sendable {
    public let reason: String
    public let path: String
    public init(_ reason: String, _ path: String = "$") { self.reason = reason; self.path = path }
    public var description: String { "\(reason) at \(path)" }
}
func nc7JSONRequire(_ condition: @autoclosure () throws -> Bool, _ reason: String, _ path: String = "$") throws {
    if try !condition() { throw CandidateFailure(reason, path) }
}

/// Exact decoded UTF-8 identity. Swift String canonical equivalence is NOT key identity.
public struct CandidateText: Hashable, Comparable, Sendable {
    public let bytes: [UInt8]
    public init(_ string: String) { bytes = Array(string.utf8) }
    init(validatedUTF8 bytes: [UInt8]) { self.bytes = bytes }
    public var string: String { String(decoding: bytes, as: UTF8.self) }
    public static func < (a: Self, b: Self) -> Bool { a.bytes.lexicographicallyPrecedes(b.bytes) }
}

public indirect enum CandidateJSON: Equatable, Sendable {
    case null, bool(Bool), integer(Int64), float64(Double), string(CandidateText)
    case array([CandidateJSON]), object([CandidateText: CandidateJSON])
    public static func text(_ string: String) -> Self { .string(CandidateText(string)) }
    public static func object(_ fields: [String: CandidateJSON]) -> Self {
        .object(Dictionary(uniqueKeysWithValues: fields.map { (CandidateText($0.key), $0.value) }))
    }
    public static func == (a: Self, b: Self) -> Bool {
        switch (a,b) {
        case (.null,.null): return true
        case let (.bool(x),.bool(y)): return x == y
        case let (.integer(x),.integer(y)): return x == y
        case let (.float64(x),.float64(y)): return x.bitPattern == y.bitPattern
        case let (.string(x),.string(y)): return x == y
        case let (.array(x),.array(y)): return x == y
        case let (.object(x),.object(y)): return x == y
        default: return false
        }
    }
    public subscript(_ key: String) -> CandidateJSON? {
        guard case let .object(fields) = self else { return nil }
        return fields[CandidateText(key)]
    }
    public func replacing(_ key: String, with value: CandidateJSON) throws -> CandidateJSON {
        guard case .object(var fields) = self else { throw CandidateFailure("expected-object") }
        fields[CandidateText(key)] = value
        return .object(fields)
    }
}

public enum CandidateDigest {
    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    public static func bits(_ value: Double) -> String { String(format: "%016llx", value.bitPattern) }
    public static func canonical(_ value: CandidateJSON) throws -> String {
        try CandidateJSONCodec.validateStructure(value)
        return sha256(try CandidateJSONCodec.encode(typed(value), maximumBytes: CandidateJSONCodec.maxBytes * 16))
    }
    private static func typed(_ value: CandidateJSON) -> CandidateJSON {
        func tagged(_ name: String, _ item: CandidateJSON) -> CandidateJSON { .array([.text(name), item]) }
        switch value {
        case .null: return .array([.text("null")])
        case let .bool(v): return tagged("bool", .bool(v))
        case let .integer(v): return tagged("integer", .text(String(v)))
        case let .float64(v): return tagged("float64", .text(bits(v)))
        case let .string(v): return tagged("string", .string(v))
        case let .array(v): return tagged("array", .array(v.map(typed)))
        case let .object(v):
            return tagged("object", .array(v.keys.sorted().map { .array([.string($0), typed(v[$0]!)]) }))
        }
    }
}

/// The only raw archive codec. JSONDecoder alone is not an admission boundary.
public enum CandidateJSONCodec {
    // Room for a settings file carrying the largest allowed material-curve library (~13 MB).
    public static let maxBytes = 64 * 1024 * 1024
    public static func decode(_ data: Data) throws -> CandidateJSON {
        try nc7JSONRequire(!data.isEmpty && data.count <= maxBytes, "checkpoint-size-limit")
        try nc7JSONRequire(String(data: data, encoding: .utf8) != nil, "invalid-utf8")
        var parser = Parser(bytes: Array(data))
        let result = try parser.value(depth: 0)
        parser.space()
        try nc7JSONRequire(parser.offset == parser.bytes.count, "trailing-json-data")
        return result
    }
    public static func encode(_ value: CandidateJSON) throws -> Data {
        try validateStructure(value)
        return try encode(value, maximumBytes: maxBytes)
    }
    static func encode(_ value: CandidateJSON, maximumBytes: Int) throws -> Data {
        var output = [UInt8]()
        try append(value, to: &output, depth: 0, maximumBytes: maximumBytes)
        try nc7JSONRequire(output.count <= maximumBytes, "checkpoint-size-limit")
        return Data(output)
    }
    static func validateStructure(_ value: CandidateJSON, depth: Int = 0) throws {
        try nc7JSONRequire(depth <= 32, "json-depth-limit")
        switch value {
        case .null, .bool, .integer: return
        case let .float64(value): try nc7JSONRequire(value.isFinite, "nonfinite-number")
        case let .string(text):
            guard let string = String(bytes: text.bytes, encoding: .utf8) else { throw CandidateFailure("invalid-utf8") }
            try nc7JSONRequire(string.unicodeScalars.count <= 1024 * 1024, "string-limit")
        case let .array(values):
            try nc7JSONRequire(values.count <= 65536, "array-limit")
            for child in values { try validateStructure(child, depth: depth + 1) }
        case let .object(values):
            try nc7JSONRequire(values.count <= 65536, "object-limit")
            for (key,child) in values {
                try validateStructure(.string(key), depth: depth + 1)
                try validateStructure(child, depth: depth + 1)
            }
        }
    }
    private static func quoted(_ text: CandidateText, to output: inout [UInt8]) throws {
        try nc7JSONRequire(String(bytes: text.bytes, encoding: .utf8) != nil, "invalid-utf8")
        try nc7JSONRequire(text.string.unicodeScalars.count <= 1024 * 1024, "string-limit")
        output.append(34)
        for byte in text.bytes {
            switch byte {
            case 34: output += [92,34]
            case 92: output += [92,92]
            case 8: output += [92,98]
            case 12: output += [92,102]
            case 10: output += [92,110]
            case 13: output += [92,114]
            case 9: output += [92,116]
            case 0..<32: output += Array(String(format: "\\u%04x", byte).utf8)
            default: output.append(byte)
            }
        }
        output.append(34)
    }
    private static func append(_ value: CandidateJSON, to output: inout [UInt8], depth: Int, maximumBytes: Int) throws {
        // Canonical type tagging adds depth beyond the raw archive depth limit.
        try nc7JSONRequire(depth <= 128, "json-depth-limit")
        switch value {
        case .null: output += Array("null".utf8)
        case let .bool(v): output += Array((v ? "true" : "false").utf8)
        case let .integer(v): output += Array(String(v).utf8)
        case let .float64(v):
            try nc7JSONRequire(v.isFinite, "nonfinite-number")
            var token = String(v)
            if !token.contains(".") && !token.contains("e") && !token.contains("E") { token += ".0" }
            output += Array(token.utf8)
        case let .string(v): try quoted(v, to: &output)
        case let .array(values):
            try nc7JSONRequire(values.count <= 65536, "array-limit")
            output.append(91)
            for (index,item) in values.enumerated() {
                if index > 0 { output.append(44) }; try append(item, to: &output, depth: depth + 1, maximumBytes: maximumBytes)
            }
            output.append(93)
        case let .object(values):
            try nc7JSONRequire(values.count <= 65536, "object-limit")
            output.append(123)
            for (index,key) in values.keys.sorted().enumerated() {
                if index > 0 { output.append(44) }
                try quoted(key, to: &output); output.append(58)
                try append(values[key]!, to: &output, depth: depth + 1, maximumBytes: maximumBytes)
            }
            output.append(125)
        }
        try nc7JSONRequire(output.count <= maximumBytes, "checkpoint-size-limit")
    }
    private struct Parser {
        let bytes: [UInt8]
        var offset = 0
        mutating func space() { while offset < bytes.count && [9,10,13,32].contains(bytes[offset]) { offset += 1 } }
        mutating func take(_ byte: UInt8) -> Bool {
            if offset < bytes.count && bytes[offset] == byte { offset += 1; return true }; return false
        }
        mutating func literal(_ text: String, _ value: CandidateJSON) throws -> CandidateJSON {
            let token = Array(text.utf8)
            try nc7JSONRequire(offset + token.count <= bytes.count && Array(bytes[offset..<(offset + token.count)]) == token, "invalid-json")
            offset += token.count; return value
        }
        mutating func value(depth: Int) throws -> CandidateJSON {
            try nc7JSONRequire(depth <= 32, "json-depth-limit"); space()
            try nc7JSONRequire(offset < bytes.count, "unexpected-json-end")
            switch bytes[offset] {
            case 110: return try literal("null", .null)
            case 116: return try literal("true", .bool(true))
            case 102: return try literal("false", .bool(false))
            case 34: return .string(try string())
            case 91:
                offset += 1; space(); var values = [CandidateJSON]()
                if take(93) { return .array(values) }
                repeat {
                    try nc7JSONRequire(values.count < 65536, "array-limit")
                    values.append(try value(depth: depth + 1)); space()
                    if take(93) { return .array(values) }
                    try nc7JSONRequire(take(44), "expected-json-comma"); space()
                } while true
            case 123:
                offset += 1; space(); var fields = [CandidateText: CandidateJSON]()
                if take(125) { return .object(fields) }
                repeat {
                    try nc7JSONRequire(fields.count < 65536, "object-limit")
                    let key = try string()
                    try nc7JSONRequire(depth + 1 <= 32, "json-depth-limit")
                    try nc7JSONRequire(fields[key] == nil, "duplicate-json-key"); space()
                    try nc7JSONRequire(take(58), "expected-json-colon")
                    fields[key] = try value(depth: depth + 1); space()
                    if take(125) { return .object(fields) }
                    try nc7JSONRequire(take(44), "expected-json-comma"); space()
                } while true
            case 45,48...57: return try number()
            default: throw CandidateFailure("invalid-json")
            }
        }
        mutating func hex4() throws -> UInt32 {
            try nc7JSONRequire(offset + 4 <= bytes.count, "invalid-unicode-escape")
            var value: UInt32 = 0
            for _ in 0..<4 {
                let byte = bytes[offset]; offset += 1
                let digit: UInt32
                switch byte {
                case 48...57: digit = UInt32(byte - 48)
                case 65...70: digit = UInt32(byte - 65 + 10)
                case 97...102: digit = UInt32(byte - 97 + 10)
                default: throw CandidateFailure("invalid-unicode-escape")
                }
                value = value * 16 + digit
            }
            return value
        }
        mutating func string() throws -> CandidateText {
            try nc7JSONRequire(take(34), "expected-json-string"); var result = [UInt8]()
            while offset < bytes.count {
                let byte = bytes[offset]; offset += 1
                if byte == 34 {
                    guard let decoded = String(bytes: result, encoding: .utf8) else { throw CandidateFailure("invalid-utf8") }
                    try nc7JSONRequire(decoded.unicodeScalars.count <= 1024 * 1024, "string-limit")
                    return CandidateText(validatedUTF8: result)
                }
                try nc7JSONRequire(byte >= 32, "unescaped-control-character")
                if byte != 92 { result.append(byte); continue }
                try nc7JSONRequire(offset < bytes.count, "unexpected-json-end")
                let escape = bytes[offset]; offset += 1
                switch escape {
                case 34,47,92: result.append(escape)
                case 98: result.append(8)
                case 102: result.append(12)
                case 110: result.append(10)
                case 114: result.append(13)
                case 116: result.append(9)
                case 117:
                    let first = try hex4(); let scalar: UInt32
                    if (0xD800...0xDBFF).contains(first) {
                        try nc7JSONRequire(take(92) && take(117), "missing-low-surrogate")
                        let second = try hex4()
                        try nc7JSONRequire((0xDC00...0xDFFF).contains(second), "invalid-low-surrogate")
                        scalar = 0x10000 + ((first - 0xD800) << 10) + (second - 0xDC00)
                    } else {
                        try nc7JSONRequire(!(0xDC00...0xDFFF).contains(first), "unpaired-low-surrogate")
                        scalar = first
                    }
                    guard let unicode = UnicodeScalar(scalar) else { throw CandidateFailure("invalid-unicode") }
                    result += Array(String(unicode).utf8)
                default: throw CandidateFailure("invalid-json-escape")
                }
            }
            throw CandidateFailure("unterminated-string")
        }
        mutating func number() throws -> CandidateJSON {
            let start = offset; _ = take(45)
            try nc7JSONRequire(offset < bytes.count, "invalid-number")
            if take(48) {
                try nc7JSONRequire(offset == bytes.count || !(48...57).contains(bytes[offset]), "leading-zero")
            } else {
                try nc7JSONRequire(offset < bytes.count && (49...57).contains(bytes[offset]), "invalid-number")
                while offset < bytes.count && (48...57).contains(bytes[offset]) { offset += 1 }
            }
            var floating = false
            if take(46) {
                floating = true; let beginning = offset
                while offset < bytes.count && (48...57).contains(bytes[offset]) { offset += 1 }
                try nc7JSONRequire(offset > beginning, "invalid-fraction")
            }
            if take(101) || take(69) {
                floating = true; if !take(43) { _ = take(45) }; let beginning = offset
                while offset < bytes.count && (48...57).contains(bytes[offset]) { offset += 1 }
                try nc7JSONRequire(offset > beginning, "invalid-exponent")
            }
            let token = String(decoding: bytes[start..<offset], as: UTF8.self)
            if floating {
                guard let value = Double(token), value.isFinite else { throw CandidateFailure("nonfinite-number") }
                return .float64(value)
            }
            guard let value = Int64(token) else { throw CandidateFailure("integer-range") }
            return .integer(value)
        }
    }
}

