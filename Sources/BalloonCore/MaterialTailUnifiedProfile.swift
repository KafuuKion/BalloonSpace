import Foundation

/// Isolated, default-off comparison of continuations sharing one profile contract.
/// It is not imported by product Core. Interval values remain diagnostic until
/// independently certified with the runtime's actual floating-point semantics.
enum ContinuationKind: String, Codable { case exponentialC2 = "exp-c2-v1", rationalCurvatureC2 = "rational-curvature-c2-v1", rangePreservingSaturatingC2 = "range-preserving-saturating-c2-arith-v2" }

struct UnifiedResponse: Codable {
    let profile: TailProfileID
    let tension: Double
    let tangent: Double
    let curvature: Double
    let tailActive: Bool
}

struct UnifiedEdgeResponse: Codable {
    let profile: TailProfileID
    let force: Double
    let tangent: Double
    let energy: Double
}

/// Outward-rounded binary64 interval for arithmetic-only profile expressions.
/// It mirrors the project BodyInterval policy; unsupported/nonfinite operations
/// become invalid and must be refused by the caller.
struct OutwardInterval: Codable {
    let lo: Double
    let hi: Double
    static func point(_ x:Double)->Self { Self(lo:x,hi:x) }
    var valid:Bool { lo.isFinite && hi.isFinite && lo <= hi }
    static var one:Self { point(1) }
    static prefix func - (_ x:Self)->Self { Self(lo:-x.hi,hi:-x.lo) }
    static func + (_ a:Self,_ b:Self)->Self {
        if b.lo == 0 && b.hi == 0 { return a }
        if a.lo == 0 && a.hi == 0 { return b }
        let lo=a.lo+b.lo,hi=a.hi+b.hi
        guard a.valid,b.valid,lo.isFinite,hi.isFinite else { return Self(lo:.nan,hi:.nan) }
        return Self(lo:lo.nextDown,hi:hi.nextUp)
    }
    static func - (_ a:Self,_ b:Self)->Self {
        if a.lo == a.hi,b.lo == b.hi,a.lo == b.lo { return .point(0) }
        if b.lo == 0 && b.hi == 0 { return a }
        return a + (-b)
    }
    static func * (_ a:Self,_ b:Self)->Self {
        guard a.valid,b.valid else { return Self(lo:.nan,hi:.nan) }
        if (a.lo == 0 && a.hi == 0) || (b.lo == 0 && b.hi == 0) { return .point(0) }
        let v=[a.lo*b.lo,a.lo*b.hi,a.hi*b.lo,a.hi*b.hi]
        guard v.allSatisfy({$0.isFinite}),let low=v.min(),let high=v.max() else { return Self(lo:.nan,hi:.nan) }
        return Self(lo:low.nextDown,hi:high.nextUp)
    }
    static func / (_ a:Self,_ b:Self)->Self {
        guard a.valid,b.valid,!(b.lo <= 0 && b.hi >= 0) else { return Self(lo:.nan,hi:.nan) }
        if a.lo == 0 && a.hi == 0 { return .point(0) }
        return a*Self(lo:(1/b.hi).nextDown,hi:(1/b.lo).nextUp)
    }
    func squared()->Self {
        guard valid else { return Self(lo:.nan,hi:.nan) }
        if lo == 0 && hi == 0 { return .point(0) }
        let x=lo*lo,y=hi*hi
        guard x.isFinite,y.isFinite else { return Self(lo:.nan,hi:.nan) }
        return Self(lo:lo <= 0 && hi >= 0 ? 0 : max(0,min(x,y).nextDown),hi:max(x,y).nextUp)
    }
    func clipped(_ lower:Double,_ upper:Double)->Self {
        guard valid else { return Self(lo:.nan,hi:.nan) }
        return Self(lo:max(lower,min(upper,lo)),hi:max(lower,min(upper,hi)))
    }
    func nonnegative()->Self { clipped(0,.greatestFiniteMagnitude) }
}

