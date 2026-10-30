#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
/// Exact binary64 wire value; finite only. No decimal round-trip ambiguity.
struct SelectedDryColdScalar: Codable, Equatable {
    let bits: UInt64
    var value: Double { Double(bitPattern:bits) }
    init(_ value: Double) throws {
        try selectedColdRequire(value.isFinite,"nonfinite cold scalar"); bits=value.bitPattern
    }
    init(from decoder: Decoder) throws {
        let s=try decoder.singleValueContainer().decode(String.self)
        bits=try SelectedDryColdBits(.string(s)).bits
    }
    func encode(to encoder: Encoder) throws {
        var c=encoder.singleValueContainer();try c.encode(String(format:"%016llx",bits))
    }
}
/// A new selected-only cold-restart record. It never masquerades as the legacy
/// Ordinary1xGasArchive and never authorizes reference installation by itself.
struct SelectedDryColdInventoryArchive: Codable, Equatable {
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

    static let policy="selected-cold-current-inventory-cancel-pending/v1"
    static let species=["air","helium","hydrogen","carbonDioxide"]
    var effectiveSoftness:Double { neckOverride?.value ?? neckDefault.value }
    func validate() throws {
        try selectedColdRequire(schemaVersion==1 && restartPolicy==Self.policy,"cold schema/policy")
        try selectedColdRequire(!selectedIdentity.isEmpty && selectedIdentity.utf8.count<=4096,"selected identity")
        try selectedColdRequire(SelectedDryEmptyExperimentPolicy(rawValue:emptyPolicy) != nil
            && SelectedDryPresetInflationExperimentPolicy(rawValue:onsetPolicy) != nil,"selected policy enum")
        try selectedColdRequire(Ordinary1xSizeContract.admits(scale:descriptor.sizeScale,multiplier:sizeMultiplier.value),"size contract")
        try selectedColdRequire((0...100).contains(neckDefault.value)
            && (neckOverride.map { (0...100).contains($0.value) } ?? true),"raw neck controls")
        guard descriptor.schemaVersion == 1, descriptor.holeMaterialIdentity == nil,
              let material = descriptor.mechanicalMaterialArchive else {
            throw SelectedDryColdFailure.refused("material descriptor schema")
        }
        try selectedColdRequire(descriptor.schemaVersion==1 && descriptor.sizeScale.isFinite
            && material.schemaVersion==2,"material descriptor schema")
        guard let shape=BalloonShape(rawValue:material.family) else {
            throw SelectedDryColdFailure.refused("unknown family")
        }
        try material.validate(shape:shape,sizeScale:descriptor.sizeScale,
            sizeMultiplier:sizeMultiplier.value,effectiveNeckSoftness:effectiveSoftness)
        try selectedColdRequire(speciesIDs==Self.species && Self.species.contains(autoInflateSpeciesID),"species registry")
        try selectedColdRequire((1...4096).contains(regionNames.count) && Set(regionNames).count==regionNames.count
            && regionNames.allSatisfy { !$0.isEmpty && $0.utf8.count<=256 }
            && inventories.count==regionNames.count,"region inventory coverage")
        try selectedColdRequire(!chamberIndices.isEmpty && Set(chamberIndices).count==chamberIndices.count
            && chamberIndices.allSatisfy { inventories.indices.contains($0) },"chamber indices")
        for i in inventories.indices {
            try selectedColdRequire(inventories[i].count==Self.species.count
                && inventories[i].allSatisfy { $0.value>=0 && $0.value<=1e6 },"cold inventory")
            if !chamberIndices.contains(i) { try selectedColdRequire(inventories[i].allSatisfy { $0.value==0 },"nonchamber inventory") }
        }
    }
    static func decode(_ data:Data) throws -> Self {
        let json=try SelectedDryColdParser.parse(data)
        let fields=try SelectedDryColdFields(json,["schemaVersion","restartPolicy","descriptor","selectedIdentity","emptyPolicy","onsetPolicy","sizeMultiplier","neckDefault","neckOverride","tied","regionNames","chamberIndices","speciesIDs","inventories","autoInflateSpeciesID","autoInflateEnabled"])
        let descriptor=try SelectedDryColdFields(json.object!["descriptor"]!,["schemaVersion","referenceVersion","terminalPressureVersion","terminalGeometryVersion","demandDomainVersion","mechanicalMaterialArchive","sizeScale"])
        let material=try SelectedDryColdFields(descriptor.value("mechanicalMaterialArchive"),["schemaVersion","recipeIdentity","family","resourceSHA256","scalePolicyIdentity","constitutiveLawIdentity","softnessPolicyIdentity"], optional:["latexMass","referenceLambdaStd"])
        _=try fields.integer("schemaVersion",1...1)
        _=try descriptor.integer("schemaVersion",1...1)
        _=try material.integer("schemaVersion",2...2)
        for entry in try fields.array("chamberIndices",max:4096) {
            guard case let .number(n)=entry, let i=Int(n), String(i)==n, (0..<4096).contains(i) else {
                throw SelectedDryColdFailure.refused("chamber integer")
            }
        }
        let value=try JSONDecoder().decode(Self.self,from:data);try value.validate();return value
    }
    func encoded() throws -> Data {
        try validate()
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        // Encode nil explicitly because the strict selected schema has no optional keys.
        var object=try JSONSerialization.jsonObject(with:encoder.encode(self)) as! [String:Any]
        if neckOverride==nil { object["neckOverride"]=NSNull() }
        return try JSONSerialization.data(withJSONObject:object,options:[.sortedKeys])
    }
}
#endif
#else
import Foundation
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
/// Exact binary64 wire value; finite only. No decimal round-trip ambiguity.
struct SelectedDryColdScalar: Codable, Equatable {
    let bits: UInt64
    var value: Double { Double(bitPattern:bits) }
    init(_ value: Double) throws {
        try selectedColdRequire(value.isFinite,"nonfinite cold scalar"); bits=value.bitPattern
    }
    init(from decoder: Decoder) throws {
        let s=try decoder.singleValueContainer().decode(String.self)
        bits=try SelectedDryColdBits(.string(s)).bits
    }
    func encode(to encoder: Encoder) throws {
        var c=encoder.singleValueContainer();try c.encode(String(format:"%016llx",bits))
    }
}
/// A new selected-only cold-restart record. It never masquerades as the legacy
/// Ordinary1xGasArchive and never authorizes reference installation by itself.
struct SelectedDryColdInventoryArchive: Codable, Equatable {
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

