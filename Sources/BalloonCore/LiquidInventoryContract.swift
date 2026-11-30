// Isolated post-release contract. Not imported by BalloonWorld2 or the app.
// One water ledger per body. This file knows no mesh, material regions, or EOS.

public enum LiquidLedgerError: Error, Equatable, Sendable {
    case invalidVolume
    case conversionUnderflow
    case invalidGasAmount
    case duplicateSpecies(String)
    case emptySpeciesID
    case zeroQueuedInput
    case unscheduledInput
    case capacityExceeded
    case arithmeticOverflow
    case conservationFailure
}

/// All inventory/queue/exchange/capacity quantities use SI cubic metres.
public struct CubicMetres: Equatable, Sendable {
    public let value: Double
    public init(_ value: Double) throws {
        guard value.isFinite && value >= 0 else { throw LiquidLedgerError.invalidVolume }
        self.value = value == 0 ? 0 : value
    }
    public static func litres(_ value: Double) throws -> Self {
        guard value.isFinite && value >= 0 else { throw LiquidLedgerError.invalidVolume }
        let converted = value * 0.001
        guard value == 0 || converted > 0 else { throw LiquidLedgerError.conversionUnderflow }
        return try Self(converted)
    }
    public static let zero = Self(validated: 0)
    fileprivate init(validated value: Double) { self.value = value }
}

/// Gas moles cannot be passed to a water-volume API without explicit conversion.
public struct GasMoles: Equatable, Sendable {
    public let value: Double
    public init(_ value: Double) throws {
        guard value.isFinite && value >= 0 else { throw LiquidLedgerError.invalidGasAmount }
        self.value = value == 0 ? 0 : value
    }
}

public struct GasSpeciesAmount: Equatable, Sendable {
    public let speciesID: String
    public let moles: GasMoles
    public init(speciesID: String, moles: GasMoles) throws {
        guard !speciesID.isEmpty else { throw LiquidLedgerError.emptySpeciesID }
        self.speciesID = speciesID
        self.moles = moles
    }
}

/// A successful bookkeeping proposal is never evidence of physical feasibility.
/// Deliberately no `.passed` case: this module cannot certify any physical state.
public enum LiquidPhysicalCoupling: Equatable, Sendable {
    case unknown
}

public struct LiquidInventoryProposal: Equatable, Sendable {
    public let base: LiquidInventory
    public let candidate: LiquidInventory
    /// Rounded display values; the expansions below retain the exact exchanges.
    public let actualInput: CubicMetres
    public let actualOutput: CubicMetres
    /// Signed non-overlapping binary64 terms, not independent physical volumes.
    public let actualInputExpansionM3: [Double]
    public let actualOutputExpansionM3: [Double]
    public let physicalCoupling: LiquidPhysicalCoupling = .unknown

    /// Liquid-state guard only. The World owner must check its segment revision.
    public func matchesLiquidBase(_ current: LiquidInventory) -> Bool { current == base }
}

/// One immutable inventory per body. Rounded public values are for display;
/// stock, FIFO entries, reservations, and external totals retain exact binary64
/// sums internally. No material-region stores and no pressure/flow semantics.
public struct LiquidInventory: Equatable, Sendable {
    public let initialVolume: CubicMetres
    public let volume: CubicMetres
    public let totalInput: CubicMetres
    public let totalOutput: CubicMetres
    public let pendingWater: [CubicMetres]
    public let pendingVolume: CubicMetres
    public let drainingToEmpty: Bool
    public let gasSpeciesMoles: [GasSpeciesAmount]
    private let initialExact: ExactVolume
    private let stock: ExactVolume
    private let inputs: ExactVolume
    private let outputs: ExactVolume
    private let queue: [ExactVolume]
    private let reserved: ExactVolume

    public init(water: CubicMetres, gases: [GasSpeciesAmount] = []) throws {
        var seen: Set<String> = []
        for amount in gases {
            guard seen.insert(amount.speciesID).inserted else {
                throw LiquidLedgerError.duplicateSpecies(amount.speciesID)
            }
        }
        self.initialVolume = water
        self.initialExact = try ExactVolume(water.value)
        self.volume = water
        self.totalInput = .zero
        self.totalOutput = .zero
        self.pendingWater = []
        self.pendingVolume = .zero
        self.drainingToEmpty = false
        self.gasSpeciesMoles = gases
        self.stock = try ExactVolume(water.value)
        self.inputs = .zero
        self.outputs = .zero
        self.queue = []
        self.reserved = .zero
    }

