import Foundation
import BalloonCore

struct Snapshot: Codable {
    let outer: [[UInt64]]
    let holes: [[[UInt64]]]
    let nozzleBase: [UInt64]
    let nozzleDirection: [UInt64]
    let decalFound: Bool
    let bodyAreaPx: UInt64
    let decalWidthPx: UInt64?
    let decalHeightPx: UInt64?
}
func bits(_ value: Vector2) -> [UInt64] { [value.x.bitPattern, value.y.bitPattern] }
let arguments = Array(CommandLine.arguments.dropFirst())
let out = URL(fileURLWithPath: arguments[0], isDirectory: true)
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
for path in arguments.dropFirst() {
    let url = URL(fileURLWithPath: path)
    let ex = try SVGOutlineParser.parse(fileURL: url).extract()
    let snapshot = Snapshot(outer: ex.outer.map(bits), holes: ex.holes.map { $0.map(bits) }, nozzleBase: bits(ex.nozzleBase), nozzleDirection: bits(ex.nozzleDirection), decalFound: ex.decalFound, bodyAreaPx: ex.bodyAreaPx.bitPattern, decalWidthPx: ex.decalWidthPx?.bitPattern, decalHeightPx: ex.decalHeightPx?.bitPattern)
    try encoder.encode(snapshot).write(to: out.appendingPathComponent(url.lastPathComponent + ".json"))
    print("\(url.lastPathComponent): outer=\(ex.outer.count), holes=\(ex.holes.map(\.count)), decal=\(ex.decalFound)")
}