/// Closed interval for quantities that may become exactly zero at deflation.
struct NonnegativeRange: Codable {
    let lo:Double
    let hi:Double
    init(_ lo:Double,_ hi:Double)throws {
        guard lo.isFinite,hi.isFinite,lo >= 0,hi >= lo else { throw TailCandidateError.invalid("nonnegative range") }
        self.lo=lo;self.hi=hi
    }
}

struct UnifiedStockInput {
    let lambda: TailRange
    let smoothFill: NonnegativeRange
    let perimeter: PositiveRange
    let area: PositiveRange
    let volume: NonnegativeRange
    let ambient: PositiveRange
    let materialScale: NonnegativeRange
    let thicknessScale: NonnegativeRange
    let gasRT: PositiveRange
}

struct UnifiedStockEnvelope: Codable {
    let profile: TailProfileID
    let pressure: TailRange
    let requiredMoles: NonnegativeRange
    let formulaEnclosedWithOutwardArithmetic: Bool
    let enclosureMethod: String
    let certified: Bool
}

struct UnifiedMaterialProfile {
    let law: LatexLaw
    let kind: ContinuationKind
    let id: TailProfileID
    let splice: Double
    let evaluationCeiling: Double
    let sourceCanonical: String
    let ownerRevision: String
    let enabled: Bool
    let materialScale: Double
    let thicknessScale: Double
    private let ts: Double
    private let ks: Double
    private let qs: Double
    private let rate: Double
    private let saturationAmplitude: Double
    private let tailWidth: Double
    private let baselinePrimitiveAtSplice: Double

    init(law: LatexLaw, kind: ContinuationKind, sourceCanonical: String,
         ownerRevision: String, materialScale: Double, thicknessScale: Double,
         evaluationCeiling: Double, enabled: Bool = false) throws {
        guard [law.c1,law.c2,law.t0,law.lambdaMax,law.hardenExponent,evaluationCeiling].allSatisfy({$0.isFinite}),
              law.c1 >= 0, law.c2 >= 0, law.c1+law.c2 > 0, law.t0 > 0,
              law.lambdaMax > 1, law.hardenExponent == 4,
              !sourceCanonical.isEmpty, !ownerRevision.isEmpty,
              materialScale.isFinite, materialScale >= 0,
              thicknessScale.isFinite, thicknessScale >= 0,
              evaluationCeiling > law.lambdaMax, evaluationCeiling.isFinite else {
            throw TailCandidateError.invalid("unified profile inputs")
        }
        let boundary=0.999*law.lambdaMax
        let s=kind == .rangePreservingSaturatingC2 ? law.lambdaMax : boundary
        // BodyGasReference's interval law uses explicit repeated binary64
        // products for these integer powers. The enabled bounded profile uses
        // that same arithmetic model for its in-range point response, so its
        // stock enclosure and point force share one constitutive contract.
        // The default-off path still returns the exact legacy LatexLaw value.
        let t=kind == .rangePreservingSaturatingC2 ? Self.referenceArithmeticTension(law,s) : law.tension(s)
        let width=law.lambdaMax-boundary
        guard s > 1,t.isFinite,t > 0,width.isFinite,width > 0 else { throw TailCandidateError.invalid("unified splice") }
        let d=kind == .rangePreservingSaturatingC2 ? (0.0,0.0) : Self.activeDerivatives(law,s)
        let r=kind == .rangePreservingSaturatingC2 ? 1/width : d.1/d.0
        guard d.0.isFinite,d.1.isFinite,r.isFinite,r > 0,
              (kind == .rangePreservingSaturatingC2 || (d.0 > 0 && d.1 > 0)) else {
            throw TailCandidateError.invalid("unified splice derivatives")
        }
        let boundaryTension=kind == .rangePreservingSaturatingC2 ? Self.referenceArithmeticTension(law,boundary) : law.tension(boundary)
        let amplitude=t-boundaryTension
        guard kind != .rangePreservingSaturatingC2 || amplitude.isFinite && amplitude > 0 else {
            throw TailCandidateError.invalid("range-preserving tail amplitude")
        }
        self.law=law; self.kind=kind; self.splice=s; self.evaluationCeiling=evaluationCeiling
        self.sourceCanonical=sourceCanonical; self.ownerRevision=ownerRevision; self.enabled=enabled
        self.materialScale=materialScale; self.thicknessScale=thicknessScale
        ts=t; ks=d.0; qs=d.1; rate=r;saturationAmplitude=amplitude;tailWidth=width
        baselinePrimitiveAtSplice=try Self.integrateBaseline(law,1,s,useReferenceArithmetic:kind == .rangePreservingSaturatingC2)
        let bits:(Double)->String={String($0.bitPattern,radix:16)}
        id=TailProfileID(lawSource:sourceCanonical,version:kind.rawValue,
            spliceBits:bits(s),evaluationCeilingBits:bits(evaluationCeiling),
            c1Bits:bits(law.c1),c2Bits:bits(law.c2),t0Bits:bits(law.t0),
            lambdaMaxBits:bits(law.lambdaMax),hardenExponentBits:bits(law.hardenExponent),
            materialScaleBits:bits(materialScale),thicknessScaleBits:bits(thicknessScale),ownerRevision:ownerRevision,
            scalePolicy:"edge-gain=2*depth*regionScale*thicknessScale-v1")
    }