    private init(copying prior: Self, stock: ExactVolume, inputs: ExactVolume,
                 outputs: ExactVolume, queue: [ExactVolume], reserved: ExactVolume,
                 draining: Bool, gases: [GasSpeciesAmount]? = nil) throws {
        self.initialVolume = prior.initialVolume
        self.initialExact = prior.initialExact
        self.volume = CubicMetres(validated: stock.rounded)
        self.totalInput = CubicMetres(validated: inputs.rounded)
        self.totalOutput = CubicMetres(validated: outputs.rounded)
        self.pendingWater = queue.map { CubicMetres(validated: $0.rounded) }
        self.pendingVolume = CubicMetres(validated: reserved.rounded)
        self.drainingToEmpty = draining
        self.gasSpeciesMoles = gases ?? prior.gasSpeciesMoles
        self.stock = stock
        self.inputs = inputs
        self.outputs = outputs
        self.queue = queue
        self.reserved = reserved
        try verifyConservation()
    }

    private init(initial:ExactVolume,gases:[GasSpeciesAmount]) throws {
        _ = try Self(water:.zero,gases:gases)
        initialExact=initial; initialVolume=CubicMetres(validated:initial.rounded)
        volume=initialVolume; totalInput = .zero; totalOutput = .zero
        pendingWater=[]; pendingVolume = .zero; drainingToEmpty=false
        gasSpeciesMoles=gases;stock=initial;inputs = .zero;outputs = .zero;queue=[];reserved = .zero
    }

    /// Explicit reference-size change, not an input/output event. All existing
    /// exchange totals and queued pieces keep their meaning in the new capacity.
    func rescaled(volumeFactor:Double,gasFactor:Double) throws -> Self {
        guard volumeFactor.isFinite,volumeFactor>0,gasFactor.isFinite,gasFactor>0 else {throw LiquidLedgerError.invalidVolume}
        let gases=try gasSpeciesMoles.map{try GasSpeciesAmount(speciesID:$0.speciesID,moles:GasMoles($0.moles.value*gasFactor))}
        let prior=try Self(initial:initialExact.scaled(by:volumeFactor),gases:gases)
        return try Self(copying:prior,stock:stock.scaled(by:volumeFactor),inputs:inputs.scaled(by:volumeFactor),
            outputs:outputs.scaled(by:volumeFactor),queue:queue.map{try $0.scaled(by:volumeFactor)},
            reserved:reserved.scaled(by:volumeFactor),draining:drainingToEmpty)
    }

    /// Changes gas metadata without resetting water stock, exchanges or FIFO.
    public func replacingGasSpecies(_ gases: [GasSpeciesAmount]) throws -> Self {
        _ = try Self(water: .zero, gases: gases) // Existing species validation.
        return try Self(copying: self, stock: stock, inputs: inputs, outputs: outputs,
            queue: queue, reserved: reserved, draining: drainingToEmpty, gases: gases)
    }

    public func enqueueWater(_ amount: CubicMetres) throws -> Self {
        guard amount.value > 0 else { throw LiquidLedgerError.zeroQueuedInput }
        let scheduled = try ExactVolume(amount.value)
        return try Self(copying: self, stock: stock, inputs: inputs, outputs: outputs,
                        queue: queue + [scheduled], reserved: reserved.adding(scheduled), draining: false)
    }

    /// Check that an in-flight command still owns one positive reservation,
    /// within its recorded amount using the ledger's exact representation.
    func hasSingleWaterReservation(within scheduled: Double) throws -> Bool {
        guard queue.count == 1, !drainingToEmpty, !reserved.isZero else { return false }
        return try !reserved.exceeds(ExactVolume(scheduled))
    }

    /// Supersede pending input without instantly discarding existing stock.
    /// Timed emptying still records each actual output through the same ledger.
    public func cancellingQueuedWater() throws -> Self {
        try Self(copying:self,stock:stock,inputs:inputs,outputs:outputs,
                 queue:[],reserved:.zero,draining:false)
    }

    /// Cancels only older pending inputs; a later water command disarms this target.
    public func beginEmpty() throws -> Self {
        try Self(copying: self, stock: stock, inputs: inputs, outputs: outputs,
                 queue: [], reserved: .zero, draining: true)
    }

    /// Capacity is a caller-supplied unverified scalar, not a physical certificate.
    /// Emptying is the reviewed fixture's algebraic end state, not timed outflow.
    public func proposeBookkeepingPiece(pump: CubicMetres, requestedOutput: CubicMetres,
                                        unverifiedCavityCapacity: CubicMetres) throws -> LiquidInventoryProposal {
        try proposeScheduledPiece(request:ExactVolume(pump.value),requestedOutput:requestedOutput,
            unverifiedCavityCapacity:unverifiedCavityCapacity)
    }

