import Foundation
import Testing
import BalloonCore
import BalloonSolverV3
@testable import BalloonSpace

@Suite struct SVGImportRegressionTests {
    private static let twoHoleSVG = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("BalloonMeshKitTests/Fixtures/SVGOutline/syn-twohole-ice-front.svg")

    private static let star = """
    <svg viewBox="0 0 240 240" xmlns="http://www.w3.org/2000/svg">
      <path d="M 120 20 C 138 20 148 56 164 68 C 180 80 218 80 222 98 C 226 116 194 140 188 158 C 182 176 198 212 182 222 C 166 232 138 206 120 206 C 102 206 74 232 58 222 C 42 212 58 176 52 158 C 46 140 14 116 18 98 C 22 80 60 80 76 68 C 92 56 102 20 120 20 Z" fill="#ffe0aa"/>
    </svg>
    """

    @Test @MainActor
    func bothNeckLengthsCanBeAddedAndReloaded() async throws {
        let workspace = FileManager.default.temporaryDirectory.appendingPathComponent("balloon-svg-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: workspace) }
        let root = workspace.appendingPathComponent("custom-shapes")
        let starURL = workspace.appendingPathComponent("star.svg")
        try Data(Self.star.utf8).write(to: starURL)

        var expected: [CustomShapeCandidateStore.Snapshot] = []
        var lastTwoHoleDraft: CustomShapeRecord?
        for (source, holeCount) in [(starURL, 0), (Self.twoHoleSVG, 2)] {
            var geometry: [(neckReach: Double, lipWidth: Double, area: Double)] = []
            for length in [0.6, 1.5] {
                let wizard = CustomShapeDraftWizardModel(store: CustomShapeStore(root: root))
                let selection = CustomShapeSelectedAssetsStore(root: root)
                var added: CustomShapeCandidateStore.Snapshot?
                wizard.onUseCandidate = { snapshot in
                    try selection.select(snapshot)
                    added = snapshot
                }
                await wizard.readFile(source)
                let document = try #require(wizard.document)
                wizard.options = try .init(neckLengthMultiplier: length, previewFrame: document.frame)
                let saved = await wizard.save()
                let record = try #require(saved)
                if holeCount == 2 { lastTwoHoleDraft = record }
                await wizard.setAuthoringEnabled(true)
                try #require(wizard.canGenerate)
                wizard.startGeneration()
                await wizard.waitForGeneration()
                #expect(wizard.authoringStatus == .completed, "\(source.lastPathComponent) \(length): \(wizard.authoringStatus.text)")
                let generated = try #require(wizard.generationResult)
                let preview = try #require(wizard.generatedPreview)
                let asset = try #require(CustomShapeAuthoringProvider.assetV2(from: generated))
                let report = try #require(preview.validationReport)
                #expect(preview.usesRuntimeBody && preview.boundaryDisposition == .v3ValidationPassed)
                #expect(report.passed && report.checkedDynamicSteps == 30)
                #expect(report.minimumTriangleArea > 0 && report.minimumHoleAreaRatio >= 0.30)
                #expect(asset.loops.count == holeCount + 1 && preview.loops.count == holeCount + 1)
                try #require(wizard.canUseCandidate, "\(wizard.candidateAdmissionIssue ?? "candidate unavailable")")
                wizard.useCandidate()
                #expect(added == generated)
                expected.append(generated)

                let pose = asset.referenceOutlines.standard
                let lips = asset.nozzle.lips.map { pose[$0] }
                let mouth = (lips[0] + lips[1]) * 0.5
                let minProjection = pose.prefix(asset.loops[0].count).map { $0.dot(asset.nozzle.axis) }.min()!
                geometry.append((mouth.dot(asset.nozzle.axis) - minProjection, lips[0].distance(to: lips[1]),
                                 BalloonMeshAssetV2.netSignedArea(positions: pose, loops: asset.loops)))
            }
            #expect(geometry[1].neckReach - geometry[0].neckReach > 0.008)
            #expect(abs(geometry[1].lipWidth - geometry[0].lipWidth) < 1e-8)
            #expect(abs(geometry[1].area / geometry[0].area - 1) < 0.10)
        }

        // A new editor and store use the saved request, exact mesh, and report.
        let record = try #require(lastTwoHoleDraft)
        let reopened = CustomShapeDraftWizardModel(store: CustomShapeStore(root: root))
        reopened.onUseCandidate = { _ in }
        await reopened.restore(id: record.id, expectedRevision: record.revision)
        await reopened.setAuthoringEnabled(true)
        let previouslyGenerated = try #require(expected.last)
        #expect(reopened.options == record.options)
        #expect(reopened.generationResult == previouslyGenerated)
        #expect(reopened.canUseCandidate)

        // A failed generation leaves the old immutable selection and published result.
        let frame = try #require(reopened.document?.frame)
        reopened.options = try .init(neckSelection: .nozzle(base: .init(x: 0.5, y: 0.65), directionX: 0, directionY: -1),
                                     previewFrame: frame)
        let savedBad = await reopened.save()
        try #require(savedBad != nil)
        reopened.startGeneration()
        await reopened.waitForGeneration()
        #expect(reopened.authoringStatus == .refused("nozzle_selection"))
        #expect(reopened.generationResult == previouslyGenerated)
        #expect(!reopened.canUseCandidate)

        let selections = try CustomShapeSelectedAssetsStore(root: root).loadSelected()
        #expect(selections == expected)
        let world = SolverV3RuntimeWorld()
        for selected in selections {
            let asset = try #require(CustomShapeAuthoringProvider.assetV2(from: selected))
            world.registerAssetV2(asset)
            #expect(world.registeredAssetsV2[asset.shape] == asset)
            let born = world.step(dt: 0, commands: [.addBalloon(shape: .custom(asset.shape), color: .rose, count: 1)])
                .balloons.first { $0.shape.rawValue == asset.shape }
            #expect(born?.loopSizes == asset.loops.map(\.count))
        }
    }

    @Test @MainActor
    func selfIntersectingClosedPathIsNotAdmitted() async throws {
        let workspace = FileManager.default.temporaryDirectory.appendingPathComponent("balloon-crossed-svg-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: workspace) }
        let wizard = CustomShapeDraftWizardModel(store: CustomShapeStore(root: workspace.appendingPathComponent("custom-shapes")))
        let crossed = workspace.appendingPathComponent("crossed.svg")
        // Nonzero signed area, one true crossing, and an explicit return to the start.
        let svg = """
        <svg viewBox="0 0 200 200" xmlns="http://www.w3.org/2000/svg">
          <path d="M20 20 L180 180 L20 180 L120 20 L20 20 Z" fill="#ffe0aa"/>
        </svg>
        """
        try Data(svg.utf8).write(to: crossed)
        await wizard.readFile(crossed)
        let saved = await wizard.save()
        try #require(saved != nil)
        await wizard.setAuthoringEnabled(true)
        try #require(wizard.canGenerate)
        wizard.onUseCandidate = { _ in Issue.record("Crossed outlines must not be published") }
        wizard.startGeneration()
        await wizard.waitForGeneration()
        #expect(wizard.authoringStatus == .refused(CustomShapeAuthoringStatus.refusalCode(
            for: CustomShapeNeckCutGeometry.PreparationError.invalidTopology)))
        #expect(wizard.generationResult == nil && !wizard.canUseCandidate)
    }

    @Test @MainActor
    func invalidSVGDoesNotReplaceDraft() async throws {
        let workspace = FileManager.default.temporaryDirectory.appendingPathComponent("balloon-invalid-svg-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: workspace) }
        let wizard = CustomShapeDraftWizardModel(store: CustomShapeStore(root: workspace.appendingPathComponent("custom-shapes")))
        let invalid = workspace.appendingPathComponent("invalid.svg")
        try Data("<svg><path".utf8).write(to: invalid)
        await wizard.readFile(Self.twoHoleSVG)
        let source = try #require(wizard.document?.sourceSVG)
        await wizard.readFile(invalid)
        #expect(wizard.errorMessage?.isEmpty == false)
        #expect(wizard.document?.sourceSVG == source)
        #expect(!wizard.canGenerate && !wizard.canUseCandidate)
    }
}
