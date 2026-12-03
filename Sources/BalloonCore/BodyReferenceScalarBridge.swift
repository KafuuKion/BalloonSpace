import Foundation

/// Isolated reviewed numerical boundary. No production admission or inventory writes.
/// Command intent never replaces actual species-summed/ramped stock in a root solve.
enum BodyReferenceScalarBridge {
    enum Failure: Error { case invalidScalar, exceedsBudget, unavailableEOS }
    struct InventorySeed {
        let intent: BodyGasReference.CanonicalStock
        let moles: Double
        let maximumAbsoluteStockError: Double
    }
    struct AreaRepresentative {
        let bracket: BodyGasReference.Root
        let area: Double
        let maximumAbsoluteAreaError: Double
    }
    struct PressureRepresentative {
        let absolutePressureEnclosure: BodyInterval
        let absolutePressure: Double
        let gaugePressure: Double
        let maximumRelativeAbsolutePressureError: Double
    }

    private static func error(value: Double, lower: Double, upper: Double) throws -> Double {
        guard value.isFinite, lower.isFinite, upper.isFinite, lower <= upper else {
            throw Failure.invalidScalar
        }
        let raw = max(abs(value - lower), abs(value - upper))
        let bound = raw == 0 ? 0 : raw.nextUp
        guard bound.isFinite else { throw Failure.invalidScalar }
        return bound
    }

    /// The finite midpoint is deterministic; its mathematical endpoint intent is
    /// retained separately. Verify legacy N retention to rounding in acceptance tests.
    static func inventorySeed(reference: BodyGasReference,
                              endpoint: BodyGasReference.Endpoint) throws -> InventorySeed {
        let token = try reference.canonical(endpoint: endpoint)
        let moles = token.enclosure.midpoint
        guard moles.isFinite, token.enclosure.contains(moles),
              endpoint == .deflated ? moles == 0 : moles > 0 else { throw Failure.invalidScalar }
        return InventorySeed(intent: token, moles: moles,
            maximumAbsoluteStockError: try error(value: moles, lower: token.enclosure.lo, upper: token.enclosure.hi))
    }

    /// Midpoint of a certified root, with complete bracket retained. Uses the lower
    /// enclosure of authored MAX for a conservative scale-dependent width bound.
    static func areaRepresentative(_ root: BodyGasReference.Root,
                                   authoredMaximumArea: BodyInterval) throws -> AreaRepresentative {
        guard authoredMaximumArea.lo > 0, root.lower.isFinite, root.upper.isFinite,
              root.lower > 0, root.lower <= root.upper else { throw Failure.invalidScalar }
        let width = root.upper == root.lower ? 0 : (root.upper - root.lower).nextUp
        let budget = (authoredMaximumArea.lo * 0x1p-32).nextDown
        guard width.isFinite, width >= 0, budget > 0, width <= budget else { throw Failure.exceedsBudget }
        let value = root.lower * 0.5 + root.upper * 0.5
        guard value.isFinite, root.lower <= value, value <= root.upper else { throw Failure.invalidScalar }
        return AreaRepresentative(bracket: root, area: value,
            maximumAbsoluteAreaError: try error(value: value, lower: root.lower, upper: root.upper))
    }

