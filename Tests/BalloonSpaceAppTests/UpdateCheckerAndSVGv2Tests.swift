import Foundation
import Testing
@testable import BalloonSpace

@Suite("Auto-Update & Pure-Swift SVGv2 Authoring")
struct UpdateCheckerAndSVGv2Tests {
    @Test("Semantic version comparison handles v-prefix, patch/minor/major bumps, and pre-release tags")
    func testVersionComparison() {
        #expect(UpdateChecker.isVersionNewer("2.0.1", than: "2.0.0"))
        #expect(UpdateChecker.isVersionNewer("v2.1.0", than: "2.0.0"))
        #expect(UpdateChecker.isVersionNewer("3.0.0", than: "2.9.9"))
        #expect(!UpdateChecker.isVersionNewer("2.0.0", than: "2.0.0"))
        #expect(!UpdateChecker.isVersionNewer("1.9.9", than: "2.0.0"))
        #expect(UpdateChecker.isVersionNewer("v2.0.1-rc.1", than: "2.0.0"))
    }

    @Test("GitHub latest release JSON parser extracts tag, version, URL, and release notes")
    func testParseLatestReleaseJSON() throws {
        let json = """
        {
          "tag_name": "v2.1.0",
          "html_url": "https://github.com/KafuuKion/BalloonSpace/releases/tag/v2.1.0",
          "body": "Bug fixes and improvements."
        }
        """.data(using: .utf8)!
        let info = try #require(UpdateChecker.parseLatestReleaseJSON(json))
        #expect(info.tagName == "v2.1.0")
        #expect(info.version == "2.1.0")
        #expect(info.htmlURL.absoluteString == "https://github.com/KafuuKion/BalloonSpace/releases/tag/v2.1.0")
        #expect(info.notes == "Bug fixes and improvements.")

        let bad = Data("{}".utf8)
        #expect(UpdateChecker.parseLatestReleaseJSON(bad) == nil)
    }

    @Test("Custom shape authoring is always available via pure-Swift SVGv2Pipeline")
    func testPureSwiftSVGv2Available() {
        #expect(CustomShapeAuthoringProvider.availableInProfile)
        #expect(CustomShapeAuthoringProvider.pipelineRevision.contains("svg-v2"))
    }
}
