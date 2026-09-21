import Foundation

@main
enum LocalShapeEntrypoint {
    static func main() throws {
        try ProbeProgram.main(domain: .materialTriangles) { asset in
            try asset.makeLocalShapeReference()
        }
    }
}
