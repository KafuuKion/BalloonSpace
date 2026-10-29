#if BALLOON_DONUT_PRODUCT_PREPARATION
/// Invocation-local facts only. The caller supplies the SAME terminal ledger's
/// debit, and the actual owner certifier calls beginActualOwnerCall immediately
/// before every sweep. This helper creates no work allowance or motion authority.
final class OwnedEarlyAcceptedMotionAccounting {
    private(set) var unchargedActualOwnerCalls = 0
    private(set) var earlyProbeReserved = false
    private(set) var coherentRouteActivated = false
    private(set) var charging = false
    private(set) var prepaidCallPending = false
    private(set) var finalValidationReserved = false

    /// Read-only admission fact; creates no ledger, reservation or authority.
    var physicalEndpointRecoveryReady: Bool {
        earlyProbeReserved && charging && !prepaidCallPending
            && unchargedActualOwnerCalls == 0 && !finalValidationReserved
    }

    /// Checked activation of the SAME ledger, without a probe, debit or grant.
    /// Caller separately authenticates the actual owner invocation binding.
    var coherentRouteReady: Bool {
        coherentRouteActivated && charging && !earlyProbeReserved && !prepaidCallPending
            && unchargedActualOwnerCalls == 0 && !finalValidationReserved
    }
    func activateCoherentRoute() -> Bool {
        guard !coherentRouteActivated, !charging, !earlyProbeReserved, !prepaidCallPending,
              !finalValidationReserved, unchargedActualOwnerCalls == 0 else { return false }
        coherentRouteActivated = true
        charging = true
        return true
    }

    /// Existing recovery sites retain exactly their old one-call predebit.
    /// Once the early route is active, the owner closure performs each debit.
    func reserveExistingRecoveryCall(debit: () -> Bool) -> Bool {
        guard !prepaidCallPending, !finalValidationReserved else { return false }
        if charging { return true }
        guard debit() else { return false }
        prepaidCallPending = true
        return true
    }
    /// One causal probe per terminal invocation, only before any uncharged
    /// actual-owner work. An outstanding old reservation cannot be repurposed.
    func reserveEarlyProbe(debit: () -> Bool) -> Bool {
        guard !earlyProbeReserved, !charging, !prepaidCallPending, !finalValidationReserved,
              unchargedActualOwnerCalls == 0, debit() else { return false }
        earlyProbeReserved = true
        charging = true
        prepaidCallPending = true
        return true
    }
    /// Conservative, non-reusable reservation for the one existing
    /// ownedEndSubstep validateProvisional after terminal return. No approval,
    /// result or continuation is created; intervening failure spends the slot.
    func reserveFinalValidation(debit: () -> Bool) -> Bool {
        guard charging, !prepaidCallPending, !finalValidationReserved, debit() else { return false }
        finalValidationReserved = true
        return true
    }
    func beginActualOwnerCall(debit: () -> Bool) -> Bool {
        guard !finalValidationReserved else { return false }
        if prepaidCallPending {
            prepaidCallPending = false
            return true
        }
        if charging { return debit() }
        // A read-only fact about old default-path work; its ledger is unchanged.
        unchargedActualOwnerCalls += 1
        return true
    }
}
#endif
