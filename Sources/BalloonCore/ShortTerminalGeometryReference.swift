import Foundation

/// Selected geometry-target successor only. Constitutive law, rests and stiffness are not inputs.
/// Filter the independent terminal pressure target before asking for its geometry.
struct ShortTerminalGeometryReference: Sendable {
    static let version = "short-terminal-own-pressure-geometry-edge-target-homothetic-max-v1"
    struct Point: Sendable, Equatable {
        let x: Double; let y: Double
        func interpolated(to b: Point, fraction t: Double) -> Point {
            Point(x:x*(1-t)+b.x*t,y:y*(1-t)+b.y*t)
        }
        func distance(to b: Point) -> Double { hypot(x-b.x,y-b.y) }
    }
    enum Failure: Error { case invalidReference, mismatchedAreaReference, outsideAuthoredGeometryDomain, invalidTarget }
    enum DemandCapStatus: Sendable { case withinImmutableEdgeCaps, exceedsImmutableEdgeCaps }
    static let maximumRelativeAreaResidual = 0x1p-32
    /// Geometric demand, never a physical-feasibility or owner-admission certificate.
    struct Goal: Sendable {
        let capStatus: DemandCapStatus
        let areaResidual: Double
        let areaResidualLimit: Double
        let referenceIdentity: String
        let coordinate: Double // Own authored base coordinate; 1 above MAX, with explicit scale below.
        let homotheticScale: Double
        let aboveAuthoredMaximum: Bool
        let violatingPhysicalEdgeCaps: [Int]
        let maximumHomotheticScaleWithinEdgeCaps: Double
        let positionsByVertex: [Int:Point]
        let lengthsByBoundaryEdge: [Int:Double]
        let requestedArea: Double
        let evaluatedArea: Double
    }
    let identity: String
    let pressureReference: ShortTerminalPressureReference
    let vertexIDs: [Int] // Six ordered vertices; first five pairs are actual membrane edges.
    let deflated: [Point]
    let normal: [Point]
    let maximum: [Point]
    let existingEdgeLengthCaps: [Int:Double]
    var shapeDomainMinimumArea: Double { pressureReference.deflated.area }

    static func area(_ q: [Point]) -> Double {
        var a=0.0
        for i in q.indices { let j=(i+1)%q.count; a += q[i].x*q[j].y-q[j].x*q[i].y }
        return a*0.5
    }
    init(identity: String, pressureReference: ShortTerminalPressureReference,
         vertexIDs: [Int], deflated: [Point], normal: [Point], maximum: [Point],
         existingEdgeLengthCaps: [Int:Double]) throws {
        guard !identity.isEmpty,vertexIDs.count==6,Set(vertexIDs).count==6,
              vertexIDs.allSatisfy({$0>=0}),[deflated,normal,maximum].allSatisfy({q in
                  q.count==6 && q.allSatisfy({$0.x.isFinite && $0.y.isFinite})
              }) else { throw Failure.invalidReference }
        guard Set(existingEdgeLengthCaps.keys)==Set(vertexIDs.prefix(5)),
              existingEdgeLengthCaps.values.allSatisfy({$0.isFinite && $0>0}) else { throw Failure.invalidReference }
        for frame in [deflated,normal,maximum] {
            for i in 0..<5 {
                let length=frame[i].distance(to:frame[i+1])
                guard length.isFinite,length>0,length<=existingEdgeLengthCaps[vertexIDs[i]]! else {
                    throw Failure.invalidReference
                }
            }
        }
        // Caller binds geometry SHA/topology/certificate and both identities before installation.
        guard Self.area(deflated)==pressureReference.deflated.area,
              Self.area(normal)==pressureReference.normal.area,
              Self.area(maximum)==pressureReference.maximum.area else { throw Failure.mismatchedAreaReference }
        for (a,b) in [(deflated,normal),(normal,maximum)] {
            let d=zip(a,b).map{Point(x:$1.x-$0.x,y:$1.y-$0.y)}
            let c2=Self.area(d),c1=Self.area(b)-Self.area(a)-c2
            guard c1.isFinite,c2.isFinite,c1>0,c1+2*c2>0 else { throw Failure.invalidReference }
        }
        self.identity=identity;self.pressureReference=pressureReference;self.vertexIDs=vertexIDs
        self.deflated=deflated;self.normal=normal;self.maximum=maximum
        self.existingEdgeLengthCaps=existingEdgeLengthCaps
    }

