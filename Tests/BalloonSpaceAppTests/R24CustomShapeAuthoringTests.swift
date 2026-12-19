import CoreGraphics
import Foundation
import Testing
import BalloonCore
import BalloonMeshKit
@testable import BalloonSpace

@Suite struct R24CustomShapeAuthoringTests {
    private static let source = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("BalloonMeshKitTests/Fixtures/SVGOutline/syn-twohole-ice-front.svg")

    @Test func checksBothShoulderLimitsAndPreservesAnExplicitHeight() throws {
        typealias Boundary = CustomShapeStandardNeckBoundary
        let shoulders = [Boundary.Shoulder(rise: 0.080, width: 0.010, slope: 1),
                         Boundary.Shoulder(rise: 0.075, width: 0.030, slope: 0)]
        let tolerance = 1e-10
        let fitted = try Boundary.transitionHeight(requested: 0.080, shoulders: shoulders,
                                                   tolerance: tolerance, policy: .fitDefault)
        #expect(fitted < 0.030 && fitted > 0.0299)
        #expect(throws: Boundary.PreparationError.transitionHeightLimit(fitted)) {
            try Boundary.transitionHeight(requested: 0.080, shoulders: shoulders,
                                          tolerance: tolerance, policy: .reportLimit)
        }
        let passing = [Boundary.Shoulder(rise: 0.023, width: 0.010, slope: 1)]
        let unchanged = try Boundary.transitionHeight(requested: 0.022, shoulders: passing,
                                                      tolerance: tolerance, policy: .fitDefault)
        #expect(unchanged == 0.022)
    }

    @Test func fitsTheSamePickedNozzleAndKeepsBothHoles() throws {
        let document = try CustomShapeImportPreviewDocument.read(fileURL: Self.source)
        let layout = try CustomShapeImportPreviewLayout(frame: document.frame,
            viewport: CGRect(x: 0, y: 0, width: 600, height: 600))
        var selection = try CustomShapeImportPreviewSession(document: document)
        try selection.setNozzle(start: layout.svgPoint(CGPoint(x: 500, y: 650)),
                                end: layout.svgPoint(CGPoint(x: 500, y: 690)), layout: layout)
        try selection.setNeckLength(1.10)
        let input = try CustomShapeGeometryInput.prepare(id: CustomShapeID(), sourceSVG: document.sourceSVG,
            expectedSourceSHA256: CustomShapeDigest.sha256(document.sourceSVG), options: selection.options())
        let defaults = CustomShapeImportOptions.StandardNeckConnection.defaults
        let cut = try CustomShapeNeckCutGeometry.prepare(input: input,
            cutDepthMeters: defaults.cutDepthSVGUnits * input.conversionRecipe.metersPerSVGUnit,
            boundaryToleranceMeters: 1e-9)
        let recipe = CustomShapeStandardNeckBoundary.Recipe(referenceRecipeID: FrozenRoundStandardNeckProfile.recipeID,
            referenceSHA256: FrozenRoundStandardNeckProfile.sourceSHA256, transitionHeightMeters: defaults.transitionHeightMeters,
            transitionSegments: 12)
        let fitted = try CustomShapeStandardNeckBoundary.prepare(cut: cut, recipe: recipe, transitionPolicy: .fitDefault)
        #expect(abs(fitted.recipe.transitionHeightMeters - 0.05954) < 0.0002)
        #expect(fitted.cut == cut)
        #expect(fitted.holes == input.holes && fitted.holes.count == 2)
        let expectedError = CustomShapeStandardNeckBoundary.PreparationError.transitionHeightLimit(fitted.recipe.transitionHeightMeters)
        #expect(throws: expectedError) {
            try CustomShapeStandardNeckBoundary.prepare(cut: cut, recipe: recipe, transitionPolicy: .reportLimit)
        }

        let standardSpacing = Triangulator.Options().steinerSpacingFactor
        let polygons = [fitted.outer] + fitted.holes
        let points = polygons.flatMap { $0 }
        var start = 0
        let loops = polygons.enumerated().map { index, polygon in
            defer { start += polygon.count }
            return LoopInfo(kind: index == 0 ? .outer : .hole, start: start, count: polygon.count)
        }
        // Calculate both upper bounds for the evidence log without allocating either grid.
        let ceiling = Int.max
        let estimateLimits = CustomShapeStandardMeshBuilder.Limits(boundaryVertices: ceiling, regions: ceiling,
            regionEdges: ceiling, latticeCandidates: ceiling, totalVertices: ceiling, triangles: ceiling,
            denseWeightCells: ceiling, quadraticPairs: ceiling, recoveryScanProxy: ceiling)
        func logBudget(spacing: Double) throws {
            var options = Triangulator.Options()
            options.steinerSpacingFactor = spacing
            let estimate = try CustomShapeStandardMeshBuilder.preflight(positions: points, loops: loops,
                options: options, limits: estimateLimits)
            print("R24 spacing=\(spacing) boundary=\(points.count) candidates<=\(estimate.latticeCandidateUpperBound) " +
                  "vertices<=\(estimate.totalVertexUpperBound) denseWeights<=\(estimate.denseWeightCellUpperBound) " +
                  "recoveryScanProxy=\(estimate.recoveryScanProxy)")
        }
        try logBudget(spacing: 1)
        try logBudget(spacing: standardSpacing)

        let record = CustomShapeRecord(schema: 1, id: input.id, revision: UUID(), displayName: "R24 Two Holes",
            originalFilename: document.originalFilename, savedAt: Date(), options: input.requestedOptions,
            sourceSHA256: input.sourceSHA256, assetSHA256: nil, generation: nil, certification: nil)
        let prepared: CustomShapeGenerationPreparation.Prepared
        do {
            prepared = try CustomShapeGenerationPreparation.prepare(
                draft: CustomShapeDraftFiles(record: record, sourceSVG: document.sourceSVG),
                recipe: .singleRegion(transitionHeightMeters: defaults.transitionHeightMeters),
                automaticallyFitTransitionHeight: true)
        } catch {
            Issue.record("R24 preparation failed with \(String(reflecting: type(of: error))): \(error)")
            return
        }
        #expect(prepared.input.holes == input.holes)
        #expect(prepared.recipe.transitionHeightMeters == fitted.recipe.transitionHeightMeters)
        let sampled = CustomShapeStandardMeshBuilder.Boundary(fitted).sampledForRuntime()
        let sampling = try #require(prepared.recipe.contourSampling)
        #expect(sampling == sampled.sampling)
        #expect(sampling.toleranceMeters <= 0.00025)
        #expect(sampled.holes.count == fitted.holes.count)
        #expect(sampled.outer.map(\.x).min() == fitted.outer.map(\.x).min())
        #expect(sampled.outer.map(\.x).max() == fitted.outer.map(\.x).max())
        #expect(sampled.outer.map(\.y).min() == fitted.outer.map(\.y).min())
        #expect(sampled.outer.map(\.y).max() == fitted.outer.map(\.y).max())
        #expect(sampled.semantics.nozzleVertices.map { sampled.outer[$0] } ==
                fitted.semantics.nozzleVertices.map { fitted.outer[$0] })
        let sampledCounts = [sampled.outer.count] + sampled.holes.map(\.count)
        print("R24 runtime contour \(sampling.originalLoopCounts) -> \(sampledCounts) " +
              "spacing=\(prepared.recipe.interiorSteinerSpacingFactor ?? 1) seedBytes=\(prepared.seed.bytes.count)")
    }

    @Test @MainActor func importsManualNozzleAndNeckRegionFromTwoHoleSVG() async throws {
        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("balloon-r24-" + UUID().uuidString.prefix(8), isDirectory: true)
        let state = workspace.appendingPathComponent("state", isDirectory: true)
        let privatePermissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        for directory in [workspace, state] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                    attributes: privatePermissions)
        }
        let store = CustomShapeStore(root: state.appendingPathComponent("custom-shapes", isDirectory: true))
        let wizard = CustomShapeDraftWizardModel(store: store)
        await wizard.readFile(Self.source)
        let document = try #require(wizard.document)
        #expect(document.holes.count == 2)
        #expect(wizard.usesAutomaticTransitionHeight)
        wizard.editFallbackTransitionHeight(80)
        #expect(!wizard.usesAutomaticTransitionHeight)
        #expect(wizard.transitionHeightMillimeters == 80)
        wizard.useAutomaticTransitionHeight()
        #expect(wizard.usesAutomaticTransitionHeight)

        let malformed = workspace.appendingPathComponent("incomplete.svg")
        try Data("<svg><path".utf8).write(to: malformed)
        await wizard.readFile(malformed)
        #expect(wizard.errorMessage?.isEmpty == false)
        #expect(wizard.document?.sourceSVG == document.sourceSVG)
        #expect(try store.inspectDrafts().isEmpty)

        let layout = try CustomShapeImportPreviewLayout(frame: document.frame,
            viewport: CGRect(x: 0, y: 0, width: 600, height: 600))
        var nozzle = try CustomShapeImportPreviewSession(document: document)
        try nozzle.setNozzle(start: layout.svgPoint(CGPoint(x: 500, y: 650)),
                            end: layout.svgPoint(CGPoint(x: 500, y: 690)), layout: layout)
        try nozzle.setNeckLength(1.10)
        let nozzleOptions = try nozzle.options()
        wizard.options = nozzleOptions
        wizard.displayName = "R24 Two Holes (Picked Nozzle)"
        let portable = workspace.appendingPathComponent("picked-nozzle.bsshape")
        wizard.exportDraft(to: portable)
        let reopenedWizard = CustomShapeDraftWizardModel(store: store)
        await reopenedWizard.readFile(portable)
        #expect(reopenedWizard.options == nozzleOptions)
        #expect(reopenedWizard.document?.sourceSVG == document.sourceSVG)
        let savedPicked = await reopenedWizard.save()
        let picked = try #require(savedPicked)
        #expect(picked.options == nozzleOptions)
        #expect(try store.loadDraft(id: picked.id, expectedRevision: picked.revision).sourceSVG == document.sourceSVG)

        let automatic = CustomShapeDraftWizardModel(store: store)
        await automatic.readFile(Self.source)
        automatic.displayName = "R24 Two Holes (Automatic)"
        let savedStandard = await automatic.save()
        let standard = try #require(savedStandard)

        let regionWizard = CustomShapeDraftWizardModel(store: store)
        await regionWizard.readFile(Self.source)
        var region = try CustomShapeImportPreviewSession(document: try #require(regionWizard.document))
        for point in [CGPoint(x: 402, y: 450), CGPoint(x: 475, y: 450),
                      CGPoint(x: 475, y: 520), CGPoint(x: 402, y: 520)] {
            try region.appendRegionPoint(#require(layout.normalizedPoint(layout.svgPoint(point))))
        }
        try region.completeRegion()
        regionWizard.options = try region.options()
        regionWizard.displayName = "R24 Two Holes (Invalid Neck Region)"
        let savedRegion = await regionWizard.save()
        let rejected = try #require(savedRegion)

        let restoredWizard = CustomShapeDraftWizardModel(store: store)
        restoredWizard.prepareRestore(id: rejected.id)
        await restoredWizard.restore(id: rejected.id, expectedRevision: rejected.revision)
        #expect(restoredWizard.document?.holes.count == 2)
        #expect(restoredWizard.options == rejected.options)
        #expect(try store.inspectDrafts().count == 3)
        print("R24_QA_DATA_ROOT=\(workspace.path)")
        print("R24_QA_PICKED_ID=\(picked.id.rawValue)")
        print("R24_QA_AUTOMATIC_ID=\(standard.id.rawValue)")
        print("R24_QA_INVALID_REGION_ID=\(rejected.id.rawValue)")
    }
}