    private static func activeDerivatives(_ law:LatexLaw,_ l:Double)->(Double,Double) {
        let den=law.lambdaMax*law.lambdaMax-1
        let x=(l*l-1)/den
        // Actual source tension is flat after the clipped hardening coordinate reaches .999.
        if x >= 0.999 { return (0,0) }
        let xp=2*l/den,xpp=2/den
        let u=pow(x,4),up=4*pow(x,3)*xp,upp=12*x*x*xp*xp+4*pow(x,3)*xpp
        let h=1/(1-u),hp=up*h*h,hpp=upp*h*h+2*up*up*h*h*h
        let a=(law.c1+law.c2*l*l)*(1-pow(l,-6))
        let ap=2*law.c2*l*(1-pow(l,-6))+(law.c1+law.c2*l*l)*6*pow(l,-7)
        let app=2*law.c2*(1-pow(l,-6))+24*law.c2*pow(l,-6)-42*(law.c1+law.c2*l*l)*pow(l,-8)
        return (2*law.t0*(ap*h+a*hp),2*law.t0*(app*h+2*ap*hp+a*hpp))
    }

    // Keep the enabled v2 point-law arithmetic in explicit binary64 steps so
    // its rounded operations are reviewable beside the outward interval path.
    // Each helper is noinline to prevent cross-operation contraction.
    @inline(never) private static func modelAdd(_ a:Double,_ b:Double)->Double { a+b }
    @inline(never) private static func modelSub(_ a:Double,_ b:Double)->Double { a-b }
    @inline(never) private static func modelMul(_ a:Double,_ b:Double)->Double { a*b }
    @inline(never) private static func modelDiv(_ a:Double,_ b:Double)->Double { a/b }

    /// Point evaluator with the explicit integer-power operation order used by
    /// BodyGasReference.Law.tension(Interval). It is enabled only for the
    /// range-preserving candidate; default-off and the comparison profiles
    /// retain the exact LatexLaw call. This is a small floating-point model
    /// contract delta, not bitwise native-force parity.
    private static func referenceArithmeticTension(_ law:LatexLaw,_ lambda:Double)->Double {
        guard lambda > 1 else { return 0 }
        let l2=modelMul(lambda,lambda),l6=modelMul(modelMul(l2,l2),l2)
        let max2=modelMul(law.lambdaMax,law.lambdaMax)
        let raw=modelDiv(modelSub(l2,1),modelSub(max2,1))
        let x=min(0.999,max(0,raw)),x2=modelMul(x,x),x4=modelMul(x2,x2)
        let material=modelAdd(law.c1,modelMul(law.c2,l2))
        let strain=modelSub(1,modelDiv(1,l6))
        let numerator=modelMul(modelMul(modelMul(2,law.t0),material),strain)
        return modelDiv(numerator,modelSub(1,x4))
    }