    /// EOS enclosure of the same actual-stock area root, with outward operations.
    /// Empty endpoint and instantaneous 0/0 are intentionally separate owner cases.
    static func pressureRepresentative(reference: BodyGasReference, actualMoles: Double,
                                       area: AreaRepresentative,
                                       membranePressureAtRepresentative: BodyInterval,
                                       environment: BodyGasReference.Environment) throws -> PressureRepresentative {
        guard actualMoles.isFinite, actualMoles > 0 else { throw Failure.unavailableEOS }
        let volume = try reference.volume(area: BodyInterval(lo: area.bracket.lower, hi: area.bracket.upper))
        guard volume.lo > 0 else { throw Failure.unavailableEOS }
        let product = actualMoles * environment.rt
        guard product.isFinite, product > 0 else { throw Failure.invalidScalar }
        let lower = (product.nextDown / volume.hi).nextDown
        let upper = (product.nextUp / volume.lo).nextUp
        let enclosure = try BodyInterval(lo: lower, hi: upper)
        guard lower > 0 else { throw Failure.invalidScalar }
        let pointVolume = try reference.volume(area: BodyInterval(area.area))
        guard pointVolume.lo > 0 else { throw Failure.unavailableEOS }
        let absolute = product / pointVolume.midpoint
        let bound = try error(value: absolute, lower: lower, upper: upper)
        let membraneLower = (environment.pressure + membranePressureAtRepresentative.lo).nextDown
        let membraneUpper = (environment.pressure + membranePressureAtRepresentative.hi).nextUp
        guard membraneLower > 0, membraneUpper.isFinite else { throw Failure.invalidScalar }
        // Includes both root-area uncertainty and EOS-versus-membrane residual;
        // a small root interval alone is not sufficient pressure acceptance.
        let residual = max(abs(lower - membraneUpper), abs(upper - membraneLower)).nextUp
        let relative = (max(bound, residual) / min(lower, membraneLower)).nextUp
        guard relative.isFinite, relative <= 1e-6 else { throw Failure.exceedsBudget }
        let gauge = absolute - environment.pressure
        guard gauge.isFinite else { throw Failure.invalidScalar }
        return PressureRepresentative(absolutePressureEnclosure: enclosure, absolutePressure: absolute,
                                      gaugePressure: gauge, maximumRelativeAbsolutePressureError: relative)
    }

    /// EOS pressure of the actual stock held at the membrane's limit area (Q3/R12).
    /// There the membrane law alone no longer balances the gas: the limit carries
    /// the rest as a reaction, which can only push inward. So the EOS pressure is
    /// not expected to equal ambient plus the law pressure, as in
    /// `pressureRepresentative`; instead it must not fall below it (a nonnegative
    /// reaction, the complementarity condition of the constrained equilibrium).
    /// Both that deficit and the EOS enclosure width share the same 1e-6 relative
    /// budget. `displacedVolume` is the same imposed capacity loss as the
    /// pressure-depth solve (0 elsewhere).
    static func limitPressureRepresentative(reference: BodyGasReference, actualMoles: Double,
                                            area: AreaRepresentative,
                                            membranePressureAtRepresentative: BodyInterval,
                                            displacedVolume: Double = 0,
                                            environment: BodyGasReference.Environment) throws -> PressureRepresentative {
        guard actualMoles.isFinite, actualMoles > 0, displacedVolume.isFinite else { throw Failure.unavailableEOS }
        let volume = try reference.volume(area: BodyInterval(lo: area.bracket.lower, hi: area.bracket.upper))
        let capacityLower = (volume.lo - displacedVolume).nextDown
        let capacityUpper = (volume.hi - displacedVolume).nextUp
        guard capacityLower > 0, capacityUpper.isFinite else { throw Failure.unavailableEOS }
        let product = actualMoles * environment.rt
        guard product.isFinite, product > 0 else { throw Failure.invalidScalar }
        let lower = (product.nextDown / capacityUpper).nextDown
        let upper = (product.nextUp / capacityLower).nextUp
        let enclosure = try BodyInterval(lo: lower, hi: upper)
        guard lower > 0 else { throw Failure.invalidScalar }
        let pointCapacity = try reference.volume(area: BodyInterval(area.area)).midpoint - displacedVolume
        guard pointCapacity > 0 else { throw Failure.unavailableEOS }
        let absolute = product / pointCapacity
        let bound = try error(value: absolute, lower: lower, upper: upper)
        let membraneUpper = (environment.pressure + membranePressureAtRepresentative.hi).nextUp
        guard membraneUpper.isFinite, membraneUpper > 0 else { throw Failure.invalidScalar }
        let deficit = max(membraneUpper - lower, 0)
        let relative = (max(bound, deficit) / lower).nextUp
        guard relative.isFinite, relative <= 1e-6 else { throw Failure.exceedsBudget }
        let gauge = absolute - environment.pressure
        guard gauge.isFinite else { throw Failure.invalidScalar }
        return PressureRepresentative(absolutePressureEnclosure: enclosure, absolutePressure: absolute,
                                      gaugePressure: gauge, maximumRelativeAbsolutePressureError: relative)
    }
}
