import Foundation
import Testing
@testable import BalloonSpace

@Suite struct SettingsDecodeRecoveryTests {
    @Test func invalidFieldsAreReportedButMissingLegacyFieldsAreNot() throws {
        let raw = try CandidateJSONCodec.decode(Data(#"{"schemaVersion":9,"defaultBalloonCount":"bad","gravity":7.5}"#.utf8))
        let admitted = try NC7StableValidation.admittedSettings(raw)
        #expect(admitted.settings.defaultBalloonCount == AppSettings().defaultBalloonCount)
        #expect(admitted.settings.gravity == 7.5)
        #expect(admitted.resetFields == ["defaultBalloonCount"])
    }

    @Test func validOldAndCurrentFieldsHaveNoDecodeNotice() throws {
        let raw = try CandidateJSONCodec.decode(Data(#"{"schemaVersion":9,"defaultBalloonCount":3,"gravity":7.5}"#.utf8))
        let admitted = try NC7StableValidation.admittedSettings(raw)
        #expect(admitted.settings.defaultBalloonCount == 3)
        #expect(admitted.settings.gravity == 7.5)
        #expect(admitted.resetFields.isEmpty)
    }

    @Test func repairedSettingsPreserveOriginalEnvelopeInHistory() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("settings-decode-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let lease = try NC7StableLease(root: root, identity: CandidateJSON.object([String: CandidateJSON]())) { kind, raw in
            try NC7StableValidation.payload(kind, raw, bindings: [:])
        }
        defer { try? lease.closeAfterDrain() }
        let original = try CandidateJSONCodec.decode(Data(#"{"schemaVersion":9,"defaultBalloonCount":"bad","gravity":7.5}"#.utf8))
        #expect(try lease.save("settings.json", kind: "settings", payload: original) == .durable)
        let before = try Data(contentsOf: root.appendingPathComponent("settings.json"))
        let payload = try lease.payload("settings.json", kind: "settings", validating: NC7StableValidation.admittedSettings)
        let decoded = try #require(payload)
        #expect(decoded.resetFields == ["defaultBalloonCount"])
        let fixed = try NC7StableValidation.json(decoded.settings)
        #expect(try lease.save("settings.json", kind: "settings", payload: fixed) == .durable)
        let history = try #require(lease.recordNames(prefix: "history-settings-").first)
        #expect(try Data(contentsOf: root.appendingPathComponent(history)) == before)
    }

}