    private static func integrateBaseline(_ law:LatexLaw,_ a:Double,_ b:Double,
                                          useReferenceArithmetic:Bool = false) throws -> Double {
        if a == b { return 0 }
        func f(_ x:Double)->Double {
            useReferenceArithmetic ? referenceArithmeticTension(law,x) : law.tension(x)
        }
        func integrateSmooth(_ lo:Double,_ hi:Double)throws->Double {
            if lo == hi { return 0 }
            let m=(lo+hi)*0.5, fa=f(lo),fm=f(m),fb=f(hi)
            let whole=(hi-lo)*(fa+4*fm+fb)/6
            func refine(_ lo:Double,_ hi:Double,_ flo:Double,_ fmid:Double,_ fhi:Double,
                        _ estimate:Double,_ tolerance:Double,_ depth:Int)throws->Double {
            let mid=(lo+hi)*0.5,lm=(lo+mid)*0.5,rm=(mid+hi)*0.5
            let flm=f(lm),frm=f(rm)
            let left=(mid-lo)*(flo+4*flm+fmid)/6, right=(hi-mid)*(fmid+4*frm+fhi)/6
            let delta=left+right-estimate
            if abs(delta) <= 15*tolerance { return left+right+delta/15 }
            guard depth>0 else { throw TailCandidateError.invalid("baseline primitive quadrature did not converge") }
            return try refine(lo,mid,flo,flm,fmid,left,tolerance*0.5,depth-1)
                + refine(mid,hi,fmid,frm,fhi,right,tolerance*0.5,depth-1)
            }
            return try refine(lo,hi,fa,fm,fb,whole,1e-10*max(1,abs(whole)),32)
        }
        // The source law clamps its hardening coordinate at .999 before lambdaMax.
        // Split at that derivative kink so adaptive quadrature sees smooth intervals.
        let clampPoint=sqrt(1+0.999*(law.lambdaMax*law.lambdaMax-1))
        let result:Double
        if a < clampPoint && clampPoint < b {
            result=try integrateSmooth(a,clampPoint)+integrateSmooth(clampPoint,b)
        } else {
            result=try integrateSmooth(a,b)
        }
        guard result.isFinite else { throw TailCandidateError.nonfinite("baseline primitive") }
        return result
    }

    /// Outward enclosure of the source law at one stretch. Integer powers are
    /// expressed as repeated interval products and the hardening clamp is the
    /// same `.999` rule as the point law.
    private func sourceTensionEnclosure(over lambda:OutwardInterval)throws->OutwardInterval {
        guard lambda.valid,lambda.lo >= 0 else { throw TailCandidateError.invalid("interval stretch") }
        if lambda.hi <= 1 { return .point(0) }
        // LatexLaw returns exactly zero through lambda=1. Evaluate only the
        // active branch and hull it with zero when the input crosses that kink.
        let active=OutwardInterval(lo:max(1,lambda.lo),hi:lambda.hi)
        let l=active,one=OutwardInterval.one
        let l2=l.squared(),l6=l2*l2*l2
        let lm=OutwardInterval.point(law.lambdaMax)
        let x=((l2-one)/(lm.squared()-one)).clipped(0,0.999)
        let h4=x.squared().squared()
        let material=OutwardInterval.point(law.c1)+OutwardInterval.point(law.c2)*l2
        let strain=(one-one/l6).nonnegative()
        let hardening=one/(one-h4)
        let result=(OutwardInterval.point(2)*OutwardInterval.point(law.t0)*material*strain*hardening).nonnegative()
        guard result.valid else { throw TailCandidateError.nonfinite("source tension interval") }
        return result
    }

