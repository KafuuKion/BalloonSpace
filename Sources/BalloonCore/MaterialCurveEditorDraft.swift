import Foundation

/// Invalid in-progress edits remain separate from persisted settings.
public struct MaterialCurveEditorDraft: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        public var stretch: Double, tensionNPerM: Double
        public init(stretch: Double, tensionNPerM: Double) { self.stretch = stretch; self.tensionNPerM = tensionNPerM }
    }
    public let id: String
    public var name: String, maxStretch: Double, points: [Point]
    public var unstretchedRadiusM: Double, ambientPressurePa: Double, tensionScale: Double
    public init(_ curve: MaterialCurveConfiguration) {
        id = curve.id; name = curve.name; maxStretch = curve.maxStretch
        points = curve.points.map { .init(stretch: $0.stretch, tensionNPerM: $0.tensionNPerM) }
        unstretchedRadiusM = curve.pressurePreview.unstretchedRadiusM
        ambientPressurePa = curve.pressurePreview.ambientPressurePa; tensionScale = curve.pressurePreview.tensionScale
    }
    public func validatedCurve() throws -> MaterialCurveConfiguration {
        try .init(id: id, name: name, maxStretch: maxStretch,
                  points: points.map { try .init(stretch: $0.stretch, tensionNPerM: $0.tensionNPerM) },
                  pressurePreview: .init(unstretchedRadiusM: unstretchedRadiusM,
                                         ambientPressurePa: ambientPressurePa, tensionScale: tensionScale))
    }
    public func pressureSamples(count: Int = 101) throws -> [MaterialPressureSample] {
        try Self.pressureSamples(for: validatedCurve(), count: count)
    }

    package static func pressureSamples(
        for configuration: @autoclosure () throws -> MaterialCurveConfiguration, count: Int = 101
    ) throws -> [MaterialPressureSample] {
        guard (2...4096).contains(count) else { throw MaterialCurveFailure.invalidConfiguration("preview sample count") }
        let curve = try configuration()
        return try (0..<count).map { i in
            let lambda = i == count - 1 ? curve.maxStretch : 1 + (curve.maxStretch - 1) * Double(i) / Double(count - 1)
            return try curve.pressure(lambda)
        }
    }
}

public enum MaterialCurveCandidatePolicy {
    public static var enabled: Bool {
        #if BALLOON_CUSTOM_MATERIAL_CURVES_CANDIDATE
        return true
        #else
        return false
        #endif
    }
}
