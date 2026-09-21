import Foundation

@main
enum SharedEntrypoint {
    static func main() throws {
        try ProbeProgram.main(domain: .materialTriangles) { asset in
            try asset.makeSharedInflationReference()
        }
    }
}
