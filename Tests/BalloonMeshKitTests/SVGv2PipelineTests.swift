import Testing
import Foundation
@testable import BalloonCore
@testable import BalloonMeshKit

@Suite("SVGv2Pipeline Single Contract Tests")
struct SVGv2PipelineTests {
    private static let cuteCloudSVG = """
    <svg viewBox="0 0 200 200" xmlns="http://www.w3.org/2000/svg">
      <path d="M 100 185 C 145 185 185 152 185 108 C 185 72 162 42 128 32 C 118 18 100 15 100 15 C 100 15 82 18 72 32 C 38 42 15 72 15 108 C 15 152 55 185 100 185 Z" fill="#ffd6e7"/>
    </svg>
    """

    private static let holeRingSVG = """
    <svg viewBox="0 0 200 200" xmlns="http://www.w3.org/2000/svg">
      <path fill-rule="evenodd" d="M 100 15 C 148 15 185 52 185 100 C 185 148 148 185 100 185 C 52 185 15 148 15 100 C 15 52 52 15 100 15 Z M 100 62 C 79 62 62 79 62 100 C 62 121 79 138 100 138 C 121 138 138 121 138 100 C 138 79 121 62 100 62 Z" fill="#cce8ff"/>
    </svg>
    """

    @Test("SVG v2 pipeline produces Schema v2 asset for simple and hole-bearing SVGs with JSON roundtrip")
    func testSimpleAndHoleSVGToV2Roundtrip() throws {
        for (idx, item) in [
            (shape: "custom:cloud", svg: Self.cuteCloudSVG, holes: 0),
            (shape: "custom:ring", svg: Self.holeRingSVG, holes: 1),
        ].enumerated() {
            var opts = SVGv2Pipeline.Options(shapeName: item.shape)
            opts.targetStandardDiameterMeters = 0.3048
            let v2 = try SVGv2Pipeline.buildAssetV2(fromSVGData: Data(item.svg.utf8), options: opts)

            #expect(v2.schema == BalloonMeshAssetV2.schemaVersion)
            #expect(v2.shape == item.shape)
            #expect(v2.loops.count == 1 + item.holes, "case \(idx) hole count")
            let oc = v2.loops[0].count
            #expect(v2.restPositions.count == v2.vertexCount)
            #expect(v2.referenceOutlines.deflated.count == v2.vertexCount)
            #expect(v2.referenceOutlines.standard.count == v2.vertexCount)
            #expect(v2.referenceOutlines.max.count == v2.vertexCount)

            // Non-knot adjacent edge ratio invariant (<= 1.25x)
            var worstAdj = 1.0
            for i in 3..<(oc - 4) {
                let a = v2.restEdgeLengths[i], b = v2.restEdgeLengths[i + 1]
                worstAdj = max(worstAdj, max(a / b, b / a))
            }
            #expect(worstAdj <= 1.25, "\(item.shape) worstAdj=\(worstAdj)")

            // Harmonic weights positive and finite UV centroid
            for mw in v2.interior.meanValueWeights {
                let sum = mw.weights.reduce(0.0, +)
                #expect(abs(sum - 1.0) < 1e-4)
                #expect((mw.weights.min() ?? 0.0) >= -1e-6)
            }
            #expect(v2.uvCentroid.x.isFinite && v2.uvCentroid.y.isFinite)

            // Codable JSON roundtrip & legacy renderer bridge
            let encoded = try JSONEncoder().encode(v2)
            let decoded = try BalloonMeshAssetV2.load(encoded)
            #expect(decoded == v2)
            let legacy = decoded.toLegacyAsset()
            #expect(legacy.shape == item.shape)
            #expect(legacy.vertexCount == decoded.vertexCount)
            #expect(legacy.interior.triangles.count == decoded.interior.triangles.count)
        }
    }
}