    private func saturationTensionEnclosure(over lambda:OutwardInterval)throws->OutwardInterval {
        guard lambda.valid,lambda.lo >= splice else { throw TailCandidateError.invalid("saturation interval stretch") }
        let delta=(lambda-OutwardInterval.point(splice)).nonnegative()
        let u=(delta/OutwardInterval.point(tailWidth)).nonnegative()
        let u3=u.squared()*u
        let fraction=(u3/(OutwardInterval.one+u3)).clipped(0,1)
        let result=(OutwardInterval.point(ts)+OutwardInterval.point(saturationAmplitude)*fraction).nonnegative()
        guard result.valid else { throw TailCandidateError.nonfinite("saturation tension interval") }
        return result
    }

    func evaluate(_ lambda:Double)throws->UnifiedResponse {
        guard lambda.isFinite,lambda >= 0,lambda <= evaluationCeiling else {
            throw TailCandidateError.outsideDomain("stretch outside profile domain")
        }
        if !enabled {
            let t=law.tension(lambda),k=law.tensionSlope(at:lambda)
            guard t.isFinite,k.isFinite else { throw TailCandidateError.nonfinite("default-off response") }
            let q=lambda > 1 ? Self.activeDerivatives(law,lambda).1 : 0
            return UnifiedResponse(profile:id,tension:t,tangent:k,curvature:q,tailActive:false)
        }
        if lambda <= splice {
            let t=kind == .rangePreservingSaturatingC2
                ? Self.referenceArithmeticTension(law,lambda) : law.tension(lambda)
            let derivatives=lambda > 1 ? Self.activeDerivatives(law,lambda) : (0.0,0.0)
            guard t.isFinite,derivatives.0.isFinite,derivatives.1.isFinite else {
                throw TailCandidateError.nonfinite("baseline profile")
            }
            return UnifiedResponse(profile:id,tension:t,tangent:derivatives.0,curvature:derivatives.1,tailActive:false)
        }
        let d=lambda-splice,z=rate*d
        let t:Double,k:Double,q:Double
        switch kind {
        case .exponentialC2:
            let e=exp(z);t=ts+ks/rate*expm1(z);k=ks*e;q=qs*e
        case .rationalCurvatureC2:
            let denom=1+z
            k=ks+qs*d/denom
            q=qs/(denom*denom)
            t=ts+ks*d+ks*(d-log1p(z)/rate)
        case .rangePreservingSaturatingC2:
            let y=Self.modelDiv(d,tailWidth),y2=Self.modelMul(y,y),y3=Self.modelMul(y2,y),denom=Self.modelAdd(1,y3)
            t=Self.modelAdd(ts,Self.modelDiv(Self.modelMul(saturationAmplitude,y3),denom))
            let denom2=Self.modelMul(denom,denom),denom3=Self.modelMul(denom2,denom)
            let k0=Self.modelMul(Self.modelMul(Self.modelDiv(saturationAmplitude,tailWidth),3),y2)
            k=Self.modelDiv(k0,denom2)
            let q0=Self.modelMul(Self.modelMul(Self.modelDiv(saturationAmplitude,Self.modelMul(tailWidth,tailWidth)),6),
                Self.modelMul(y,Self.modelSub(1,Self.modelMul(2,y3))))
            q=Self.modelDiv(q0,denom3)
        }
        guard t.isFinite,k.isFinite,q.isFinite,t > 0,k > 0,(kind == .rangePreservingSaturatingC2 || q > 0) else {
            throw TailCandidateError.nonfinite("continuation response")
        }
        return UnifiedResponse(profile:id,tension:t,tangent:k,curvature:q,tailActive:true)
    }

