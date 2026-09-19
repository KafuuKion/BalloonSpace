"""核对逐行填充与原奇偶射线的七资产结果。只验证掩码优化，不验物理水面。"""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[3]
renderer = (root / "Sources/BalloonSpace/BalloonRenderer.swift").read_text()
start = renderer.index("        var pixels = [UInt8]", renderer.index("private func liquidRegionTexture"))
end = renderer.index("        pixels.withUnsafeBytes", start)
scanline = renderer[start:end]
reference = r"""
var pixels = [UInt8](repeating: 0, count: side * side)
for y in 0..<side {
    let v = (Double(y) + 0.5) / Double(side)
    for x in 0..<side {
        let u = (Double(x) + 0.5) / Double(side)
        for (region, polygon) in polygons.enumerated() {
            var inside = false
            for i in polygon.indices {
                let a = polygon[i], b = polygon[(i + 1) % polygon.count]
                if (a.y > v) != (b.y > v), u < (b.x-a.x)*(v-a.y)/(b.y-a.y)+a.x { inside.toggle() }
            }
            if inside { pixels[y * side + x] = UInt8(region + 1); break }
        }
    }
}
"""
source = "import Foundation\nstruct Point: Decodable { var x: Double; var y: Double }\n"
for name, code in [("reference", reference), ("scanline", scanline)]:
    source += f"func {name}(_ polygons: [[Point]], _ side: Int) -> [UInt8] {{\n{code}\nreturn pixels\n}}\n"
source += r"""
struct Asset: Decodable {
    struct Chamber: Decodable { var vertexIDs: [Int] }
    struct Interior: Decodable { var uv: [Point] }
    var chambers: [Chamber]; var interior: Interior
}
var rows: [[String: Any]] = []
for shape in ["bunny", "rabbit-cookie", "heart", "round", "donut", "notes", "treble"] {
    let file = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
    let asset = try JSONDecoder().decode(Asset.self, from: Data(contentsOf: file))
    let polygons = asset.chambers.prefix(6).map { $0.vertexIDs.map { asset.interior.uv[$0] } }
    let start = ProcessInfo.processInfo.systemUptime
    let old = reference(polygons, 512)
    let middle = ProcessInfo.processInfo.systemUptime
    let new = scanline(polygons, 512)
    let end = ProcessInfo.processInfo.systemUptime
    let differences = zip(old, new).filter { $0 != $1 }.count
    rows.append(["shape": shape, "differentPixels": differences,
                 "referenceSeconds": middle-start, "scanlineSeconds": end-middle])
    precondition(differences == 0, "\(shape)掩码不一致")
}
print(String(data: try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys]), encoding: .utf8)!)
"""
work = Path(tempfile.mkdtemp(prefix="balloon-liquid-mask-"))
(work / "main.swift").write_text(source)
subprocess.run(["swiftc", "-O", "-module-cache-path", str(work / "cache"), str(work / "main.swift"), "-o", str(work / "check")], check=True)
subprocess.run([str(work / "check"), str(root)], check=True)
