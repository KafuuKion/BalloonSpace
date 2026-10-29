import Foundation

#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
/// Selected-only wire payload. Deliberately not Codable: callers must use the
/// strict byte decoder, before any JSON decoder can discard duplicate keys.
/// This value carries cold inventory, never an owner certificate or q/v history.
public struct SelectedDryColdPayload: Equatable, Sendable {
    public static let kind = "selected-dry-cold-current-inventory/v1"
    private let canonicalJSON: Data

    public static func decode(_ data: Data) throws -> Self {
        #if BALLOON_DONUT_PRODUCT_PREPARATION
        let parsed = try SelectedDryColdParser.parse(data)
        if parsed.object?["kind"] == .string(Self.donutKind) {
            let fields = try SelectedDryColdFields(parsed,
                ["schemaVersion", "kind", "profileIdentifier", "sourceIdentity", "inventory"])
            _ = try fields.integer("schemaVersion", 2...2)
            try selectedColdRequire(try fields.string("profileIdentifier") == NC7DonutProductPreparationCapabilities.profileIdentifier
                && fields.string("sourceIdentity") == NC7DonutProductPreparationCapabilities.sourceIdentity,
                "Donut cold source/profile mismatch")
            let draft = try NC7DonutColdInventoryDraft.decode(SelectedDryColdJSON.object([
                "schemaVersion": .number("2"), "kind": .string(NC7DonutColdInventoryDraft.kind),
                "inventory": fields.value("inventory")]).encoded())
            return try Self(donutInventory: draft)
        }
        #endif
        let fields = try SelectedDryColdFields(SelectedDryColdParser.parse(data),
            ["schemaVersion", "kind", "inventory"])
        _ = try fields.integer("schemaVersion", 1...1)
        try selectedColdRequire(try fields.string("kind") == kind, "selected payload kind")
        let inventory = try SelectedDryColdInventoryArchive.decode(fields.value("inventory").encoded())
        return try Self(inventory: inventory)
    }

    public func encoded() -> Data { canonicalJSON }
    #if BALLOON_DONUT_PRODUCT_PREPARATION
    public static let donutKind = "donut-product-cold-source-envelope/v1"
    init(donutInventory: NC7DonutColdInventoryDraft) throws {
        let draft = try SelectedDryColdFields(SelectedDryColdParser.parse(donutInventory.encoded()),
            ["schemaVersion", "kind", "inventory"])
        canonicalJSON = try SelectedDryColdJSON.object([
            "schemaVersion": .number("2"), "kind": .string(Self.donutKind),
            "profileIdentifier": .string(NC7DonutProductPreparationCapabilities.profileIdentifier),
            "sourceIdentity": .string(NC7DonutProductPreparationCapabilities.sourceIdentity),
            "inventory": draft.value("inventory")]).encoded()
    }
    func decodedConstructionInventory() throws -> SelectedColdConstructionInventory {
        let parsed = try SelectedDryColdParser.parse(canonicalJSON)
        if parsed.object?["kind"] == .string(Self.donutKind) {
            // Re-run strict envelope/source checks before reconstructing data.
            _ = try Self.decode(canonicalJSON)
            let fields = try SelectedDryColdFields(parsed,
                ["schemaVersion", "kind", "profileIdentifier", "sourceIdentity", "inventory"])
            return .donut(try NC7DonutColdInventoryDraft.decode(SelectedDryColdJSON.object([
                "schemaVersion": .number("2"), "kind": .string(NC7DonutColdInventoryDraft.kind),
                "inventory": fields.value("inventory")]).encoded()))
        }
        return .ordinary(try decodedInventory())
    }
    /// Validated metadata only. This never supplies owner authority or permits.
    public struct PreparationMetadata: Equatable, Sendable {
        public let shape: String, selectedIdentity: String, inlet: String
        public let sizeScale: Double, sizeMultiplier: Double, neckDefault: Double
        public let neckOverride: Double?
        public let tied: Bool, autoInflating: Bool
    }
    public func preparationMetadata() throws -> PreparationMetadata {
        let value = try decodedConstructionInventory()
        return .init(shape: value.shapeFamily,
            selectedIdentity: value.selectedIdentity, inlet: value.autoInflateSpeciesID,
            sizeScale: value.descriptor.sizeScale, sizeMultiplier: value.sizeMultiplier.value,
            neckDefault: value.neckDefault.value, neckOverride: value.neckOverride?.value,
            tied: value.tied, autoInflating: value.autoInflateEnabled)
    }
    #endif