    /// Integral of the same profile tension, anchored at lambda=1; not joules.
    func primitive(_ lambda:Double)throws->Double {
        guard lambda.isFinite,lambda >= 0,lambda <= evaluationCeiling else {
            throw TailCandidateError.outsideDomain("primitive outside profile domain")
        }
        if lambda <= 1 { return 0 }
        if lambda <= splice {
            return try Self.integrateBaseline(law,1,lambda,useReferenceArithmetic:kind == .rangePreservingSaturatingC2)
        }
        let d=lambda-splice,z=rate*d
        let increment:Double
        switch kind {
        case .exponentialC2:
            increment=ts*d+ks/(rate*rate)*(expm1(z)-z)
        case .rationalCurvatureC2:
            let y=1+z
            let b=y*log1p(z)-y+1
            increment=ts*d+ks*d*d-ks/(rate*rate)*b
        case .rangePreservingSaturatingC2:
            let y=d/tailWidth
            let integralS:Double
            if y < 1e-3 {
                let y2=y*y,y4=y2*y2,y7=y4*y2*y,y10=y7*y2*y,y13=y10*y2*y
                integralS=y4/4-y7/7+y10/10-y13/13
            } else {
                let qy=y*y-y+1
                let primitiveInv = log1p(y)/3-log(qy)/6+atan((2*y-1)/sqrt(3))/sqrt(3)
                let primitiveAtZero = atan(-1/sqrt(3))/sqrt(3)
                integralS=y-(primitiveInv-primitiveAtZero)
            }
            increment=ts*d+saturationAmplitude*tailWidth*integralS
        }
        let result=baselinePrimitiveAtSplice+increment
        guard result.isFinite else { throw TailCandidateError.nonfinite("profile primitive") }
        return result
    }

    func edgeResponse(lambda:Double,target:Double,rest:Double,depth:Double)throws->UnifiedEdgeResponse {
        guard enabled else { throw TailCandidateError.invalid("profile default-off") }
        guard [lambda,target,rest,depth].allSatisfy({$0.isFinite}),rest > 0,depth > 0 else {
            throw TailCandidateError.invalid("edge response inputs")
        }
        let gain=2*depth*materialScale*thicknessScale
        guard gain.isFinite else { throw TailCandidateError.nonfinite("profile edge scale") }
        let a=try evaluate(lambda), b=try evaluate(target)
        let e0=try primitive(lambda),e1=try primitive(target)
        let f=gain*(a.tension-b.tension)
        let k=gain/rest*a.tangent
        let e=gain*rest*(e0-e1-b.tension*(lambda-target))
        guard [f,k,e].allSatisfy({$0.isFinite}) else { throw TailCandidateError.nonfinite("edge response") }
        return UnifiedEdgeResponse(profile:id,force:f,tangent:k,energy:e)
    }

    /// Full-range arithmetic enclosure for the enabled bounded profile. The
    /// other profiles retain endpoint padding as diagnostics. Neither path is
    /// independently admitted.
    func tensionInterval(_ r:TailRange)throws->TailIntervalResponse {
        guard r.lo >= 0,r.hi <= evaluationCeiling else { throw TailCandidateError.outsideDomain("interval outside profile") }
        let lo:Double,hi:Double,formulaEnclosed:Bool,method:String
        if enabled && kind == .rangePreservingSaturatingC2 {
            var pieces:[OutwardInterval]=[]
            if r.lo <= splice {
                pieces.append(try sourceTensionEnclosure(over:OutwardInterval(lo:r.lo,hi:min(r.hi,splice))))
            }
            if r.hi > splice {
                pieces.append(try saturationTensionEnclosure(over:OutwardInterval(lo:max(r.lo,splice),hi:r.hi)))
            }
            guard !pieces.isEmpty,pieces.allSatisfy({$0.valid}) else { throw TailCandidateError.nonfinite("profile interval") }
            lo=max(0,pieces.map(\.lo).min()!);hi=pieces.map(\.hi).max()!
            formulaEnclosed=true
            method="piecewise-range-evaluation-source-and-bounded-tail-outward-arithmetic-v2"
        } else {
            let a=try evaluate(r.lo).tension,b=try evaluate(r.hi).tension
            guard a.isFinite,b.isFinite,a <= b else { throw TailCandidateError.nonfinite("profile interval") }
            lo=max(0,a.nextDown);hi=b.nextUp;formulaEnclosed=false
            method="monotone-endpoint-nextDown-nextUp-diagnostic-v1"
        }
        return TailIntervalResponse(profile:id,tension:try TailRange(lo,hi),
            experimentalOutwardRounding:true,formulaEnclosedWithOutwardArithmetic:formulaEnclosed,
            enclosureMethod:method,independentlyCertified:false)
    }

