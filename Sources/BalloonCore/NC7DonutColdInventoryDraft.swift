#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// PREPARATION-ONLY DRAFT. A strict, versioned data record, never saved live authority.
/// Intentionally not Codable: duplicate-key checks must precede typed decoding.
/// This type is not selected by the existing v1 decoder or World restoration.
struct NC7DonutColdInventoryDraft: Equatable {
    static let schemaVersion = 2
    static let kind = "selected-dry-cold-current-inventory/v2"
    static let restartPolicy = "selected-cold-current-inventory-cancel-pending/v1"
    static let species = ["air", "helium", "hydrogen", "carbonDioxide"]

    private struct Record: Codable, Equatable {
        let schemaVersion: Int
        let restartPolicy: String
        let descriptor: DryBodyReferenceDescriptor
        let selectedIdentity: String
        let emptyPolicy: String
        let onsetPolicy: String
        let sizeMultiplier: SelectedDryColdScalar
        let neckDefault: SelectedDryColdScalar
        let neckOverride: SelectedDryColdScalar?
        let tied: Bool
        let regionNames: [String]
        let chamberIndices: [Int]
        let speciesIDs: [String]
        let inventories: [[SelectedDryColdScalar]]
        let autoInflateSpeciesID: String
        let autoInflateEnabled: Bool
    }
    private let record: Record
    private let canonicalJSON: Data

    var sizeMultiplierScalar: SelectedDryColdScalar { record.sizeMultiplier }
    var neckDefaultScalar: SelectedDryColdScalar { record.neckDefault }
    var neckOverrideScalar: SelectedDryColdScalar? { record.neckOverride }
    var descriptor: DryBodyReferenceDescriptor { record.descriptor }
    var selectedIdentity: String { record.selectedIdentity }
    var emptyPolicy: String { record.emptyPolicy }
    var onsetPolicy: String { record.onsetPolicy }
    var sizeMultiplier: Double { record.sizeMultiplier.value }
    var neckDefault: Double { record.neckDefault.value }
    var neckOverride: Double? { record.neckOverride?.value }
    var materialReferenceLambdaStd:Double {descriptor.holeMaterialIdentity!.effectiveReferenceLambdaStd}
    var materialMass:Double {descriptor.holeMaterialIdentity!.effectiveLatexMass}
    var materialLaw:LatexLaw {
        let values=descriptor.holeMaterialIdentity!.constitutiveLawBits.map{Double(bitPattern:$0)}
        return LatexLaw(c1:values[0],c2:values[1],t0:values[2],lambdaMax:values[3],hardenExponent:values[4])
    }
    var effectiveSoftness: Double { neckOverride ?? neckDefault }
    var tied: Bool { record.tied }
    var regionNames: [String] { record.regionNames }
    var chamberIndices: [Int] { record.chamberIndices }
    var speciesIDs: [String] { record.speciesIDs }
    var inventories: [[Double]] { record.inventories.map { $0.map(\.value) } }
    var autoInflateSpeciesID: String { record.autoInflateSpeciesID }
    var autoInflateEnabled: Bool { record.autoInflateEnabled }
    func encoded() -> Data { canonicalJSON }

    /// Construction of data for controls; no owner, World, permit or restoration.
    init(descriptor: DryBodyReferenceDescriptor, selectedIdentity: String,
         sizeMultiplier: Double, neckDefault: Double, neckOverride: Double?, tied: Bool,
         inventories: [[Double]], autoInflateSpeciesID: String, autoInflateEnabled: Bool,
         emptyPolicy: SelectedDryEmptyExperimentPolicy = .completionInstantaneous,
         onsetPolicy: SelectedDryPresetInflationExperimentPolicy = .quinticCompensatedFromEmpty) throws {
        let value = Record(schemaVersion: Self.schemaVersion, restartPolicy: Self.restartPolicy,
            descriptor: descriptor, selectedIdentity: selectedIdentity,
            emptyPolicy: emptyPolicy.rawValue, onsetPolicy: onsetPolicy.rawValue,
            sizeMultiplier: try .init(sizeMultiplier), neckDefault: try .init(neckDefault),
            neckOverride: try neckOverride.map { try .init($0) }, tied: tied,
            regionNames: ["body", "nozzle"], chamberIndices: [0], speciesIDs: Self.species,
            inventories: try inventories.map { try $0.map { try .init($0) } },
            autoInflateSpeciesID: autoInflateSpeciesID, autoInflateEnabled: autoInflateEnabled)
        try self.init(record: value)
    }