    /// Scalar evaluator; numerical residual is reported, not an interval certificate.
    /// Caller has already used its terminal deadband/smoothing/growth/squeeze/cap pipeline.
    func geometry(atFilteredTerminalArea requested: Double) throws -> Goal {
        guard requested.isFinite else { throw Failure.invalidTarget }
        // Below the authored deflated terminal the shape stays at that minimum
        // (e.g. while global softness approaches 0) rather than failing the world.
        let target = max(requested, shapeDomainMinimumArea)
        let q:[Point],s:Double,scale:Double
        if target>pressureReference.maximum.area {
            scale=(target/pressureReference.maximum.area).squareRoot()
            guard scale.isFinite else { throw Failure.invalidTarget }
            let center=Point(x:maximum.reduce(0){$0+$1.x}/6,y:maximum.reduce(0){$0+$1.y}/6)
            q=maximum.map{Point(x:center.x+($0.x-center.x)*scale,y:center.y+($0.y-center.y)*scale)}
            s=1
        } else {
        scale=1
        if target==pressureReference.deflated.area { q=deflated;s = -1 }
        else if target==pressureReference.normal.area { q=normal;s = 0 }
        else if target==pressureReference.maximum.area { q=maximum;s = 1 }
        else {
            let lowSegment=target<pressureReference.normal.area
            let a=lowSegment ? deflated:normal,b=lowSegment ? normal:maximum
            var lo=0.0,hi=1.0
            for _ in 0..<64 {
                let mid=lo+(hi-lo)*0.5
                if mid==lo || mid==hi { break }
                let sample=zip(a,b).map{$0.interpolated(to:$1,fraction:mid)}
                if Self.area(sample)<target { lo=mid } else { hi=mid }
            }
            let t=lo+(hi-lo)*0.5
            q=zip(a,b).map{$0.interpolated(to:$1,fraction:t)}
            s=(lowSegment ? -1.0:0.0)+t
        }
        }
        var positions:[Int:Point]=[:],lengths:[Int:Double]=[:]
        for i in 0..<6 { positions[vertexIDs[i]]=q[i] }
        // Exclude the closing body/nozzle partition chord: it is not a membrane edge.
        for i in 0..<5 { lengths[vertexIDs[i]]=q[i].distance(to:q[i+1]) }
        let evaluatedArea=Self.area(q)
        let residual=abs(evaluatedArea-target),limit=target*Self.maximumRelativeAreaResidual
        guard q.allSatisfy({$0.x.isFinite && $0.y.isFinite}),evaluatedArea.isFinite,
              residual.isFinite,limit.isFinite,residual<=limit,
              lengths.values.allSatisfy({$0.isFinite && $0>0}) else { throw Failure.invalidTarget }
        let capScale=(0..<5).map{existingEdgeLengthCaps[vertexIDs[$0]]!/maximum[$0].distance(to:maximum[$0+1])}.min()!
        let violations=vertexIDs.prefix(5).filter{lengths[$0]!>existingEdgeLengthCaps[$0]!}
        guard capScale.isFinite,capScale>0 else { throw Failure.invalidReference }
        return Goal(capStatus:violations.isEmpty ? .withinImmutableEdgeCaps:.exceedsImmutableEdgeCaps,
                    areaResidual:residual,areaResidualLimit:limit,
                    referenceIdentity:identity,coordinate:s,homotheticScale:scale,
                    aboveAuthoredMaximum:target>pressureReference.maximum.area,
                    violatingPhysicalEdgeCaps:Array(violations),maximumHomotheticScaleWithinEdgeCaps:capScale,
                    positionsByVertex:positions,
                    lengthsByBoundaryEdge:lengths,requestedArea:target,evaluatedArea:evaluatedArea)
    }
}
