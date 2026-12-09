import Foundation
import BalloonCore
import ImageIO

struct NC7BodyBinding: Codable, Equatable {
    let shape: String
    let sourceSHA256: String
    let recipe: String
    let render: String
}
struct NC7WorldPayload: Codable {
    let world: WorldPersistence.SavedWorld
    let bodyBindings: [NC7BodyBinding]
    let decorBindings: [NC7DecorBinding]
}
struct NC7DecorBinding: Codable, Equatable {
    let shape: String
    let slotIDs: [UUID]
    let configurationSHA256: String?
    let tints: [UInt8]
    let seed: UInt32
}
struct NC7PatternPayload: Codable { let id: UUID; let png: Data; let sha256: String }
struct NC7DraftPayload: Codable { let record: CustomShapeRecord; let sourceSVG: Data }

enum NC7StableValidation {
    static let gravityRange = -100.0...100.0

    static let gasIDs = Set(["air", "helium", "hydrogen", "carbonDioxide"])
    static func demand(_ condition: Bool, _ reason: String) throws {
        guard condition else { throw NC7StorageFailure(operation: "semantic-validation", reason: reason) }
    }
    static func json<T: Encodable>(_ value: T) throws -> CandidateJSON {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return try CandidateJSONCodec.decode(encoder.encode(value))
    }
    /// Unknown fields written by another build are ignored; missing fields take
    /// the type's own defaults. Semantic checks follow per record kind.
    static func decode<T: Codable>(_ raw: CandidateJSON, as type: T.Type) throws -> T {
        try JSONDecoder().decode(type, from: CandidateJSONCodec.encode(raw))
    }
    /// Settings commit against the accepted owned World with `presentBodies` bodies. The
    /// count only admits new births: an opened or restored World can hold more bodies than
    /// it (Core keeps them all). Refuse only an edit that lowers the count below those
    /// bodies; every other edit, including raising a count still below them, is admitted.
    static func ownedBirthCount(_ settings: AppSettings, previous: AppSettings, presentBodies: Int) throws {
        try demand(settings.maxBalloonCount >= presentBodies || settings.maxBalloonCount >= previous.maxBalloonCount,
            "Settings cap conflicts with accepted owned world")
    }
    static func defaults() -> AppSettings {
        var settings = AppSettings().clamped()
        settings.launchAtLogin = false
        return settings
    }
    /// Numeric/domain admission for the existing parameterized material law.
    /// These are finite-model necessities, not calibration or user-fixed maxima.
    /// Integration also requires parameter-aware Core birth and archive support.
    static func latexProperties(_ p: LatexProperties) throws {
        let positive = [p.flatBodyWidth, p.flatBodyLength, p.flatTotalLength,
            p.flatNeckWidth, p.standardBodyWidth, p.maxBodyWidth,
            p.latexDensity, p.latexMass, p.hardenExponent]
        try demand(positive.allSatisfy { $0.isFinite && $0 > 0 },
                   "Material dimensions, mass, density and hardening exponent must be finite and positive")
        try demand(p.c1.isFinite && p.c1 >= 0 && p.c2.isFinite && p.c2 >= 0 &&
                   (p.c1 + p.c2).isFinite && p.c1 + p.c2 > 0,
                   "Material coefficients must be finite, nonnegative and not both zero")
        try demand(p.flatTotalLength >= p.flatBodyLength,
                   "Flat total length cannot be shorter than the body")
        try demand(p.standardBodyWidth > p.flatBodyWidth && p.maxBodyWidth > p.standardBodyWidth,
                   "Material reference widths must increase from flat to standard to maximum")
        let derived = [p.lambdaStd, p.lambdaMax, p.unstretchedAreaTwoLayers,
                       p.unstretchedThickness]
        try demand((p.lambdaMax * p.lambdaMax).isFinite && p.law.initialTensionSlope.isFinite,
                   "Material law arithmetic must remain finite")
        try demand(derived.allSatisfy { $0.isFinite && $0 > 0 },
                   "Material parameters must produce finite positive derived geometry and stiffness")
        if let customCurve = p.customCurve {
            try demand(customCurve.maxStretch.isFinite && customCurve.maxStretch > 1
                && (customCurve.maxStretch * customCurve.maxStretch).isFinite
                && customCurve.points.count >= 2,
                "Custom material curve must have finite stretch limit greater than 1")
        }
    }
    static func validatedSettings(_ raw: CandidateJSON) throws -> AppSettings {
        try admittedSettings(raw).settings
    }
    /// Stored settings from any build: migrate older schema versions, then keep
    /// every field that passes its own check and reset only the failing ones to
    /// their defaults. One bad value never makes the whole settings file unreadable.
    static func admittedSettings(_ raw: CandidateJSON) throws -> (settings: AppSettings, resetFields: [String]) {
        var s = SettingsStore.migrate(try decode(raw, as: AppSettings.self)).clamped()
        var reset = try settingsRules(&s, repair: true)
        // AppSettings decodes an unreadable curve library as empty; report it.
        if let stored = raw["materialCurves"], stored != .null, s.materialCurves == .empty,
           stored != (try? json(MaterialCurveLibrary.empty)) {
            reset.append("materialCurves")
        }
        try settings(s)
        return (s, reset)
    }
    static func settings(_ s: AppSettings) throws {
        var checked = s
        _ = try settingsRules(&checked, repair: false)
        _ = try json(s) // The strict codec rejects any nonfinite encoded numeric field.
    }
    private static func admitsShapeSetting(_ raw: String) -> Bool {
        return BalloonShape(rawValue: raw) != nil
    }
    /// Field-group checks in dependency order (images and colors before the
    /// overlays that reference them). Without `repair` the first failure throws;
    /// with it each failing group is replaced by its default and named.
    private static func settingsRules(_ s: inout AppSettings, repair: Bool) throws -> [String] {
        let d = defaults()
        var reset: [String] = []
        func rule(_ field: String, _ check: (AppSettings) throws -> Void, fix: (inout AppSettings) -> Void) throws {
            do { try check(s) } catch {
                guard repair else { throw error }
                fix(&s); reset.append(field)
            }
        }
        try rule("schemaVersion", { try demand($0.schemaVersion == AppSettings.currentSchemaVersion, "Settings schema") },
                 fix: { $0.schemaVersion = AppSettings.currentSchemaVersion })
        try rule("materialCurves", { _ = try $0.materialCurves.savedData() }, fix: { $0.materialCurves = d.materialCurves })
        try rule("defaultBalloonCount", { try demand((0...200).contains($0.defaultBalloonCount), "Default balloon count") },
                 fix: { $0.defaultBalloonCount = d.defaultBalloonCount })
        try rule("customGases", { v in
                     try demand(v.customGases.indices.allSatisfy { v.customGasNameIssue(at: $0) == nil },
                                "Custom gas names must be nonempty and unique")
                 }, fix: { v in
                     let o = v
                     v.customGases = o.customGases.indices.filter { o.customGasNameIssue(at: $0) == nil }.map { o.customGases[$0] }
                 })
        try rule("gasMolarMassGramsPerMole", { v in
                     try demand(GasSpecies.admitsFixedSlotMolarMassOverrides(v.gasMolarMassGramsPerMole.mapValues { $0 * 1e-3 })
                         && v.gasMolarMassGramsPerMole.values.allSatisfy { (0.01...1000).contains($0) },
                         "Molar mass must be an editable built-in gas, in g/mol")
                 }, fix: { $0.gasMolarMassGramsPerMole = d.gasMolarMassGramsPerMole })
        try rule("ambientMedium", { v in
                     try demand(v.ambientMedium == .liquidWater || gasIDs.contains(v.ambientMedium.rawValue)
                         || v.customGases.contains { $0.definition.id == v.ambientMedium.rawValue }, "Unsupported ambient species")
                 }, fix: { $0.ambientMedium = d.ambientMedium })
        try rule("latex", { try latexProperties($0.latex) }, fix: { $0.latex = d.latex })
        // All displayed material reference inputs are captured per future birth.
        // Reference dimensions calibrate material; authored outlines are unchanged.
        try rule("ranges", { try demand($0 == $0.clamped(), "Out-of-range or implicitly migrated settings") },
                 fix: { $0 = $0.clamped() })
        try rule("globalSizeScale", { try demand($0.globalSizeScale.isFinite && (0.25...4).contains($0.globalSizeScale), "Global scale") },
                 fix: { $0.globalSizeScale = d.globalSizeScale })
        try rule("gravity", { try demand($0.gravity.isFinite && gravityRange.contains($0.gravity), "Gravity") },
                 fix: { $0.gravity = d.gravity })
        try rule("ambientPressure", { try demand($0.ambientPressure.isFinite && (1...1e8).contains($0.ambientPressure), "Ambient pressure") },
                 fix: { $0.ambientPressure = d.ambientPressure })
        try rule("colors", { v in
                     try demand(v.colors.count <= 100 && !v.colors.isEmpty && Set(v.colors.map(\.id)).count == v.colors.count, "Color registry")
                 }, fix: { $0.colors = d.colors })
        try rule("enabledShapes", { try demand($0.enabledShapes.count == Set($0.enabledShapes.map(\.rawValue)).count, "Duplicate enabled shapes") },
                 fix: { $0.enabledShapes = d.enabledShapes })
        try rule("shapeSettings", { v in
                     try demand(v.shapeSizeScale.keys.allSatisfy(admitsShapeSetting)
                         && v.shapeNeckSoftnessDefault.keys.allSatisfy(admitsShapeSetting), "Unknown shape setting")
                 }, fix: { v in
                     v.shapeSizeScale = v.shapeSizeScale.filter { admitsShapeSetting($0.key) }
                     v.shapeNeckSoftnessDefault = v.shapeNeckSoftnessDefault.filter { admitsShapeSetting($0.key) }
                 })
        try rule("patternImages", { v in
                     try demand(v.patternImages.count <= PatternImageLibrary.maxImages
                         && Set(v.patternImages.map(\.id)).count == v.patternImages.count, "Pattern registry")
                     for image in v.patternImages { try patternImage(image) }
                 }, fix: { v in
                     var seen = Set<UUID>()
                     v.patternImages = Array(v.patternImages.filter { (try? patternImage($0)) != nil && seen.insert($0.id).inserted }
                         .prefix(PatternImageLibrary.maxImages))
                 })
        try rule("shapeOverlays", { v in
                     for (shape, overlay) in v.shapeOverlays { try shapeOverlay(shape, overlay, in: v) }
                 }, fix: { v in
                     let o = v
                     v.shapeOverlays = o.shapeOverlays.filter { (try? shapeOverlay($0.key, $0.value, in: o)) != nil }
                 })
        return reset
    }
    private static func patternImage(_ image: PatternImage) throws {
        try demand(!image.name.isEmpty && image.name.utf8.count <= 4096 && image.pixelWidth > 0 && image.pixelHeight > 0,
                   "Pattern metadata")
        try demand(image.sha256.count == 64 && image.sha256.allSatisfy { "0123456789abcdef".contains($0) }, "Pattern SHA")
    }
    private static func shapeOverlay(_ shape: String, _ overlay: ShapeOverlayConfig, in s: AppSettings) throws {
        try demand(admitsShapeSetting(shape) && overlay.slots.count <= 8, "Overlay shape/count")
        try demand(Set(overlay.slots.map(\.id)).count == overlay.slots.count, "Duplicate overlay slots")
        let images = Set(s.patternImages.map(\.id))
        for slot in overlay.slots {
            try demand(images.contains(slot.imageID), "Missing overlay image reference")
            try demand(slot.anchorU.isFinite && slot.anchorV.isFinite && (0...1).contains(slot.anchorU)
                && (0...1).contains(slot.anchorV) && slot.boundaryDistance.isFinite
                && (0...1).contains(slot.boundaryDistance) && slot.halfWidth.isFinite
                && (1e-6...10).contains(slot.halfWidth) && slot.rotationDegrees.isFinite
                && abs(slot.rotationDegrees) <= 1e9 && slot.opacity.isFinite && (0...1).contains(slot.opacity), "Overlay numeric state")
            func rgba(_ c: OverlayRGBA) throws {
                try demand([c.red, c.green, c.blue].allSatisfy { $0.isFinite && (0...1).contains($0) }, "Overlay RGB")
            }
            switch slot.tint {
            case let .fixed(c): try rgba(c)
            case let .followBalloon(lighten): try demand(lighten.isFinite && (0...1).contains(lighten), "Follow-balloon tint")
            case let .randomList(candidates):
                try demand(!candidates.isEmpty && candidates.count <= 256, "Tint candidate count")
                for candidate in candidates {
                    switch candidate {
                    case let .literal(c): try rgba(c)
                    case let .preset(name): try demand(s.colors.contains { $0.name == name }, "Tint preset reference")
                    }
                }
            }
        }
        switch overlay.selection {
        case .all, .randomOne: break
        case let .randomSubset(lower, upper):
            try demand(lower >= 0 && upper >= lower && upper <= overlay.slots.count, "Overlay subset range")
        case let .fixed(ids):
            try demand(Set(ids).count == ids.count && Set(ids).isSubset(of: Set(overlay.slots.map(\.id))), "Overlay selection references")
        }
    }
    static func world(_ w: WorldPersistence.SavedWorld) throws {
        try demand((w.version == 1 || (OrdinaryFluidAppBridge.compiled && w.version == 2)
            || (SelectedDryAppBridge.compiled && w.version == SelectedDryAppBridge.version))
            && w.savedAt.timeIntervalSinceReferenceDate.isFinite && w.balloons.count <= 200,
                   "World schema, date or count")
        try demand(w.nextGasSpeciesID.map { OrdinaryFluidAppBridge.contentIDs(version: w.version).contains($0) } == true, "Missing/unknown captured next gas")
        let shapes = Set(BalloonShape.allCases.map(\.rawValue))
        for b in w.balloons {
            try demand(shapes.contains(b.shape) && OrdinaryFluidAppBridge.contentIDs(version: w.version).contains(b.species.rawValue), "Unknown shape/species")
            try demand(b.x.isFinite && b.y.isFinite && abs(b.x) <= 1e7 && abs(b.y) <= 1e7,
                       "World position")
            try demand(b.fill.isFinite && (0...1e6).contains(b.fill) && BalloonLayer(rawValue: b.layer) != nil, "Fill/layer")
            try demand(b.neckSoftnessOverride.map { $0.isFinite && (0...100).contains($0) } ?? true, "Neck override")
            try demand(b.neckSoftnessDefault.map { $0.isFinite && (0...100).contains($0) } ?? false, "Missing/invalid captured neck default")
            try demand(b.sizeScale.map { $0.isFinite && (0.0625...16).contains($0) } ?? false, "Missing/invalid captured scale")
            try demand(b.sizeMultiplier.map { $0.isFinite && (0.25...4).contains($0) } ?? false, "Missing/invalid captured size multiplier")
            try demand(Ordinary1xSizeContract.admits(scale: b.sizeScale!, multiplier: b.sizeMultiplier!), "Derived birth scale")
            if let material = b.ordinaryMaterialArchive {
                guard let shape = BalloonShape(rawValue: b.shape) else {
                    throw OrdinaryMaterialArchive.Failure.unsupportedIdentity
                }
                try material.validate(shape: shape, sizeScale: b.sizeScale!, sizeMultiplier: b.sizeMultiplier!,
                    effectiveNeckSoftness: b.neckSoftnessOverride ?? b.neckSoftnessDefault!)
            }
            try demand(b.gasComposition == nil && b.isRemoving != true,
                       "2.x mixture/removal state is not a 1.x restore record")
            if w.version == SelectedDryAppBridge.version {
                try SelectedDryAppBridge.validate(b)
            } else if w.version == 2 {
                try demand(b.selectedDryColdPayloadJSON == nil, "Selected payload on fluid route")
                guard OrdinaryFluidAppBridge.compiled, b.ordinaryGasArchive == nil, let fluid = b.ordinaryFluidArchive else {
                    throw NC7StorageFailure(operation: "fluid-inventory", reason: "Missing/unsupported exact fluid coverage")
                }
                try fluid.validate(); try Ordinary1xFluidArchive.validateRuntimeRegistry()
                _ = try OrdinaryFluidAppBridge.strictDecode(OrdinaryFluidAppBridge.strictEncode(fluid))
                try demand(b.autoInflateSpeciesID == fluid.autoInflateSpeciesID && b.autoInflating == fluid.autoInflateEnabled,
                    "Captured fluid automatic inlet mismatch")
            } else {
                try demand(b.ordinaryFluidArchive == nil && b.selectedDryColdPayloadJSON == nil,
                    "Selected/fluid payload on old/general route")
                guard let gas = b.ordinaryGasArchive else {
                    throw NC7StorageFailure(operation: "gas-inventory", reason: "Missing real 1.x region/species inventory")
                }
                try gas.validate()
                try demand(b.autoInflateSpeciesID == gas.autoInflateSpeciesID && b.autoInflating == gas.autoInflateEnabled,
                    "Captured automatic inlet mismatch")
            }
            try demand([b.color.red, b.color.green, b.color.blue, b.color.alpha].allSatisfy { $0.isFinite && (0...1).contains($0) }, "RGBA")
            try demand(!b.color.key.isEmpty && ["crystal", "pearl", "matte", "metal"].contains(b.color.material)
                && ["none", "agate", "cloud"].contains(b.color.pattern), "Color material/pattern")
            if let decor = b.decor {
                try demand(decor.slots.count == decor.tints.count && decor.slots.count <= 4
                    && Set(decor.slots).count == decor.slots.count && decor.slots.allSatisfy { $0 < 8 }, "Decor indices")
            }
        }
        var sharedMembers = Set<Int>()
        for c in w.connections {
            try demand(w.balloons.indices.contains(c.indexA), "Connection source index")
            switch c.kind {
            case "rubberBandBalloon":
                guard let b = c.indexB else { throw NC7StorageFailure(operation: "connection", reason: "Missing endpoint") }
                try demand(w.balloons.indices.contains(b) && b != c.indexA && c.memberIndices == nil && c.windowID == nil
                    && c.windowLocalX == nil && c.windowLocalY == nil && c.windowEdge == nil && c.windowEdgeT == nil,
                    "Balloon connection endpoints")
                // Multiple ropes are valid 1.x state. Keep each record and command.
            case "rubberBandWindow":
                try demand(c.indexB == nil && c.memberIndices == nil && (c.windowID ?? 0) > 0, "Window endpoint")
                if c.windowEdge != nil {
                    try demand(c.windowEdgeT.map { $0.isFinite && (0...1).contains($0) } ?? false,
                               "Window edge ratio")
                    try demand(c.windowLocalX == nil && c.windowLocalY == nil, "Mixed window anchors")
                } else {
                    try demand(c.windowEdgeT == nil && c.windowLocalX.map(\.isFinite) == true && c.windowLocalY.map(\.isFinite) == true,
                               "Missing/invalid window local anchor")
                }
                // Repeated window ropes are also preserved, never deduplicated.
            case "sharedNozzle":
                guard let members = c.memberIndices, members.count >= 2 else {
                    throw NC7StorageFailure(operation: "connection", reason: "Shared members missing")
                }
                try demand(members[0] == c.indexA && members[1] == c.indexB && Set(members).count == members.count
                    && members.allSatisfy { w.balloons.indices.contains($0) } && c.windowID == nil
                    && c.windowLocalX == nil && c.windowLocalY == nil && c.windowEdge == nil && c.windowEdgeT == nil,
                    "Shared-nozzle endpoints")
                for member in members { try demand(sharedMembers.insert(member).inserted, "Overlapping shared nodes") }
            default: throw NC7StorageFailure(operation: "connection", reason: "Unknown kind")
            }
        }
        _ = try json(w)
    }
    static func validatedPattern(_ raw: CandidateJSON) throws -> NC7PatternPayload {
        let value = try decode(raw, as: NC7PatternPayload.self)
        try pattern(value)
        return value
    }
    static func pattern(_ p: NC7PatternPayload) throws {
        try demand(p.png.count <= 8 * 1024 * 1024 && p.png.starts(with: [137,80,78,71,13,10,26,10]), "PNG bytes/size")
        try demand(CandidateDigest.sha256(p.png) == p.sha256, "PNG digest")
        guard let image = CGImageSourceCreateWithData(p.png as CFData, nil),
              CGImageSourceGetCount(image) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            throw NC7StorageFailure(operation: "pattern", reason: "Undecodable PNG")
        }
        try demand((1...16384).contains(width) && (1...16384).contains(height)
            && Int64(width) * Int64(height) <= 64 * 1024 * 1024, "PNG dimensions")
    }
    static func draft(_ p: NC7DraftPayload) throws {
        try demand(p.record.schema == 1 && p.record.savedAt.timeIntervalSinceReferenceDate.isFinite,
                   "Draft schema/date")
        try demand(!p.record.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && p.record.displayName.utf8.count <= 4096 && p.record.originalFilename.utf8.count <= 4096, "Draft names")
        try p.record.options.validate()
        try demand(!p.sourceSVG.isEmpty && p.sourceSVG.count <= 8 * 1024 * 1024
            && String(data: p.sourceSVG, encoding: .utf8) != nil
            && CandidateDigest.sha256(p.sourceSVG) == p.record.sourceSHA256, "Draft source identity")
        try demand(p.record.assetSHA256 == nil && p.record.generation == nil && p.record.certification == nil,
                   "Stable draft adapter admits source-only drafts; generated/catalog entries require a new contract")
    }
    static func payload(_ kind: String, _ raw: CandidateJSON, bindings: [String: NC7BodyBinding]) throws {
        switch kind {
        case "settings": _ = try validatedSettings(raw)
        case "world":
            let p = try decode(raw, as: NC7WorldPayload.self); try world(p.world)
            try demand(p.bodyBindings.count == p.world.balloons.count, "Body identity count")
            try demand(p.decorBindings.count == p.world.balloons.count, "Stable decoration binding count")
            for (b, stamp) in zip(p.world.balloons, p.bodyBindings) {
                try demand(bindings[b.shape] == stamp, "Body source, recipe or render identity")
            }
            for (b, stamp) in zip(p.world.balloons, p.decorBindings) {
                let d = b.decor ?? .none
                try demand(stamp.shape == b.shape && stamp.slotIDs.count == d.slots.count
                    && Set(stamp.slotIDs).count == stamp.slotIDs.count && stamp.tints == d.tints
                    && stamp.seed == d.seed, "Decoration UUID/tint/seed binding")
                try demand(stamp.slotIDs.isEmpty ? stamp.configurationSHA256 == nil
                    : stamp.configurationSHA256.map { $0.count == 64 && $0.allSatisfy { "0123456789abcdef".contains($0) } } == true,
                    "Missing/invalid decoration configuration version")
            }
        case "pattern": _ = try validatedPattern(raw)
        case "draft": try draft(decode(raw, as: NC7DraftPayload.self))
        default: throw NC7StorageFailure(operation: "payload", reason: "Unknown record kind")
        }
    }
}