    static let policy="selected-cold-current-inventory-cancel-pending/v1"
    static let species=["air","helium","hydrogen","carbonDioxide"]
    var effectiveSoftness:Double { neckOverride?.value ?? neckDefault.value }
    func validate() throws {
        try selectedColdRequire(schemaVersion==1 && restartPolicy==Self.policy,"cold schema/policy")
        try selectedColdRequire(!selectedIdentity.isEmpty && selectedIdentity.utf8.count<=4096,"selected identity")
        try selectedColdRequire(SelectedDryEmptyExperimentPolicy(rawValue:emptyPolicy) != nil
            && SelectedDryPresetInflationExperimentPolicy(rawValue:onsetPolicy) != nil,"selected policy enum")
        try selectedColdRequire(Ordinary1xSizeContract.admits(scale:descriptor.sizeScale,multiplier:sizeMultiplier.value),"size contract")
        try selectedColdRequire((0...100).contains(neckDefault.value)
            && (neckOverride.map { (0...100).contains($0.value) } ?? true),"raw neck controls")
        try selectedColdRequire(descriptor.schemaVersion==1 && descriptor.sizeScale.isFinite
            && descriptor.mechanicalMaterialArchive.schemaVersion==2,"material descriptor schema")
        guard let shape=BalloonShape(rawValue:descriptor.mechanicalMaterialArchive.family) else {
            throw SelectedDryColdFailure.refused("unknown family")
        }
        try descriptor.mechanicalMaterialArchive.validate(shape:shape,sizeScale:descriptor.sizeScale,
            sizeMultiplier:sizeMultiplier.value,effectiveNeckSoftness:effectiveSoftness)
        try selectedColdRequire(speciesIDs==Self.species && Self.species.contains(autoInflateSpeciesID),"species registry")
        try selectedColdRequire((1...4096).contains(regionNames.count) && Set(regionNames).count==regionNames.count
            && regionNames.allSatisfy { !$0.isEmpty && $0.utf8.count<=256 }
            && inventories.count==regionNames.count,"region inventory coverage")
        try selectedColdRequire(!chamberIndices.isEmpty && Set(chamberIndices).count==chamberIndices.count
            && chamberIndices.allSatisfy { inventories.indices.contains($0) },"chamber indices")
        for i in inventories.indices {
            try selectedColdRequire(inventories[i].count==Self.species.count
                && inventories[i].allSatisfy { $0.value>=0 && $0.value<=1e6 },"cold inventory")
            if !chamberIndices.contains(i) { try selectedColdRequire(inventories[i].allSatisfy { $0.value==0 },"nonchamber inventory") }
        }
    }
    static func decode(_ data:Data) throws -> Self {
        let json=try SelectedDryColdParser.parse(data)
        let fields=try SelectedDryColdFields(json,["schemaVersion","restartPolicy","descriptor","selectedIdentity","emptyPolicy","onsetPolicy","sizeMultiplier","neckDefault","neckOverride","tied","regionNames","chamberIndices","speciesIDs","inventories","autoInflateSpeciesID","autoInflateEnabled"])
        let descriptor=try SelectedDryColdFields(json.object!["descriptor"]!,["schemaVersion","referenceVersion","terminalPressureVersion","terminalGeometryVersion","demandDomainVersion","mechanicalMaterialArchive","sizeScale"])
        let material=try SelectedDryColdFields(descriptor.value("mechanicalMaterialArchive"),["schemaVersion","recipeIdentity","family","resourceSHA256","scalePolicyIdentity","constitutiveLawIdentity","softnessPolicyIdentity"], optional:["latexMass","referenceLambdaStd"])
        _=try fields.integer("schemaVersion",1...1)
        _=try descriptor.integer("schemaVersion",1...1)
        _=try material.integer("schemaVersion",2...2)
        for entry in try fields.array("chamberIndices",max:4096) {
            guard case let .number(n)=entry, let i=Int(n), String(i)==n, (0..<4096).contains(i) else {
                throw SelectedDryColdFailure.refused("chamber integer")
            }
        }
        let value=try JSONDecoder().decode(Self.self,from:data);try value.validate();return value
    }
    func encoded() throws -> Data {
        try validate()
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        // Encode nil explicitly because the strict selected schema has no optional keys.
        var object=try JSONSerialization.jsonObject(with:encoder.encode(self)) as! [String:Any]
        if neckOverride==nil { object["neckOverride"]=NSNull() }
        return try JSONSerialization.data(withJSONObject:object,options:[.sortedKeys])
    }
}
#endif
#endif