    /// Called only when the last already-scheduled input ramp completes.
    /// Consumes the exact reservation, never creates an unrequested input or
    /// turns a rounding tolerance into physical stock.
    public func proposeCompletingQueuedInput(unverifiedCavityCapacity:CubicMetres) throws -> LiquidInventoryProposal {
        try proposeScheduledPiece(request:reserved,requestedOutput:.zero,
            unverifiedCavityCapacity:unverifiedCavityCapacity)
    }
    private func proposeScheduledPiece(request:ExactVolume,requestedOutput:CubicMetres,
        unverifiedCavityCapacity:CubicMetres) throws -> LiquidInventoryProposal {
        let budget: ExactVolume
        if try request.exceeds(reserved) {
            let excess = try request.subtracting(reserved)
            guard !reserved.isZero && excess.rounded <= 8 * reserved.rounded.ulp else {
                throw LiquidLedgerError.unscheduledInput
            }
            budget = reserved
        } else { budget = request }
        var remaining = budget
        var nextQueue: [ExactVolume] = []
        for scheduled in queue {
            if remaining.isZero { nextQueue.append(scheduled) }
            else if try scheduled.exceeds(remaining) {
                nextQueue.append(try scheduled.subtracting(remaining))
                remaining = .zero
            } else {
                remaining = try remaining.subtracting(scheduled)
            }
        }
        let actualInput = try budget.subtracting(remaining)
        let beforeOutput = try stock.adding(actualInput)
        let outputRequest = try ExactVolume(requestedOutput.value)
        let actualOutput: ExactVolume
        if try drainingToEmpty || outputRequest.exceeds(beforeOutput) {
            actualOutput = beforeOutput
        } else { actualOutput = outputRequest }
        let after = try beforeOutput.subtracting(actualOutput)
        guard try !after.exceeds(ExactVolume(unverifiedCavityCapacity.value)) else {
            throw LiquidLedgerError.capacityExceeded
        }
        let candidate = try Self(copying: self, stock: after, inputs: inputs.adding(actualInput),
                                 outputs: outputs.adding(actualOutput), queue: nextQueue,
                                 reserved: reserved.subtracting(actualInput),
                                 draining: drainingToEmpty && !after.isZero)
        return LiquidInventoryProposal(base: self, candidate: candidate,
            actualInput: CubicMetres(validated: actualInput.rounded),
            actualOutput: CubicMetres(validated: actualOutput.rounded),
            actualInputExpansionM3: actualInput.terms, actualOutputExpansionM3: actualOutput.terms)
    }

    /// Exact conservation of the represented binary64 input values, including
    /// below-display-ULP residuals. No scale-dependent epsilon creates water.
    public func verifyConservation() throws {
        let balance = try normalizedPartials(initialExact.terms + inputs.terms +
            outputs.terms.map { -$0 } + stock.terms.map { -$0 })
        let queueBalance = try normalizedPartials(queue.flatMap(\.terms) + reserved.terms.map { -$0 })
        guard balance.isEmpty && queueBalance.isEmpty else { throw LiquidLedgerError.conservationFailure }
    }
}

/// A nonnegative exact sum of binary64 terms, with a finite supported aggregate.
/// Error-free transforms are valid without fast-math; builds deliberately omit it.
private struct ExactVolume: Equatable, Sendable {
    let terms: [Double]
    let rounded: Double
    var isZero: Bool { terms.isEmpty }
    static let zero = Self(zero: ())
    private init(zero: Void) { terms = []; rounded = 0 }
    init(_ value: Double) throws { try self.init(terms: [value]) }
    fileprivate init(terms: [Double]) throws {
        let parts = try normalizedPartials(terms)
        guard (parts.last ?? 0) >= 0 else { throw LiquidLedgerError.conservationFailure }
        let scalar = roundedPartials(parts)
        guard scalar.isFinite else { throw LiquidLedgerError.arithmeticOverflow }
        let aboveMaximum = try normalizedPartials(parts + [-Double.greatestFiniteMagnitude])
        guard (aboveMaximum.last ?? 0) <= 0 else { throw LiquidLedgerError.arithmeticOverflow }
        self.terms = parts
        self.rounded = scalar
    }
    func scaled(by factor:Double) throws -> Self {
        var result:[Double]=[]
        for term in terms {
            let product=term*factor
            guard product.isFinite else {throw LiquidLedgerError.arithmeticOverflow}
            guard term==0 || product != 0 else {throw LiquidLedgerError.conversionUnderflow}
            result.append(product)
            result.append((-product).addingProduct(term,factor))
        }
        return try Self(terms:result)
    }
    func adding(_ other: Self) throws -> Self { try Self(terms: terms + other.terms) }
    func subtracting(_ other: Self) throws -> Self { try Self(terms: terms + other.terms.map { -$0 }) }
    func exceeds(_ other: Self) throws -> Bool {
        try (normalizedPartials(terms + other.terms.map { -$0 }).last ?? 0) > 0
    }
}