    private init(record: Record) throws {
        try Self.validate(record)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        guard var fields = try SelectedDryColdParser.parse(encoder.encode(record)).object else {
            throw SelectedDryColdFailure.refused("draft inventory encoding")
        }
        // Exactly one null spelling for the optional raw override, as in v1.
        if record.neckOverride == nil { fields["neckOverride"] = .null }
        let inventory = SelectedDryColdJSON.object(fields)
        // Apply the same shape validation to constructed records and decoded bytes.
        try Self.validateStructure(inventory)
        self.record = record
        canonicalJSON = try SelectedDryColdJSON.object([
            "schemaVersion": .number("2"), "kind": .string(Self.kind), "inventory": inventory
        ]).encoded()
    }

    static func decode(_ data: Data) throws -> Self {
        let fields = try SelectedDryColdFields(SelectedDryColdParser.parse(data),
            ["schemaVersion", "kind", "inventory"])
        _ = try fields.integer("schemaVersion", 2...2)
        try selectedColdRequire(try fields.string("kind") == Self.kind, "draft payload kind")
        let inventory = fields.value("inventory")
        try validateStructure(inventory)
        // Only reached after strict byte parsing and every nested key/type/bound check.
        let record = try JSONDecoder().decode(Record.self, from: inventory.encoded())
        return try Self(record: record)
    }

    /// Equality check only. The caller must obtain expected values from a newly
    /// authenticated, finalized installation; this comparison cannot mint one.
    func requireFreshDescriptor(_ expected: DryBodyReferenceDescriptor,
                                selectedIdentity expectedIdentity: String) throws {
        try descriptor.validate(expected: expected)
        try selectedColdRequire(selectedIdentity == expectedIdentity,
            "draft fresh selected reference mismatch")
    }

    private static func validateStructure(_ raw: SelectedDryColdJSON) throws {
        let f = try SelectedDryColdFields(raw, ["schemaVersion", "restartPolicy", "descriptor",
            "selectedIdentity", "emptyPolicy", "onsetPolicy", "sizeMultiplier", "neckDefault",
            "neckOverride", "tied", "regionNames", "chamberIndices", "speciesIDs", "inventories",
            "autoInflateSpeciesID", "autoInflateEnabled"])
        _ = try f.integer("schemaVersion", 2...2)
        for key in ["restartPolicy", "selectedIdentity", "emptyPolicy", "onsetPolicy", "autoInflateSpeciesID"] {
            let value = try f.string(key)
            try selectedColdRequire(!value.isEmpty && value.utf8.count <= 4096, "draft bounded string")
        }
        for key in ["tied", "autoInflateEnabled"] { _ = try f.boolean(key) }
        for key in ["sizeMultiplier", "neckDefault"] { _ = try SelectedDryColdBits(f.value(key)) }
        if f.value("neckOverride") != .null { _ = try SelectedDryColdBits(f.value("neckOverride")) }
        try stringArray(f.value("regionNames"), count: 2, maximumBytes: 256)
        try stringArray(f.value("speciesIDs"), count: 4, maximumBytes: 256)
        try intArray(f.value("chamberIndices"), count: 1, range: 0...1)
        let rows = try array(f.value("inventories"), count: 2)
        for row in rows { for value in try array(row, count: 4) { _ = try SelectedDryColdBits(value) } }
        let d = try SelectedDryColdFields(f.value("descriptor"), ["schemaVersion", "referenceVersion",
            "terminalPressureVersion", "terminalGeometryVersion", "demandDomainVersion",
            "holeMaterialIdentity", "sizeScale"])
        _ = try d.integer("schemaVersion", 2...2)
        // Preserve numeric type and canonical JSONEncoder spelling; no strings,
        // nonfinite values or alternate exponent/integer spellings are admitted.
        guard case let .number(scaleText) = d.value("sizeScale"), let scale = Double(scaleText),
              scale.isFinite, (0.0625...16).contains(scale),
              String(data: try JSONEncoder().encode(scale), encoding: .utf8) == scaleText else {
            throw SelectedDryColdFailure.refused("draft canonical scale")
        }
        for key in ["referenceVersion", "terminalPressureVersion", "terminalGeometryVersion", "demandDomainVersion"] {
            let text = try d.string(key)
            try selectedColdRequire(!text.isEmpty && text.utf8.count <= 4096, "draft descriptor string")
        }
        let h = try SelectedDryColdFields(d.value("holeMaterialIdentity"), ["terminalMechanics",
            "recipeIdentity", "geometryReferenceIdentity", "sourceSHA256", "bodyCycles", "bodyEdges",
            "terminalVertices", "localEdges", "nextVertex", "restBits", "capBits", "bodyThicknessBits",
            "terminalThicknessBits", "normalVolumeBits", "softnessBits", "sizeScaleBits",
            "constitutiveLawBits", "persistable"],optional:["latexMassBits","referenceLambdaStdBits"])
        for key in ["recipeIdentity", "geometryReferenceIdentity", "sourceSHA256"] {
            let text = try h.string(key)
            try selectedColdRequire(!text.isEmpty && text.utf8.count <= 4096, "draft material string")
        }
        try selectedColdRequire(try h.boolean("persistable") == false, "draft contains live authority")
        let cycles = try array(h.value("bodyCycles"), count: 2)
        try intArray(cycles[0], count: 191, range: 0...242)
        try intArray(cycles[1], count: 48, range: 0...242)
        for (key, count) in [("bodyEdges", 238), ("terminalVertices", 6), ("localEdges", 120), ("nextVertex", 243)] {
            try intArray(h.value(key), count: count, range: 0...242)
        }
        for (key, count) in [("restBits", 243), ("capBits", 243), ("constitutiveLawBits", 5)] {
            for value in try array(h.value(key), count: count) { _ = try finiteBits(value) }
        }
        for key in ["bodyThicknessBits", "terminalThicknessBits", "normalVolumeBits", "softnessBits", "sizeScaleBits"] {
            _ = try finiteBits(h.value(key))
        }
        let t = try SelectedDryColdFields(h.value("terminalMechanics"), ["edgeThicknessFactors",
            "lambdaStdBits", "lambdaCapBits", "branchLambdaBits", "lambdaCapRatioBits", "perimeter0Bits",
            "deflatedAreaBits", "thicknessBits", "nozzleGeometryBits"])
        // Current calibrated Donut has both optional values installed. Null is refused.
        for key in ["lambdaStdBits", "lambdaCapBits", "branchLambdaBits", "lambdaCapRatioBits",
                    "perimeter0Bits", "deflatedAreaBits", "thicknessBits"] { _ = try finiteBits(t.value(key)) }
        for value in try array(t.value("nozzleGeometryBits"), count: 4) { _ = try finiteBits(value) }
        for value in try array(t.value("edgeThicknessFactors"), count: 3) {
            let factor = try SelectedDryColdFields(value, ["edge", "bits"])
            _ = try factor.integer("edge", 0...242); _ = try finiteBits(factor.value("bits"))
        }
    }