    func stockDemand(_ input:UnifiedStockInput)throws->UnifiedStockEnvelope {
        guard enabled else { throw TailCandidateError.invalid("profile default-off") }
        let x=input.lambda
        let t=try tensionInterval(x)
        guard t.profile == id,
              input.materialScale.lo == materialScale,input.materialScale.hi == materialScale,
              input.thicknessScale.lo == thicknessScale,input.thicknessScale.hi == thicknessScale else {
            throw TailCandidateError.profileMismatch
        }
        let materialScale=OutwardInterval(lo:input.materialScale.lo,hi:input.materialScale.hi)
        let thicknessScale=OutwardInterval(lo:input.thicknessScale.lo,hi:input.thicknessScale.hi)
        let fill=OutwardInterval(lo:input.smoothFill.lo,hi:input.smoothFill.hi)
        let tension=OutwardInterval(lo:t.tension.lo,hi:t.tension.hi)
        let perimeter=OutwardInterval(lo:input.perimeter.lo,hi:input.perimeter.hi)
        let area=OutwardInterval(lo:input.area.lo,hi:input.area.hi)
        let pressurePart=(materialScale*thicknessScale*fill*tension*perimeter/area).nonnegative()
        let pressure=OutwardInterval(lo:input.ambient.lo,hi:input.ambient.hi)+pressurePart
        let required=(pressure*OutwardInterval(lo:input.volume.lo,hi:input.volume.hi)/OutwardInterval(lo:input.gasRT.lo,hi:input.gasRT.hi)).nonnegative()
        guard pressure.valid,pressure.lo > 0,required.valid,required.lo >= 0 else {
            throw TailCandidateError.nonfinite("stock interval")
        }
        return UnifiedStockEnvelope(profile:id,pressure:try TailRange(pressure.lo,pressure.hi),
            requiredMoles:try NonnegativeRange(required.lo,required.hi),
            formulaEnclosedWithOutwardArithmetic:t.formulaEnclosedWithOutwardArithmetic,
            enclosureMethod:t.enclosureMethod,certified:false)
    }
    /// Admission keeps the independent physical receipts and ceiling separate
    /// from the material domain; today's uncertified stock always refuses.
    func admitFinal(stretch:Double,receipts:CandidatePhysicalReceipts,
                    stock:UnifiedStockEnvelope)->CandidateAdmission {
        guard enabled else { return CandidateAdmission(admitted:false,refusal:"default-off") }
        guard stock.profile == id else { return CandidateAdmission(admitted:false,refusal:"stock-profile-mismatch") }
        guard stock.certified else { return CandidateAdmission(admitted:false,refusal:"interval-stock-not-independently-certified") }
        guard receipts.ownerAndRevisionMatch else { return CandidateAdmission(admitted:false,refusal:"owner-revision") }
        guard receipts.allEdgeGeometryFiniteAndPositive else { return CandidateAdmission(admitted:false,refusal:"geometry") }
        guard receipts.topologyAndCollisionPass else { return CandidateAdmission(admitted:false,refusal:"topology-collision") }
        guard receipts.contentMolesBefore.isFinite,receipts.contentMolesAfter.isFinite,
              receipts.contentMolesBefore == receipts.contentMolesAfter else {
            return CandidateAdmission(admitted:false,refusal:"content-not-conserved")
        }
        guard stretch.isFinite,receipts.independentGeometryCeiling.isFinite,
              receipts.independentGeometryCeiling > 0,stretch > 0,
              stretch <= evaluationCeiling,stretch <= receipts.independentGeometryCeiling else {
            return CandidateAdmission(admitted:false,refusal:"independent-geometry-or-profile-domain")
        }
        return CandidateAdmission(admitted:true,refusal:nil)
    }

}
