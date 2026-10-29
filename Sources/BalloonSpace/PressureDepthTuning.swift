import Foundation

/// Replaceable initial visual tuning, not physics calibration or a user-fixed
/// dimension. The footprint scales with the accepted body's smaller extent and
/// is resolved once per grab; ordinary clicking and relative pressure calibration
/// remain separate. These two values may change after visual review.
struct PressureDepthTuning {
    let supportRadiusFraction: Double
    let depthToRadiusRatio: Double
    static let initialVisual = PressureDepthTuning(supportRadiusFraction:0.22,depthToRadiusRatio:0.25)!
    init?(supportRadiusFraction: Double, depthToRadiusRatio: Double) {
        guard supportRadiusFraction.isFinite,supportRadiusFraction>0,
              depthToRadiusRatio.isFinite,depthToRadiusRatio>0 else {return nil}
        self.supportRadiusFraction=supportRadiusFraction;self.depthToRadiusRatio=depthToRadiusRatio
    }
    struct Resolved: Equatable {
        let radiusMeters: Double
        let depthMetersPerRelativeUnit: Double
    }
    func resolve(positions: [SIMD2<Double>]) -> Resolved? {
        guard let first=positions.first,positions.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else {return nil}
        var low=first,high=first
        for p in positions {low=SIMD2(min(low.x,p.x),min(low.y,p.y));high=SIMD2(max(high.x,p.x),max(high.y,p.y))}
        let span=min(high.x-low.x,high.y-low.y)
        let radius=span*supportRadiusFraction,depth=radius*depthToRadiusRatio
        guard radius.isFinite,radius>0,depth.isFinite,depth>0 else {return nil}
        return .init(radiusMeters:radius,depthMetersPerRelativeUnit:depth)
    }
}