    private static func validate(_ r: Record) throws {
        try selectedColdRequire(r.schemaVersion == 2 && r.restartPolicy == Self.restartPolicy,
            "draft inventory version/policy")
        try selectedColdRequire(!r.selectedIdentity.isEmpty && r.selectedIdentity.utf8.count <= 4096
            && r.emptyPolicy == SelectedDryEmptyExperimentPolicy.completionInstantaneous.rawValue
            && r.onsetPolicy == SelectedDryPresetInflationExperimentPolicy.quinticCompensatedFromEmpty.rawValue,
            "draft selected identity/policies")
        let effective = r.neckOverride?.value ?? r.neckDefault.value
        try selectedColdRequire((0...100).contains(r.neckDefault.value)
            && (r.neckOverride.map { (0...100).contains($0.value) } ?? true)
            && effective.isFinite && (0...100).contains(effective)
            && Ordinary1xSizeContract.admits(scale: r.descriptor.sizeScale, multiplier: r.sizeMultiplier.value),
            "draft raw controls/unsupported physical controls")
        let d = r.descriptor
        guard d.schemaVersion == 2, d.mechanicalMaterialArchive == nil, let h = d.holeMaterialIdentity else {
            throw SelectedDryColdFailure.refused("draft requires hole descriptor only")
        }
        try selectedColdRequire(d.referenceVersion == BodyGasReference.version
            && d.terminalPressureVersion == ShortTerminalPressureReference.version
            && d.terminalGeometryVersion == ShortTerminalGeometryReference.version
            && d.demandDomainVersion == BodyGasReference.bulkDemandVersion
            && d.sizeScale.isFinite && (0.0625...16).contains(d.sizeScale), "draft reference versions/scale")
        try selectedColdRequire(h.constitutiveLawBits.count == 5,"material law values")
        let lv=h.constitutiveLawBits.map{Double(bitPattern:$0)}
        let law=LatexLaw(c1:lv[0],c2:lv[1],t0:lv[2],lambdaMax:lv[3],hardenExponent:lv[4])
        try selectedColdRequire(law.admittedMaterialParameters,"material law domain")
        try selectedColdRequire(h.effectiveLatexMass.isFinite && h.effectiveLatexMass>0,"material mass")
        let lawValues = [law.c1, law.c2, law.t0, law.lambdaMax, law.hardenExponent]
        let expectedNext = Array(0..<243).map { $0 < 195 ? ($0 + 1) % 195 : 195 + ($0 - 195 + 1) % 48 }
        try selectedColdRequire(!h.persistable
            && h.sourceSHA256 == PreparedApprovedHoleGeometry.Family.donut.descriptor.resourceSHA256
            && isSHA256(h.geometryReferenceIdentity)
            && h.bodyCycles == [Array(2...192), Array(195..<243)]
            && h.bodyEdges == Array(2..<192) + Array(195..<243)
            && h.terminalVertices == [192, 193, 194, 0, 1, 2]
            && h.localEdges == Array(2..<62) + Array(132..<192)
            && h.nextVertex == expectedNext
            && h.restBits.count == 243 && h.capBits.count == 243
            && h.bodyThicknessBits == 1.0.bitPattern && h.terminalThicknessBits == 1.0.bitPattern
            && h.sizeScaleBits == d.sizeScale.bitPattern && h.softnessBits == 50.0.bitPattern
            && h.constitutiveLawBits == lawValues.map(\.bitPattern), "draft material family/topology/controls")
        let rests = h.restBits.map { Double(bitPattern: $0) }
        let caps = h.capBits.map { Double(bitPattern: $0) }
        try selectedColdRequire(rests.allSatisfy { $0.isFinite && $0 > 0 }
            && caps.allSatisfy { $0.isFinite && $0 > 0 }
            && h.capBits == rests.map { (law.lambdaMax * $0 * 0.999).bitPattern }
            && Double(bitPattern: h.normalVolumeBits).isFinite && Double(bitPattern: h.normalVolumeBits) > 0,
            "draft material rest/cap/volume")
        let t = h.terminalMechanics
        guard let branch = t.branchLambdaBits, let ratio = t.lambdaCapRatioBits else {
            throw SelectedDryColdFailure.refused("draft terminal mechanics coverage")
        }
        let terminalPositive = [t.lambdaStdBits, t.lambdaCapBits, branch, ratio, t.perimeter0Bits,
            t.deflatedAreaBits, t.thicknessBits] + t.edgeThicknessFactors.map(\.bits)
        try selectedColdRequire(terminalPositive.allSatisfy { Double(bitPattern: $0).isFinite && Double(bitPattern: $0) > 0 }
            && t.edgeThicknessFactors.map(\.edge) == [0, 193, 194]
            && t.nozzleGeometryBits.count == 4
            && t.nozzleGeometryBits.allSatisfy { Double(bitPattern: $0).isFinite && Double(bitPattern: $0) >= 0 },
            "draft terminal mechanics")
        // Check digest self-consistency; it still does NOT authenticate an owner.
        let recomputed = try SelectedHoleMaterialIdentity.make(terminalMechanics: t,
            geometry: h.geometryReferenceIdentity, source: h.sourceSHA256,
            policy: SelectedHoleBirthPreparation.policyVersion, bodyCycles: h.bodyCycles,
            bodyEdges: h.bodyEdges, terminal: h.terminalVertices, local: h.localEdges, next: h.nextVertex,
            rests: rests, caps: caps, bodyThickness: Double(bitPattern: h.bodyThicknessBits),
            terminalThickness: Double(bitPattern: h.terminalThicknessBits),
            normalVolume: Double(bitPattern: h.normalVolumeBits), softness: 50, scale: d.sizeScale, law: lawValues,latexMass:h.effectiveLatexMass,referenceLambdaStd:h.effectiveReferenceLambdaStd)
        try selectedColdRequire(h == recomputed, "draft material digest consistency")
        try selectedColdRequire(r.regionNames == ["body", "nozzle"] && r.chamberIndices == [0]
            && r.speciesIDs == Self.species && Self.species.contains(r.autoInflateSpeciesID)
            && r.inventories.count == 2 && r.inventories.allSatisfy { $0.count == 4 }
            && r.inventories.flatMap { $0 }.allSatisfy { $0.value >= 0 && $0.value <= 1e6 }
            && r.inventories[1].allSatisfy { $0.value == 0 }, "draft exact region/species stock")
    }

