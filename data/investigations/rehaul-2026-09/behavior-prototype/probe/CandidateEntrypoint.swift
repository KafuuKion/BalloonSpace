@main
enum CandidateEntrypoint {
    static func main() throws {
        try ProbeProgram.main { $0.makeNormalSlackReferenceShape() }
    }
}
