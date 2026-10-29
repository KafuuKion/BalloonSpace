import Foundation

/// Visual-only height request in world metres. No Newton interpretation, gas
/// capacity change, silhouette expansion or authority to enable depth mode.
/// Future caller must bind current gesture/epoch; no product caller exists yet.
struct PressureVisualHeightRequest {
    let center: SIMD2<Float>
    let radius: Float
    let signedDepth: Float // positive depresses toward screen; negative bulges out
    let sampledAt: Double
    let maximumAge: Double
    let acceptedHeldState: Bool
    init?(center: SIMD2<Float>, radius: Float, signedDepth: Float,
          sampledAt: Double, maximumAge: Double, acceptedHeldState: Bool = false) {
        guard center.x.isFinite, center.y.isFinite, radius.isFinite, radius>0,
              signedDepth.isFinite, (1/(radius*radius)).isFinite,
              (6*signedDepth/(radius*radius)).isFinite,
              sampledAt.isFinite, maximumAge.isFinite, maximumAge>0 else { return nil }
        self.center=center;self.radius=radius;self.signedDepth=signedDepth
        self.sampledAt=sampledAt;self.maximumAge=maximumAge;self.acceptedHeldState=acceptedHeldState
    }
    func uniform(now: Double) -> SIMD4<Float> {
        guard now.isFinite, now>=sampledAt, acceptedHeldState || now-sampledAt<=maximumAge else {return .zero}
        return SIMD4(center.x,center.y,radius,signedDepth)
    }
}

/// CPU reference of the exact shader scalar delta-h=-a*(1-r²/R²)^3.
/// C² compact support; derivative is of the same scalar, not a painted normal.
/// Existing base scalar/normal, optical q, draw coverage and Core area law unchanged.
enum PressureVisualHeight {
    static func sample(at point: SIMD2<Double>, center: SIMD2<Double>,
                       radius: Double, signedDepth: Double) -> (height:Double, gradient:SIMD2<Double>) {
        guard radius>0, radius.isFinite, signedDepth.isFinite,
              point.x.isFinite,point.y.isFinite,center.x.isFinite,center.y.isFinite else {return (0,.zero)}
        let d=point-center, rr=radius*radius
        let t=(d.x*d.x+d.y*d.y)/rr
        guard t<1 else {return (0,.zero)}
        let q=1-t
        return (-signedDepth*q*q*q, d*(6*signedDepth*q*q/rr))
    }
    static func normal(_ base: SIMD3<Double>, point: SIMD2<Double>, center: SIMD2<Double>,
                       radius: Double, signedDepth: Double) -> SIMD3<Double> {
        guard radius>0, signedDepth != 0 else {return base}
        let gradient=sample(at:point,center:center,radius:radius,signedDepth:signedDepth).gradient
        guard gradient != .zero else {return base}
        let n=SIMD3(base.x-base.z*gradient.x,base.y-base.z*gradient.y,base.z)
        let length=sqrt(n.x*n.x+n.y*n.y+n.z*n.z)
        return length>0 ? n/length:base
    }
}
