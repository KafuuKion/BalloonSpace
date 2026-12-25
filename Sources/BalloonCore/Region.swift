import Foundation

/// Region category: chambers account for area/gas; throats adapt to neighbor pressure.
public enum RegionKind: String, Codable, Sendable {
    case chamber
    case throat
}

/// 2D area-to-3D volume mapping model for balloon regions.
public enum RegionVolumeModel: String, Codable, Sendable {
    case blob
    case tube
}

/// Geometric region descriptor used by partition planning and custom shape calibration.
public final class Region {
    public struct FrozenRelease: Equatable, Codable, Sendable {
        public var from: Double
        public var elapsed: Double
        public var duration: Double
    }

    public let name: String
    public let kind: RegionKind
    public var volumeModel: RegionVolumeModel = .blob
    public var maxLambdaFraction: Double = 0.985
    public var thicknessScale: Double = 1.0
    public var derivesLambdaStdFromThickness: Bool = false
    public var edgeThicknessFactors: [Int: Double] = [:]
    public var lambdaCap: Double = .infinity
    public var lambdaCapRatio: Double?
    public var branchLambda: Double?
    public var derivesThicknessFromChamberPressure: Bool = false
    public let boundaryDomain: RegionBoundaryDomain?
    public let vertexIDs: [Int]
    public internal(set) var edgeIDs: [Int] = []
    public var clusterIDs: [Int]
    public internal(set) var deflatedArea: Double
    public let standardArea: Double
    public let standardVolume: Double
    public internal(set) var volumeCoefficient: Double
    public internal(set) var lambdaStd: Double
    public var moles: Double
    public var meanMolarMass: Double = PhysicsConstants.molarMassAir
    public var liquidVolume: Double = 0
    public internal(set) var area: Double
    public internal(set) var perimeter: Double = 0
    public internal(set) var perimeter0: Double = 0
    public internal(set) var lambdaMean: Double = 1
    public internal(set) var virialPressure: Double = 0
    public var imposedPressure: Double = 0
    public internal(set) var targetArea: Double?
    public var frozenArea: Double?
    public var frozenRelease: FrozenRelease?
    public var shapeMatchingStiffnessScale: Double = 1.0

    public var isThroat: Bool { kind == .throat }
    public var gasMass: Double { moles * meanMolarMass }
    public var liquidMass: Double { liquidVolume * PhysicsConstants.waterDensity }

    public init(name: String, kind: RegionKind, vertexIDs: [Int], deflatedArea: Double, standardArea: Double,
                lambdaStd: Double, moles: Double = 0, boundaryDomain: RegionBoundaryDomain? = nil) {
        self.name = name
        self.kind = kind
        self.vertexIDs = vertexIDs
        self.boundaryDomain = boundaryDomain
        self.clusterIDs = vertexIDs
        self.deflatedArea = deflatedArea
        self.standardArea = standardArea
        self.standardVolume = PhysicsConstants.areaToVolumeCoefficient * pow(standardArea, 1.5)
        self.volumeCoefficient = self.standardVolume / pow(max(standardArea - deflatedArea, 1e-18), 1.5)
        self.lambdaStd = lambdaStd
        self.moles = moles
        self.area = standardArea
    }

    public convenience init(name: String, kind: RegionKind, vertexIDs: [Int], standardArea: Double, lambdaStd: Double) {
        self.init(name: name, kind: kind, vertexIDs: vertexIDs,
                  deflatedArea: standardArea / (lambdaStd * lambdaStd),
                  standardArea: standardArea, lambdaStd: lambdaStd)
    }
}