/// Round the exact expansion once. A smaller remaining tail decides a halfway
/// tie that would otherwise be rounded prematurely when adding high terms first.
private func roundedPartials(_ parts: [Double]) -> Double {
    guard var high = parts.last else { return 0 }
    var index = parts.count - 1
    var low = 0.0
    while index > 0 {
        index -= 1
        let x = high
        let y = parts[index]
        high = x + y
        low = y - (high - x)
        if low != 0 { break }
    }
    if index > 0 && ((low < 0 && parts[index - 1] < 0) || (low > 0 && parts[index - 1] > 0)) {
        let correction = 2 * low
        let adjusted = high + correction
        if adjusted - high == correction { high = adjusted }
    }
    return high
}

/// Error-free partial expansion. Choose opposite-sign terms before same-sign
/// accumulation so cancellation does not spuriously overflow (e.g. M + M - M).
private func normalizedPartials(_ values: [Double]) throws -> [Double] {
    var positive = values.filter { $0 > 0 }
    var negative = values.filter { $0 < 0 }
    guard values.allSatisfy(\.isFinite) else { throw LiquidLedgerError.arithmeticOverflow }
    var partials: [Double] = []
    while !positive.isEmpty || !negative.isEmpty {
        var x: Double
        if (partials.last ?? 0) > 0 && !negative.isEmpty { x = negative.removeLast() }
        else if !positive.isEmpty { x = positive.removeLast() }
        else { x = negative.removeLast() }
        var kept: [Double] = []
        for p in partials {
            var y = p
            if abs(x) < abs(y) { swap(&x, &y) }
            let high = x + y
            guard high.isFinite else { throw LiquidLedgerError.arithmeticOverflow }
            let low = y - (high - x)
            if low != 0 { kept.append(low) }
            x = high
        }
        if x != 0 { kept.append(x) }
        partials = kept
    }
    return partials
}


// Persist exact binary64 expansions, not rounded display totals. This is the
// same ledger's representation, not an App-side or per-material water store.
extension LiquidInventory: Codable {
    private struct Archive: Codable {
        let version: Int
        let initialBits: UInt64
        var initialExpansionBits: [UInt64]? = nil
        let stockBits: [UInt64]
        let inputBits: [UInt64]
        let outputBits: [UInt64]
        let queueBits: [[UInt64]]
        let reservedBits: [UInt64]
        let draining: Bool
        let species: [String]
        let gasBits: [UInt64]
    }
    public func encode(to encoder: Encoder) throws {
        try verifyConservation()
        var c = encoder.singleValueContainer()
        try c.encode(Archive(version:1, initialBits:initialVolume.value.bitPattern, initialExpansionBits:initialExact.terms.map(\.bitPattern),
            stockBits:stock.terms.map(\.bitPattern),inputBits:inputs.terms.map(\.bitPattern),
            outputBits:outputs.terms.map(\.bitPattern),queueBits:queue.map{$0.terms.map(\.bitPattern)},
            reservedBits:reserved.terms.map(\.bitPattern),draining:drainingToEmpty,
            species:gasSpeciesMoles.map(\.speciesID),gasBits:gasSpeciesMoles.map{$0.moles.value.bitPattern}))
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let a = try c.decode(Archive.self)
        guard a.version == 1, a.species.count == a.gasBits.count else {
            throw DecodingError.dataCorruptedError(in:c,debugDescription:"Unsupported liquid ledger version or species shape")
        }
        let initial = try CubicMetres(Double(bitPattern:a.initialBits))
        let gases = try zip(a.species,a.gasBits).map {try GasSpeciesAmount(speciesID:$0.0,moles:GasMoles(Double(bitPattern:$0.1)))}
        let prior = try Self(initial:ExactVolume(terms:a.initialExpansionBits?.map{Double(bitPattern:$0)} ?? [initial.value]), gases:gases)
        guard prior.initialVolume == initial else {throw LiquidLedgerError.conservationFailure}
        func exact(_ bits:[UInt64]) throws -> ExactVolume {try ExactVolume(terms:bits.map{Double(bitPattern:$0)})}
        self = try Self(copying:prior,stock:exact(a.stockBits),inputs:exact(a.inputBits),
            outputs:exact(a.outputBits),queue:a.queueBits.map{try exact($0)},reserved:exact(a.reservedBits),draining:a.draining)
    }
}
