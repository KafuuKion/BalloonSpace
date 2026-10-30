#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
import Foundation

enum SelectedDryColdFailure: Error, CustomStringConvertible {
    case refused(String)
    var description: String { if case let .refused(s) = self { return s }; return "refused" }
}
func selectedColdRequire(_ condition: Bool, _ reason: String) throws {
    if !condition { throw SelectedDryColdFailure.refused(reason) }
}
indirect enum SelectedDryColdJSON: Equatable {
    case object([String: SelectedDryColdJSON]), array([SelectedDryColdJSON]), string(String), number(String), bool(Bool), null
    var object: [String: SelectedDryColdJSON]? { if case let .object(v) = self { return v }; return nil }
    var array: [SelectedDryColdJSON]? { if case let .array(v) = self { return v }; return nil }
    var string: String? { if case let .string(v) = self { return v }; return nil }
    func encoded() throws -> Data {
        func text(_ value: SelectedDryColdJSON) throws -> String {
            switch value {
            case let .object(o): return "{" + (try o.keys.sorted().map { try text(.string($0)) + ":" + text(o[$0]!) }).joined(separator:",") + "}"
            case let .array(a): return "[" + (try a.map(text)).joined(separator:",") + "]"
            case let .string(s): return String(data: try JSONEncoder().encode(s), encoding:.utf8)!
            case let .number(n): return n
            case let .bool(b): return b ? "true" : "false"
            case .null: return "null"
            }
        }
        return Data(try text(self).utf8)
    }
}
/// Strict lexical parser retains number spelling, detects duplicate decoded keys,
/// rejects invalid UTF-8/escapes, and bounds depth/token count before decoding.
struct SelectedDryColdParser {
    var bytes: [UInt8]; var offset = 0; var tokens = 0
    static let maxBytes = 2 * 1024 * 1024
    static func parse(_ data: Data) throws -> SelectedDryColdJSON {
        try selectedColdRequire(data.count <= maxBytes, "document byte limit")
        try selectedColdRequire(String(data:data,encoding:.utf8) != nil, "invalid UTF8")
        var p = SelectedDryColdParser(bytes:Array(data)); let v = try p.value(0)
        p.white(); try selectedColdRequire(p.offset == p.bytes.count, "trailing data"); return v
    }
    mutating func white() { while offset < bytes.count && [9,10,13,32].contains(bytes[offset]) { offset += 1 } }
    mutating func take(_ b: UInt8) throws { try selectedColdRequire(offset < bytes.count && bytes[offset] == b, "unexpected token"); offset += 1 }
    mutating func string() throws -> String {
        let start = offset; try take(34)
        while offset < bytes.count {
            if bytes[offset] == 34 {
                offset += 1
                do { return try JSONDecoder().decode(String.self, from:Data(bytes[start..<offset])) }
                catch { throw SelectedDryColdFailure.refused("invalid string escape") }
            }
            try selectedColdRequire(bytes[offset] >= 32, "unescaped control")
            if bytes[offset] == 92 { offset += 1; try selectedColdRequire(offset < bytes.count, "truncated escape") }
            offset += 1
        }
        throw SelectedDryColdFailure.refused("unterminated string")
    }
    mutating func value(_ depth: Int) throws -> SelectedDryColdJSON {
        tokens += 1; try selectedColdRequire(depth <= 32 && tokens <= 200_000, "SelectedDryColdJSON structural limit")
        white(); try selectedColdRequire(offset < bytes.count, "unexpected EOF")
        let first = bytes[offset]
        if first == 34 { return .string(try string()) }
        if first == 123 {
            offset += 1; white(); var result:[String:SelectedDryColdJSON] = [:]
            if offset < bytes.count && bytes[offset] == 125 { offset += 1; return .object(result) }
            while true {
                white(); let key = try string(); try selectedColdRequire(result[key] == nil, "duplicate key: \(key)")
                white(); try take(58); result[key] = try value(depth+1); white()
                if offset < bytes.count && bytes[offset] == 125 { offset += 1; return .object(result) }
                try take(44)
            }
        }
        if first == 91 {
            offset += 1; white(); var result:[SelectedDryColdJSON] = []
            if offset < bytes.count && bytes[offset] == 93 { offset += 1; return .array(result) }
            while true {
                result.append(try value(depth+1)); white()
                if offset < bytes.count && bytes[offset] == 93 { offset += 1; return .array(result) }
                try take(44)
            }
        }
        for (word,result) in [("true",SelectedDryColdJSON.bool(true)),("false",SelectedDryColdJSON.bool(false)),("null",SelectedDryColdJSON.null)] {
            let literal = Array(word.utf8)
            if bytes[offset...].starts(with:literal) { offset += literal.count; return result }
        }
        let start = offset
        if bytes[offset] == 45 { offset += 1 }
        try selectedColdRequire(offset < bytes.count, "truncated number")
        if bytes[offset] == 48 { offset += 1 }
        else {
            try selectedColdRequire((49...57).contains(bytes[offset]), "invalid number")
            while offset < bytes.count && (48...57).contains(bytes[offset]) { offset += 1 }
        }
        if offset < bytes.count && bytes[offset] == 46 {
            offset += 1; let digit = offset
            while offset < bytes.count && (48...57).contains(bytes[offset]) { offset += 1 }
            try selectedColdRequire(offset > digit, "missing fraction")
        }
        if offset < bytes.count && [69,101].contains(bytes[offset]) {
            offset += 1
            if offset < bytes.count && [43,45].contains(bytes[offset]) { offset += 1 }
            let digit = offset
            while offset < bytes.count && (48...57).contains(bytes[offset]) { offset += 1 }
            try selectedColdRequire(offset > digit, "missing exponent")
        }
        return .number(String(decoding:bytes[start..<offset],as:UTF8.self))
    }
}
struct SelectedDryColdFields {
    let raw:[String:SelectedDryColdJSON]
    init(_ value:SelectedDryColdJSON, _ keys:[String], optional:[String] = []) throws {
        guard let raw=value.object else { throw SelectedDryColdFailure.refused("expected object") }
        try selectedColdRequire(Set(keys).isSubset(of:Set(raw.keys)) && Set(raw.keys).isSubset(of:Set(keys+optional)), "missing/unknown keys: \(Set(raw.keys).symmetricDifference(Set(keys)).sorted())")
        self.raw=raw
    }
    func value(_ name:String)->SelectedDryColdJSON { raw[name]! }
    func string(_ name:String)throws->String { guard let s=raw[name]?.string else { throw SelectedDryColdFailure.refused("expected string: \(name)") }; return s }
    func integer(_ name:String, _ range:ClosedRange<Int>)throws->Int {
        guard case let .number(n)=raw[name], let i=Int(n), String(i)==n, range.contains(i) else { throw SelectedDryColdFailure.refused("invalid integer: \(name)") }; return i
    }
    func boolean(_ name:String)throws->Bool { guard case let .bool(v)=raw[name] else { throw SelectedDryColdFailure.refused("expected boolean: \(name)") }; return v }
    func array(_ name:String, max:Int)throws->[SelectedDryColdJSON] { guard let a=raw[name]?.array, a.count<=max else { throw SelectedDryColdFailure.refused("array limit/type: \(name)") }; return a }
}
struct SelectedDryColdBits: Equatable {
    let bits:UInt64
    var value:Double { Double(bitPattern:bits) }
    init(_ raw:SelectedDryColdJSON) throws {
        guard let s=raw.string, s.count==16, s.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }), let bits=UInt64(s,radix:16), Double(bitPattern:bits).isFinite else { throw SelectedDryColdFailure.refused("invalid finite binary64 bits") }
        self.bits=bits
    }
}

#endif
