import Foundation

/// Isolated proposal: no owner mutations, pose inputs, body coordinates or rest resets.
struct ShortTerminalPressureReference: Sendable {
    enum Mode: Sendable { case elastic, rigid, zeroTension }
    enum Failure: Error { case invalidReference, invalidInput, callerModeRequired, unrepresentable }
    struct Knot: Sendable { let area: Double; let pressure: Double }
    struct Response: Sendable {
        let rawArea: Double
        let cappedArea: Double
        let physicalCapActive: Bool
        let aboveAuthoredMaximum: Bool
        let allEndpointAreasWithinCap: Bool
    }
    static let version = "short-terminal-pressure-area-linear-v1"
    let identity: String
    let deflated: Knot
    let normal: Knot
    let maximum: Knot
    let referenceTerminalThickness: Double

    init(identity: String, deflated: Knot, normal: Knot, maximum: Knot,
         referenceTerminalThickness: Double) throws {
        let values = [deflated.area,normal.area,maximum.area,deflated.pressure,
                      normal.pressure,maximum.pressure,referenceTerminalThickness]
        guard !identity.isEmpty, values.allSatisfy({ $0.isFinite }),
              0 < deflated.area, deflated.area < normal.area, normal.area < maximum.area,
              deflated.pressure == 0, 0 < normal.pressure, normal.pressure < maximum.pressure,
              referenceTerminalThickness > 0 else { throw Failure.invalidReference }
        self.identity = identity; self.deflated = deflated; self.normal = normal
        self.maximum = maximum; self.referenceTerminalThickness = referenceTerminalThickness
    }

    func evaluate(pressure: Double, mode: Mode, tensionScale: Double,
                  terminalThickness: Double, existingRegionAreaCap: Double) throws -> Response {
        // Dispatch existing frozen/zero-tension caller policies before calling this evaluator.
        guard case .elastic = mode else { throw Failure.callerModeRequired }
        guard [pressure,tensionScale,terminalThickness,existingRegionAreaCap].allSatisfy({ $0.isFinite }),
              tensionScale > 0, terminalThickness > 0, existingRegionAreaCap >= deflated.area
        else { throw Failure.invalidInput }
        let scale = tensionScale * (terminalThickness/referenceTerminalThickness)
        guard scale.isFinite, scale > 0 else { throw Failure.unrepresentable }
        let p = max(pressure,0)/scale
        guard p.isFinite else { throw Failure.unrepresentable }
        let raw: Double
        // Exact endpoint returns; do not hide overflow or clamp authored MAX.
        if p == 0 { raw = deflated.area }
        else if p == normal.pressure { raw = normal.area }
        else if p == maximum.pressure { raw = maximum.area }
        else if p < normal.pressure {
            raw = deflated.area + (normal.area-deflated.area)*(p/normal.pressure)
        } else {
            raw = normal.area + (maximum.area-normal.area)*((p-normal.pressure)/(maximum.pressure-normal.pressure))
        }
        guard raw.isFinite else { throw Failure.unrepresentable }
        return Response(rawArea:raw,cappedArea:min(raw,existingRegionAreaCap),
                        physicalCapActive:raw > existingRegionAreaCap,
                        aboveAuthoredMaximum:raw > maximum.area,
                        allEndpointAreasWithinCap:existingRegionAreaCap >= maximum.area)
    }

    func pressure(atArea area: Double) throws -> Double {
        guard area.isFinite, area >= deflated.area else { throw Failure.invalidInput }
        let a = area <= normal.area ? deflated : normal
        let b = area <= normal.area ? normal : maximum
        let p = a.pressure + (b.pressure-a.pressure)*((area-a.area)/(b.area-a.area))
        guard p.isFinite else { throw Failure.unrepresentable }
        return p
    }
}
