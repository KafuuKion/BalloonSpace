import Foundation

/// SI-only, immutable candidate material data. A monotone curve is not certified physics.
public enum MaterialCurveFailure: Error, Equatable, Sendable {
    case invalidConfiguration(String), invalidStretch, unrepresentablePressure
    case unsupportedVersion, corruptArchive, incompatibleMaximumStretch
    case candidateDisabled, staleEditor
}

private struct CurveKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

private func curveFields(_ decoder: Decoder, _ allowed: Set<String>) throws {
    let values = try decoder.container(keyedBy: CurveKey.self)
    guard Set(values.allKeys.map(\.stringValue)).isSubset(of: allowed) else {
        throw MaterialCurveFailure.corruptArchive
    }
}

public struct MaterialCurvePoint: Codable, Equatable, Sendable {
    public let stretch: Double
    public let tensionNPerM: Double
    public init(stretch: Double, tensionNPerM: Double) throws {
        guard stretch.isFinite, stretch >= 1, tensionNPerM.isFinite, tensionNPerM >= 0 else {
            throw MaterialCurveFailure.invalidConfiguration("invalid SI point")
        }
        self.stretch = stretch; self.tensionNPerM = tensionNPerM
    }
    enum CodingKeys: String, CodingKey { case stretch, tensionNPerM }
    public init(from decoder: Decoder) throws {
        try curveFields(decoder, ["stretch", "tensionNPerM"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(stretch: c.decode(Double.self, forKey: .stretch),
                      tensionNPerM: c.decode(Double.self, forKey: .tensionNPerM))
    }
}

public struct MaterialPressurePreview: Codable, Equatable, Sendable {
    public static let sphereModel = "uniform-equibiaxial-sphere-2T-over-lambda-r0"
    public let model: String
    public let unstretchedRadiusM: Double
    public let ambientPressurePa: Double
    public let tensionScale: Double
    public init(unstretchedRadiusM: Double, ambientPressurePa: Double = 101325,
                tensionScale: Double = 1) throws {
        guard unstretchedRadiusM.isFinite, unstretchedRadiusM > 0,
              ambientPressurePa.isFinite, ambientPressurePa >= 0,
              tensionScale.isFinite, tensionScale >= 0 else {
            throw MaterialCurveFailure.invalidConfiguration("invalid spherical preview units")
        }
        model = Self.sphereModel; self.unstretchedRadiusM = unstretchedRadiusM
        self.ambientPressurePa = ambientPressurePa; self.tensionScale = tensionScale
    }
    enum CodingKeys: String, CodingKey { case model, unstretchedRadiusM, ambientPressurePa, tensionScale }
    public init(from decoder: Decoder) throws {
        try curveFields(decoder, ["model", "unstretchedRadiusM", "ambientPressurePa", "tensionScale"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(String.self, forKey: .model) == Self.sphereModel else { throw MaterialCurveFailure.corruptArchive }
        try self.init(unstretchedRadiusM: c.decode(Double.self, forKey: .unstretchedRadiusM),
                      ambientPressurePa: c.decode(Double.self, forKey: .ambientPressurePa),
                      tensionScale: c.decode(Double.self, forKey: .tensionScale))
    }
}

public struct MaterialPressureSample: Equatable, Sendable {
    public let stretch: Double, tensionNPerM: Double, overpressurePa: Double, absolutePressurePa: Double
}

public struct MaterialCurveConfiguration: Codable, Equatable, Sendable {
    public let id: String, name: String
    public let maxStretch: Double
    public let nonRupturing: Bool
    public let certificationStatus: String
    public let points: [MaterialCurvePoint]
    public let pressurePreview: MaterialPressurePreview
    public init(id: String, name: String, maxStretch: Double, points: [MaterialCurvePoint],
                pressurePreview: MaterialPressurePreview) throws {
        guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, id.count <= 80,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 200,
              maxStretch.isFinite, maxStretch > 1, (2...4096).contains(points.count),
              points.first?.stretch == 1, points.first?.tensionNPerM == 0,
              points.last?.stretch == maxStretch else {
            throw MaterialCurveFailure.invalidConfiguration("name, endpoints or stretch range")
        }
        for i in 1..<points.count {
            let a = points[i-1], b = points[i]
            let slope = (b.tensionNPerM - a.tensionNPerM) / (b.stretch - a.stretch)
            guard b.stretch > a.stretch, b.tensionNPerM >= a.tensionNPerM, slope.isFinite else {
                throw MaterialCurveFailure.invalidConfiguration("nonmonotone points or nonrepresentable slope")
            }
        }
        self.id = id; self.name = name; self.maxStretch = maxStretch
        self.points = points; self.pressurePreview = pressurePreview
        nonRupturing = true; certificationStatus = "uncertified"
    }
    enum CodingKeys: String, CodingKey { case id, name, maxStretch, nonRupturing, certificationStatus, points, pressurePreview }
    public init(from decoder: Decoder) throws {
        try curveFields(decoder, ["id", "name", "maxStretch", "nonRupturing", "certificationStatus", "points", "pressurePreview"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(Bool.self, forKey: .nonRupturing),
              try c.decode(String.self, forKey: .certificationStatus) == "uncertified" else { throw MaterialCurveFailure.corruptArchive }
        try self.init(id: c.decode(String.self, forKey: .id), name: c.decode(String.self, forKey: .name),
                      maxStretch: c.decode(Double.self, forKey: .maxStretch),
                      points: c.decode([MaterialCurvePoint].self, forKey: .points),
                      pressurePreview: c.decode(MaterialPressurePreview.self, forKey: .pressurePreview))
    }
    private func interval(_ lambda: Double) -> Int {
        var lo = 1, hi = points.count - 1
        while lo < hi { let mid = (lo + hi) / 2; if points[mid].stretch < lambda { lo = mid + 1 } else { hi = mid } }
        return lo
    }
    public func tension(_ lambda: Double) throws -> Double {
        guard lambda.isFinite, lambda > 0, lambda <= maxStretch else { throw MaterialCurveFailure.invalidStretch }
        if lambda <= 1 { return 0 }
        let i = interval(lambda), a = points[i-1], b = points[i]
        if lambda == b.stretch { return b.tensionNPerM }
        let fraction = (lambda - a.stretch) / (b.stretch - a.stretch)
        return a.tensionNPerM + fraction * (b.tensionNPerM - a.tensionNPerM)
    }
    /// Bounded one-sided/secant tangent avoids the old central difference querying above lambdaMax.
    public func tensionSlope(_ lambda: Double) throws -> Double {
        guard lambda.isFinite, lambda > 0, lambda <= maxStretch else { throw MaterialCurveFailure.invalidStretch }
        if lambda < 1 { return 0 }
        let i = interval(lambda), a = points[i-1], b = points[i]
        return (b.tensionNPerM - a.tensionNPerM) / (b.stretch - a.stretch)
    }
    public func pressure(_ lambda: Double) throws -> MaterialPressureSample {
        let t = try tension(lambda), p = pressurePreview
        let dp = try Self.overpressure(tension: t, lambda: lambda, radius: p.unstretchedRadiusM, scale: p.tensionScale)
        let absolute = p.ambientPressurePa + dp
        guard absolute.isFinite else { throw MaterialCurveFailure.unrepresentablePressure }
        return .init(stretch: lambda, tensionNPerM: t, overpressurePa: dp, absolutePressurePa: absolute)
    }
    /// Exponent-aware SI product/ratio preserves the already-reviewed Python pressure contract.
    public static func overpressure(tension: Double, lambda: Double, radius: Double, scale: Double) throws -> Double {
        guard tension.isFinite, tension >= 0, lambda.isFinite, lambda > 0,
              radius.isFinite, radius > 0, scale.isFinite, scale >= 0 else { throw MaterialCurveFailure.unrepresentablePressure }
        if tension == 0 || scale == 0 { return 0 }
        var mantissa = 1.0, exponent: Int = 0
        for x in [2.0, tension, scale] { var e: Int32 = 0; mantissa *= frexp(x, &e); exponent += Int(e) }
        for x in [lambda, radius] { var e: Int32 = 0; mantissa /= frexp(x, &e); exponent -= Int(e) }
        let result = ldexp(mantissa, Int32(exponent))
        guard result.isFinite, result > 0 else { throw MaterialCurveFailure.unrepresentablePressure }
        return result
    }
}

/// v1 is the prior Python portable envelope; v2 adds a persisted optional selection.
/// Migration preserves every ID, name, knot and preview value, without resampling.
public struct MaterialCurveLibrary: Codable, Equatable, Sendable {
    public static let format = "balloonspace-material-curves"
    public static let units = ["stretch": "dimensionless", "tension": "N/m", "pressure": "Pa", "radius": "m"]
    public static let policy = ["interpolation": "piecewise-linear", "compression": "zero-tension-for-0<lambda<=1",
        "upperEndpoint": "inclusive-finite-sample", "extrapolation": "reject-above-max-stretch", "rupture": "disabled"]
    public let configurations: [MaterialCurveConfiguration]
    public let selectedID: String?
    public static let empty = try! MaterialCurveLibrary(configurations: [])
    public init(configurations: [MaterialCurveConfiguration], selectedID: String? = nil) throws {
        guard configurations.count <= 64, Set(configurations.map(\.id)).count == configurations.count,
              selectedID == nil || configurations.contains(where: { $0.id == selectedID }) else {
            throw MaterialCurveFailure.invalidConfiguration("configuration count, duplicate ID or missing selection")
        }
        self.configurations = configurations; self.selectedID = selectedID
    }
    public func replacing(_ curve: MaterialCurveConfiguration, selectedID: String?) throws -> Self {
        var updated = configurations
        if let i = updated.firstIndex(where: { $0.id == curve.id }) { updated[i] = curve } else { updated.append(curve) }
        return try .init(configurations: updated, selectedID: selectedID)
    }
    enum CodingKeys: String, CodingKey { case format, schemaVersion, units, evaluationPolicy, configurations, selectedID }
    public init(from decoder: Decoder) throws {
        try curveFields(decoder, ["format", "schemaVersion", "units", "evaluationPolicy", "configurations", "selectedID"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decode(Int.self, forKey: .schemaVersion)
        guard version == 1 || version == 2 else { throw MaterialCurveFailure.unsupportedVersion }
        guard try c.decode(String.self, forKey: .format) == Self.format,
              try c.decode([String: String].self, forKey: .units) == Self.units,
              try c.decode([String: String].self, forKey: .evaluationPolicy) == Self.policy,
              version == 2 || !c.contains(.selectedID) else { throw MaterialCurveFailure.corruptArchive }
        try self.init(configurations: c.decode([MaterialCurveConfiguration].self, forKey: .configurations),
                      selectedID: version == 2 ? c.decodeIfPresent(String.self, forKey: .selectedID) : nil)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.format, forKey: .format); try c.encode(2, forKey: .schemaVersion)
        try c.encode(Self.units, forKey: .units); try c.encode(Self.policy, forKey: .evaluationPolicy)
        try c.encode(configurations, forKey: .configurations); try c.encodeIfPresent(selectedID, forKey: .selectedID)
    }
    /// Large enough for the allowed 64 curves x 4096 points (~13 MB compact),
    /// so an edit the editor accepts can always be saved and read back.
    public static let archiveByteLimit = 32 * 1024 * 1024

    public static func read(_ data: Data) throws -> Self {
        try MaterialCurveJSON.validate(data, maxBytes: archiveByteLimit)
        return try JSONDecoder().decode(Self.self, from: data)
    }

    public func savedData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        let formatted = try encoder.encode(self)
        if formatted.count <= Self.archiveByteLimit { return formatted }

        // A readable compact library can exceed the same limit once indented.
        encoder.outputFormatting = [.sortedKeys]
        let compact = try encoder.encode(self)
        guard compact.count <= Self.archiveByteLimit else { throw MaterialCurveFailure.corruptArchive }
        return compact
    }
}