    init(inventory: SelectedDryColdInventoryArchive) throws {
        let value = try SelectedDryColdParser.parse(inventory.encoded())
        canonicalJSON = try SelectedDryColdJSON.object([
            "schemaVersion": .number("1"), "kind": .string(Self.kind), "inventory": value
        ]).encoded()
    }

    func decodedInventory() throws -> SelectedDryColdInventoryArchive {
        let fields = try SelectedDryColdFields(SelectedDryColdParser.parse(canonicalJSON),
            ["schemaVersion", "kind", "inventory"])
        return try SelectedDryColdInventoryArchive.decode(fields.value("inventory").encoded())
    }
}

/// An atomic set of selected payloads from one accepted World publication.
/// Its internal initializer is called only by the successful step path, while
/// World execution remains owned and after all frame ledgers are retired.
/// The App must retain the matching snapshot and preserve its normal envelope.
public struct SelectedDryColdPublication: Equatable, Sendable {
    public let worldEpoch: UUID
    public let publication: UInt64
    public let attemptedFrame: UInt64
    public let appliedCommandRevision: UInt64
    public let inventoriesByBalloonID: [BalloonID: SelectedDryColdPayload]
    public let settings: PhysicsSettings

    private let tick: Int
    private let simTime: Double
    private let balloons: [BalloonSnapshot]
    private let connections: [ConnectionSnapshot]
    private let sharedNozzleNodes: [SharedNozzleNodeSnapshot]
    private let nextGasSpeciesID: String?
    private let isPaused: Bool
    private let effectiveTimeScale: Double
    private let birthProgress: Ordinary1xBirthProgress?
    private let connectionReceipt: Ordinary1xConnectionReceipt?

    init(snapshot: WorldSnapshot, worldEpoch: UUID, attemptedFrame: UInt64,
         settings: PhysicsSettings, inventories: [BalloonID: SelectedDryColdPayload]) {
        self.worldEpoch = worldEpoch
        publication = snapshot.ordinaryPublication
        self.attemptedFrame = attemptedFrame
        appliedCommandRevision = snapshot.ordinaryAppliedCommandRevision
        inventoriesByBalloonID = inventories
        self.settings = settings
        tick = snapshot.tick
        simTime = snapshot.simTime
        balloons = snapshot.balloons
        connections = snapshot.connections
        sharedNozzleNodes = snapshot.sharedNozzleNodes
        nextGasSpeciesID = snapshot.ordinaryNextGasSpeciesID
        isPaused = snapshot.isPaused
        effectiveTimeScale = snapshot.effectiveTimeScale
        birthProgress = snapshot.ordinaryBirthProgress
        connectionReceipt = snapshot.ordinaryConnectionReceipt
    }

    /// Reject a stale publication, different World, or changed save envelope.
    /// This does not authorize installation into an existing live owner.
    public func matches(_ snapshot: WorldSnapshot) -> Bool {
        snapshot.ordinaryWorldEpoch == worldEpoch
            && snapshot.ordinaryPublication == publication
            && snapshot.ordinaryAppliedCommandRevision == appliedCommandRevision
            && snapshot.tick == tick && snapshot.simTime.bitPattern == simTime.bitPattern
            && snapshot.balloons == balloons && snapshot.connections == connections
            && snapshot.sharedNozzleNodes == sharedNozzleNodes
            && snapshot.ordinaryNextGasSpeciesID == nextGasSpeciesID
            && snapshot.isPaused == isPaused
            && snapshot.effectiveTimeScale.bitPattern == effectiveTimeScale.bitPattern
            && snapshot.ordinaryBirthProgress == birthProgress
            && snapshot.ordinaryConnectionReceipt == connectionReceipt
            && Set(inventoriesByBalloonID.keys) == Set(snapshot.balloons.map(\.id))
    }
}
#endif
