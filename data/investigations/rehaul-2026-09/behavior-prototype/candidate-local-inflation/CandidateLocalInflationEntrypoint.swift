import Foundation

@main
enum CandidateLocalInflationEntrypoint {
    static func main() throws {
        try ProbeProgram.main(domain: .materialTriangles) { asset in
            try asset.makeLocalInflationReference()
        }
    }
}
