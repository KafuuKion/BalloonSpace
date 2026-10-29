import Foundation

public enum MaterialCurveJSON {
    public static func validate(_ data: Data, maxBytes: Int = 1_048_576) throws {
        guard data.count <= maxBytes else { throw MaterialCurveFailure.corruptArchive }
        var scanner = Scanner(bytes: Array(data))
        try scanner.value(depth: 0); scanner.space()
        guard scanner.index == scanner.bytes.count else { throw MaterialCurveFailure.corruptArchive }
    }
    private struct Scanner {
        let bytes: [UInt8]
        var index = 0
        mutating func space() { while index < bytes.count && [9, 10, 13, 32].contains(bytes[index]) { index += 1 } }
        mutating func take(_ token: UInt8) throws {
            space(); guard index < bytes.count && bytes[index] == token else { throw MaterialCurveFailure.corruptArchive }; index += 1
        }
        mutating func string() throws -> String {
            space(); let start = index; try take(34)
            while index < bytes.count {
                let token = bytes[index]; index += 1
                if token == 34 { return try JSONDecoder().decode(String.self, from: Data(bytes[start..<index])) }
                if token == 92 { guard index < bytes.count else { throw MaterialCurveFailure.corruptArchive }; index += 1 }
            }
            throw MaterialCurveFailure.corruptArchive
        }
        mutating func value(depth: Int) throws {
            guard depth <= 64 else { throw MaterialCurveFailure.corruptArchive }
            space(); guard index < bytes.count else { throw MaterialCurveFailure.corruptArchive }
            switch bytes[index] {
            case 123:
                index += 1; space(); var keys = Set<String>()
                if index < bytes.count && bytes[index] == 125 { index += 1; return }
                while true {
                    let key = try string(); guard keys.insert(key).inserted else { throw MaterialCurveFailure.corruptArchive }
                    try take(58); try value(depth: depth + 1); space()
                    guard index < bytes.count else { throw MaterialCurveFailure.corruptArchive }
                    if bytes[index] == 125 { index += 1; return }; try take(44)
                }
            case 91:
                index += 1; space()
                if index < bytes.count && bytes[index] == 93 { index += 1; return }
                while true {
                    try value(depth: depth + 1); space()
                    guard index < bytes.count else { throw MaterialCurveFailure.corruptArchive }
                    if bytes[index] == 93 { index += 1; return }; try take(44)
                }
            case 34: _ = try string()
            default:
                let start = index
                while index < bytes.count && ![9, 10, 13, 32, 44, 93, 125].contains(bytes[index]) { index += 1 }
                guard index > start else { throw MaterialCurveFailure.corruptArchive }
            }
        }
    }
}