    private static func array(_ raw: SelectedDryColdJSON, count: Int) throws -> [SelectedDryColdJSON] {
        guard let values = raw.array, values.count == count else {
            throw SelectedDryColdFailure.refused("draft exact array count")
        }
        return values
    }
    private static func stringArray(_ raw: SelectedDryColdJSON, count: Int, maximumBytes: Int) throws {
        for value in try array(raw, count: count) {
            guard let text = value.string, !text.isEmpty, text.utf8.count <= maximumBytes else {
                throw SelectedDryColdFailure.refused("draft string array")
            }
        }
    }
    private static func intArray(_ raw: SelectedDryColdJSON, count: Int, range: ClosedRange<Int>) throws {
        for value in try array(raw, count: count) {
            guard case let .number(text) = value, let integer = Int(text), String(integer) == text,
                  range.contains(integer) else { throw SelectedDryColdFailure.refused("draft integer array") }
        }
    }
    private static func finiteBits(_ raw: SelectedDryColdJSON) throws -> UInt64 {
        guard case let .number(text) = raw, let bits = UInt64(text), String(bits) == text,
              Double(bitPattern: bits).isFinite else { throw SelectedDryColdFailure.refused("draft finite identity bits") }
        return bits
    }
    private static func isSHA256(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
#endif
