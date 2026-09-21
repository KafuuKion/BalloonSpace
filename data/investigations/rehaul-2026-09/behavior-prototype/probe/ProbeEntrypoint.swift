@main
enum ProbeEntrypoint {
    static func main() throws {
        try ProbeProgram.main { $0.makeReferenceShape() }
    }
}
