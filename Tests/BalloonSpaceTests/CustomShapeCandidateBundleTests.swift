import XCTest
import Foundation
import BalloonCore
@testable import BalloonSpace

final class CustomShapeCandidateBundleTests: XCTestCase {
    private typealias Bundle = CustomShapeCandidateBundle
    // Synthetic byte-integrity fixtures only. No built-in asset is copied, no SVG mesh
    // generator/certifier runs, and identical triangle keyframes do not prove three states.
    private let source = Data(#"<svg viewBox="0 0 200 50"><path d="M0 0 L200 0 L200 50 L0 50 Z"/></svg>"#.utf8)
    private let id = CustomShapeID(uuid: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!)
    private var generation: CustomShapeGeneration { .init(pipelineRevision: "synthetic-v1", appliedNeck: .standard, fallbackReason: nil) }
    private var dependencies: [Bundle.Dependency] {
        [.init(name: "generator", revision: "synthetic-v1", sha256: String(repeating: "a", count: 64)),
         .init(name: "standard-neck-reference", revision: "neck-v1", sha256: String(repeating: "b", count: 64)),
         .init(name: "certifier", revision: "certifier-v1", sha256: String(repeating: "c", count: 64))]
    }
    private func input(source: Data? = nil, id: CustomShapeID? = nil, options: CustomShapeImportOptions? = nil) throws -> CustomShapeGeometryInput {
        let bytes = source ?? self.source
        return try .prepare(id: id ?? self.id, sourceSVG: bytes, expectedSourceSHA256: CustomShapeDigest.sha256(bytes), options: options ?? CustomShapeImportOptions())
    }
    private func files(_ input: CustomShapeGeometryInput, mapping: Bundle.Role = .localFillMapping) throws -> [Bundle.File] {
        let triangle = [Vector2(x: 0, y: 0), .init(x: 0.1, y: 0), .init(x: 0, y: 0.1)]
        let mesh = BalloonMeshAsset(shape: input.id.rawValue, sourceSVG: "source.svg", sourceSHA256: input.sourceSHA256,
                                    vertexCount: 3, loops: [.init(kind: .outer, start: 0, count: 3)],
                                    keyframes: .init(deflated: triangle, standard: triangle, max: triangle),
                                    unstretchedEdgeLength: [0.1, sqrt(0.02), 0.1], lambdaMax: 2,
                                    chambers: [], throats: [], nozzle: .init(regionName: "synthetic", vertices: [], lips: [], knot: [], axis: .init(x: 0, y: -1)),
                                    areaTables: [], interior: .init(triangles: [[0, 1, 2]], interiorPoints: [], meanValueWeights: [], boundaryDistance: [0, 0, 0], uv: triangle))
        return [.init(role: .mesh, version: mesh.schema, bytes: try mesh.jsonData()),
                .init(role: .ssfSidecar, version: "opaque-v1", bytes: Data(#"{"synthetic":true,"delta":[0.1,0.2]}"#.utf8)),
                .init(role: mapping, version: "opaque-v1", bytes: Data(#"{"synthetic":true,"indices":[0,1,2]}"#.utf8)),
                .init(role: .materialRegions, version: "opaque-v1", bytes: Data(#"{"synthetic":true,"regions":["membrane"]}"#.utf8))]
    }
    private func prepare(_ input: CustomShapeGeometryInput, generation: CustomShapeGeneration? = nil, dependencies: [Bundle.Dependency]? = nil, files: [Bundle.File]? = nil) throws -> Bundle.Prepared {
        try Bundle.prepare(input: input, generation: generation ?? self.generation, dependencies: dependencies ?? self.dependencies, files: files ?? self.files(input))
    }
    private func verify(_ prepared: Bundle.Prepared, input: CustomShapeGeometryInput, manifestBytes: Data? = nil, files: [Bundle.File]? = nil, generation: CustomShapeGeneration? = nil, dependencies: [Bundle.Dependency]? = nil, expectedBundleSHA: String? = nil) throws -> Bundle.Prepared {
        try Bundle.verify(manifestBytes: manifestBytes ?? prepared.manifestBytes, sourceSVG: input.sourceSVG,
                          expectedID: input.id, expectedSourceSHA256: input.sourceSHA256, expectedOptions: input.requestedOptions,
                          expectedGeneration: generation ?? self.generation, expectedDependencies: dependencies ?? self.dependencies,
                          expectedBundleSHA256: expectedBundleSHA ?? prepared.manifest.bundleSHA256, files: files ?? prepared.files)
    }
    private func editManifest(_ bytes: Data, _ edit: (inout [String: Any]) -> Void) throws -> Data {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        edit(&object)
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
    private func replacement(_ file: Bundle.File, bytes: Data? = nil, version: String? = nil) -> Bundle.File {
        .init(role: file.role, version: version ?? file.version, bytes: bytes ?? file.bytes)
    }

    func testKnownCanonicalDependencyBytesAndIndependentBundlePayload() throws {
        // SHA computed independently with Python hashlib over this exact literal JSON.
        let expected = Data(#"{"dependencies":[{"name":"certifier","revision":"certifier-v1","sha256":"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"},{"name":"generator","revision":"synthetic-v1","sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},{"name":"standard-neck-reference","revision":"neck-v1","sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}],"digestVersion":"sorted-json-role-dependency-v1"}"#.utf8)
        XCTAssertEqual(try Bundle.canonicalDependencyPayload(dependencies), expected)
        let prepared = try prepare(input())
        XCTAssertEqual(prepared.manifest.recipe.dependencySHA256, "41b11176b71b182a453a3fd1d8a710c8b5c3b93af3901b3d439b9fdfda7a61f1")
        // Independent byte-level construction: the complete manifest minus its own hash
        // is the v1 payload. This checks field coverage without encoding BundlePayload.
        let manifestJSON = try XCTUnwrap(String(data: prepared.manifestBytes, encoding: .utf8))
        let ownHashField = "\"bundleSHA256\":\"\(prepared.manifest.bundleSHA256)\","
        XCTAssertTrue(manifestJSON.contains(ownHashField))
        let expectedBundlePayload = manifestJSON.replacingOccurrences(of: ownHashField, with: "")
        XCTAssertEqual(prepared.manifest.bundleSHA256, CustomShapeDigest.sha256(Data(expectedBundlePayload.utf8)))
        XCTAssertNotEqual(prepared.manifest.recipeSHA256, prepared.manifest.recipe.dependencySHA256)
        XCTAssertEqual(prepared.manifest.assetSHA256, CustomShapeDigest.sha256(try XCTUnwrap(prepared.files.first { $0.role == .mesh }).bytes))
    }

    func testFileAndDependencyInputOrderDoesNotChangeCanonicalManifest() throws {
        let input = try input()
        let first = try prepare(input)
        let second = try prepare(input, dependencies: Array(dependencies.reversed()), files: Array(first.files.reversed()))
        XCTAssertEqual(first.manifestBytes, second.manifestBytes)
        XCTAssertEqual(first.manifest.bundleSHA256, second.manifest.bundleSHA256)
        XCTAssertEqual(try verify(first, input: input, files: second.files, dependencies: Array(dependencies.reversed())), first)
    }

    func testSourceBytesAndIdentityChangeRecipeAndBundleBindings() throws {
        let original = try input()
        let saved = try prepare(original)
        let changes = [try input(source: source + Data("\n".utf8)), try input(id: CustomShapeID(uuid: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!))]
        for changed in changes {
            let next = try prepare(changed)
            XCTAssertNotEqual(next.manifest.recipeSHA256, saved.manifest.recipeSHA256)
            XCTAssertNotEqual(next.manifest.bundleSHA256, saved.manifest.bundleSHA256)
            XCTAssertThrowsError(try verify(saved, input: changed, files: next.files))
        }
        XCTAssertEqual(original.outer, changes[0].outer)
    }

    func testRequestedMultiplierAndNozzleSelectionChangeBindingsWithoutMeshChanges() throws {
        let initial = try input()
        let saved = try prepare(initial)
        let frame = initial.conversionRecipe.frame
        let options = [try CustomShapeImportOptions(neckLengthMultiplier: 1.5),
                       try CustomShapeImportOptions(neckSelection: .nozzle(base: .init(x: 0.25, y: 0.75), directionX: 0.1, directionY: 0.5), previewFrame: frame)]
        for option in options {
            let changed = try input(options: option)
            let next = try prepare(changed, files: saved.files)
            XCTAssertEqual(next.manifest.assetSHA256, saved.manifest.assetSHA256)
            XCTAssertNotEqual(next.manifest.recipeSHA256, saved.manifest.recipeSHA256)
            XCTAssertNotEqual(next.manifest.bundleSHA256, saved.manifest.bundleSHA256)
            XCTAssertThrowsError(try verify(saved, input: changed))
        }
    }

    func testForgedConversionRecipeOrCoordinatesCannotBePrepared() throws {
        let real = try input()
        let r = real.conversionRecipe
        let forgedRecipe = CustomShapeGeometryInput.ConversionRecipe(sizePolicyRevision: r.sizePolicyRevision + "-forged", frame: r.frame, bodyBoundsSVG: r.bodyBoundsSVG,
                                                                    originSVG: r.originSVG, metersPerSVGUnit: r.metersPerSVGUnit * 2,
                                                                    netMaterialAreaSVG: r.netMaterialAreaSVG, targetNetMaterialAreaSquareMeters: r.targetNetMaterialAreaSquareMeters,
                                                                    neckLengthMultiplier: r.neckLengthMultiplier)
        let forgeries = [CustomShapeGeometryInput(id: real.id, sourceSVG: real.sourceSVG, sourceSHA256: real.sourceSHA256, requestedOptions: real.requestedOptions, conversionRecipe: forgedRecipe, outer: real.outer, holes: real.holes, selection: real.selection),
                         CustomShapeGeometryInput(id: real.id, sourceSVG: real.sourceSVG, sourceSHA256: real.sourceSHA256, requestedOptions: real.requestedOptions, conversionRecipe: r, outer: Array(real.outer.reversed()), holes: real.holes, selection: real.selection)]
        for forged in forgeries {
            XCTAssertThrowsError(try prepare(forged)) { XCTAssertEqual($0 as? Bundle.IntegrityError, .geometryInputMismatch) }
        }
        let saved = try prepare(real)
        let tampered = try editManifest(saved.manifestBytes) { object in
            var recipe = object["recipe"] as! [String: Any]
            var conversion = recipe["conversionRecipe"] as! [String: Any]
            conversion["metersPerSVGUnit"] = r.metersPerSVGUnit * 2
            recipe["conversionRecipe"] = conversion
            object["recipe"] = recipe
        }
        XCTAssertThrowsError(try verify(saved, input: real, manifestBytes: tampered))
    }

    func testEveryDependencyRevisionAndSHAChangesBothBindings() throws {
        let input = try input()
        let saved = try prepare(input)
        for index in dependencies.indices {
            for changeRevision in [false, true] {
                var changed = dependencies
                let d = changed[index]
                changed[index] = .init(name: d.name, revision: changeRevision ? d.revision + "-2" : d.revision, sha256: changeRevision ? d.sha256 : String(repeating: "d", count: 64))
                let changedGeneration = changeRevision && d.name == "generator" ? CustomShapeGeneration(pipelineRevision: changed[index].revision, appliedNeck: .standard, fallbackReason: nil) : generation
                let next = try prepare(input, generation: changedGeneration, dependencies: changed, files: saved.files)
                XCTAssertNotEqual(next.manifest.recipeSHA256, saved.manifest.recipeSHA256)
                XCTAssertNotEqual(next.manifest.bundleSHA256, saved.manifest.bundleSHA256)
                XCTAssertEqual(next.manifest.assetSHA256, saved.manifest.assetSHA256)
                XCTAssertThrowsError(try verify(saved, input: input, generation: changedGeneration, dependencies: changed))
            }
        }
        let contradictory = CustomShapeGeneration(pipelineRevision: "other-v1", appliedNeck: .standard, fallbackReason: nil)
        XCTAssertThrowsError(try prepare(input, generation: contradictory)) { XCTAssertEqual($0 as? Bundle.IntegrityError, .contradictoryGeneratorRevision) }
    }

    func testGenerationValidationAndFallbackReasonRemainBound() throws {
        let automatic = try input()
        XCTAssertThrowsError(try prepare(automatic, generation: .init(pipelineRevision: "synthetic-v1", appliedNeck: .preservedSVGNeck, fallbackReason: nil)))
        let options = try CustomShapeImportOptions(neckSelection: .preserveSVGNeck(region: [.init(x: 0.1, y: 0.5), .init(x: 0.9, y: 0.5), .init(x: 0.5, y: 0.9)]), previewFrame: automatic.conversionRecipe.frame)
        let preservedRequest = try input(options: options)
        XCTAssertThrowsError(try prepare(preservedRequest))
        let fallbackA = CustomShapeGeneration(pipelineRevision: "synthetic-v1", appliedNeck: .standard, fallbackReason: "synthetic reason A")
        let fallbackB = CustomShapeGeneration(pipelineRevision: "synthetic-v1", appliedNeck: .standard, fallbackReason: "synthetic reason B")
        let a = try prepare(preservedRequest, generation: fallbackA)
        let b = try prepare(preservedRequest, generation: fallbackB)
        XCTAssertNotEqual(a.manifest.recipeSHA256, b.manifest.recipeSHA256)
        XCTAssertNotEqual(a.manifest.bundleSHA256, b.manifest.bundleSHA256)
        XCTAssertThrowsError(try verify(a, input: preservedRequest, generation: fallbackB))
    }

    func testAnyMeshSidecarDeltaMappingOrMaterialBytesRejectOldManifest() throws {
        let input = try input()
        let saved = try prepare(input)
        for index in saved.files.indices {
            var changed = saved.files
            changed[index] = replacement(changed[index], bytes: changed[index].bytes + Data("\n".utf8))
            let next = try prepare(input, files: changed)
            XCTAssertNotEqual(next.manifest.bundleSHA256, saved.manifest.bundleSHA256)
            XCTAssertEqual(next.manifest.recipeSHA256, saved.manifest.recipeSHA256)
            XCTAssertThrowsError(try verify(saved, input: input, files: changed))
            if changed[index].role != .mesh { XCTAssertEqual(next.manifest.assetSHA256, saved.manifest.assetSHA256) }
        }
        var changedDelta = saved.files
        let sidecarIndex = try XCTUnwrap(changedDelta.firstIndex { $0.role == .ssfSidecar })
        changedDelta[sidecarIndex] = replacement(changedDelta[sidecarIndex], bytes: Data(#"{"synthetic":true,"delta":[0.1,0.3]}"#.utf8))
        XCTAssertThrowsError(try verify(saved, input: input, files: changedDelta))
    }

    func testMappingRecipeAlternativeIsExplicitlyUnvalidatedAndExclusive() throws {
        let input = try input()
        let mapping = try prepare(input)
        let recipe = try prepare(input, files: files(input, mapping: .mappingRecipe))
        XCTAssertEqual(recipe.semanticValidation, .unvalidated)
        XCTAssertNotEqual(recipe.manifest.bundleSHA256, mapping.manifest.bundleSHA256)
        XCTAssertThrowsError(try verify(mapping, input: input, files: recipe.files))
        let duplicateChoice = mapping.files + [try XCTUnwrap(recipe.files.first { $0.role == .mappingRecipe })]
        XCTAssertThrowsError(try prepare(input, files: duplicateChoice))
        let recipeIndex = try XCTUnwrap(recipe.files.firstIndex { $0.role == .mappingRecipe })
        var changedRecipe = recipe.files
        changedRecipe[recipeIndex] = replacement(changedRecipe[recipeIndex], bytes: Data("different opaque reconstruction recipe".utf8))
        XCTAssertThrowsError(try verify(recipe, input: input, files: changedRecipe))
    }

    func testMissingDuplicateUnknownRolesAndPathsAreRejected() throws {
        let input = try input()
        let saved = try prepare(input)
        for index in saved.files.indices {
            var missing = saved.files
            missing.remove(at: index)
            XCTAssertThrowsError(try prepare(input, files: missing))
        }
        XCTAssertThrowsError(try prepare(input, files: saved.files + [saved.files[0]]))
        for path in ["../generated.balloonmesh", "/tmp/generated.balloonmesh", "nested/ssf.json", "source.svg"] {
            let badPath = try editManifest(saved.manifestBytes) { object in
                var files = object["files"] as! [[String: Any]]
                files[0]["relativePath"] = path
                object["files"] = files
            }
            XCTAssertThrowsError(try verify(saved, input: input, manifestBytes: badPath))
        }
        let unknownRole = try editManifest(saved.manifestBytes) { object in
            var files = object["files"] as! [[String: Any]]
            files[0]["role"] = "unknown"
            object["files"] = files
        }
        XCTAssertThrowsError(try verify(saved, input: input, manifestBytes: unknownRole))
    }

    func testStrictSHAAndFixedDependencyNamesRejectMalformedDeclarations() throws {
        let input = try input()
        let saved = try prepare(input)
        for invalid in ["", String(repeating: "A", count: 64), String(repeating: "a", count: 63), String(repeating: "g", count: 64), String(repeating: "a", count: 64) + "\n"] {
            var badDependencies = dependencies
            badDependencies[0] = .init(name: "generator", revision: "synthetic-v1", sha256: invalid)
            XCTAssertThrowsError(try prepare(input, dependencies: badDependencies))
            let badHash = try editManifest(saved.manifestBytes) { $0["assetSHA256"] = invalid }
            XCTAssertThrowsError(try verify(saved, input: input, manifestBytes: badHash))
            XCTAssertThrowsError(try verify(saved, input: input, expectedBundleSHA: invalid))
        }
        XCTAssertThrowsError(try prepare(input, dependencies: Array(dependencies.dropLast())))
        XCTAssertThrowsError(try prepare(input, dependencies: [dependencies[0], dependencies[0], dependencies[2]]))
        for name in ["../generator", "生成器", "Generator", "future-certifier"] {
            var bad = dependencies
            bad[0] = .init(name: name, revision: "synthetic-v1", sha256: dependencies[0].sha256)
            XCTAssertThrowsError(try prepare(input, dependencies: bad))
        }
    }

    func testManifestReplacementVersionsAndFileVersionDriftCannotReuseBinding() throws {
        let input = try input()
        let saved = try prepare(input)
        var changed = saved.files
        let index = try XCTUnwrap(changed.firstIndex { $0.role == .materialRegions })
        changed[index] = replacement(changed[index], bytes: Data("changed material bytes".utf8))
        let replacementManifest = try prepare(input, files: changed)
        XCTAssertThrowsError(try verify(saved, input: input, manifestBytes: replacementManifest.manifestBytes, files: changed)) { XCTAssertEqual($0 as? Bundle.IntegrityError, .expectedBundleMismatch) }
        for field in ["contractVersion", "digestVersion"] {
            let oldVersion = try editManifest(saved.manifestBytes) { $0[field] = "old-v0" }
            XCTAssertThrowsError(try verify(saved, input: input, manifestBytes: oldVersion))
        }
        changed = saved.files
        changed[index] = replacement(changed[index], version: "opaque-v2")
        XCTAssertNotEqual(try prepare(input, files: changed).manifest.bundleSHA256, saved.manifest.bundleSHA256)
        XCTAssertThrowsError(try verify(saved, input: input, files: changed))
        changed[index] = replacement(changed[index], version: "")
        XCTAssertThrowsError(try prepare(input, files: changed))
    }

    func testOnlyIntegrityPreparedAndPendingAreRepresentableNoPassedReportsAccepted() throws {
        let input = try input()
        let saved = try prepare(input)
        XCTAssertEqual(saved.stage, .integrityPrepared)
        XCTAssertEqual(saved.futureReport, .pending)
        XCTAssertEqual(saved.manifest.semanticValidation, .unvalidated)
        XCTAssertEqual(try verify(saved, input: input), saved)
        for field in ["stage", "futureReport", "semanticValidation"] {
            let passed = try editManifest(saved.manifestBytes) { $0[field] = "passed" }
            XCTAssertThrowsError(try verify(saved, input: input, manifestBytes: passed))
        }
        let injectedReport = try editManifest(saved.manifestBytes) { $0["certification"] = ["state": "passed"] }
        XCTAssertThrowsError(try verify(saved, input: input, manifestBytes: injectedReport))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: saved.manifestBytes) as? [String: Any])
        XCTAssertNil(object["savedAt"])
        XCTAssertNil(object["displayName"])
        XCTAssertNil(object["certification"])
        XCTAssertNil(object["schema"])
    }

    func testMeshProvenanceAndSchemaOneDraftAPIsRemainSeparate() throws {
        let input = try input()
        let saved = try prepare(input)
        let meshIndex = try XCTUnwrap(saved.files.firstIndex { $0.role == .mesh })
        for field in ["shape", "sourceSVG", "sourceSHA256"] {
            var changed = saved.files
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: changed[meshIndex].bytes) as? [String: Any])
            object[field] = field == "sourceSHA256" ? String(repeating: "0", count: 64) : "unrelated"
            changed[meshIndex] = replacement(changed[meshIndex], bytes: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
            XCTAssertThrowsError(try prepare(input, files: changed)) { XCTAssertEqual($0 as? Bundle.IntegrityError, .meshProvenanceMismatch) }
        }
        let draft = CustomShapeRecord(schema: 1, id: id, revision: UUID(), displayName: "synthetic draft", originalFilename: "original.svg", savedAt: Date(timeIntervalSince1970: 0), options: input.requestedOptions, sourceSHA256: input.sourceSHA256, assetSHA256: nil, generation: nil, certification: nil)
        let draftBytes = try CustomShapeDigest.encode(draft)
        XCTAssertEqual(try JSONDecoder().decode(CustomShapeRecord.self, from: draftBytes), draft)
        XCTAssertThrowsError(try verify(saved, input: input, manifestBytes: draftBytes))
        // Compile-time compatibility only; method references do not read/write the filesystem.
        let store = CustomShapeStore(root: URL(fileURLWithPath: "/unused-synthetic-draft-root"))
        let _: () throws -> [CustomShapeDraftInspection] = store.inspectDrafts
        let _: (CustomShapeID, UUID?) throws -> CustomShapeDraftFiles = store.loadDraft
    }
}
