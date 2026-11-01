import Foundation

/// One pose-local material gradient and conservative block-row majorizer.
/// No body/owner references, caches, target construction or position commits.
struct FrozenMaterialResponse {
    enum Failure: Error { case invalidInput, nonfiniteResponse }
    private(set) var diagonal: [Double]
    private(set) var shapeDisplacement: [Vector2]
    private(set) var materialGradient: [Vector2]
    private(set) var curvatureGradient: [Vector2]

    init(masses: [Double], dt: Double) throws {
        guard dt.isFinite, dt > 0, !masses.isEmpty,
              masses.allSatisfy({ $0.isFinite && $0 > 0 }) else {throw Failure.invalidInput}
        diagonal=masses.map {$0/(dt*dt)}
        guard diagonal.allSatisfy({$0.isFinite && $0>0}) else {throw Failure.invalidInput}
        materialGradient=Array(repeating:.zero,count:masses.count)
        curvatureGradient=materialGradient
        shapeDisplacement=materialGradient
    }

    mutating func addShape(vertex i: Int, residual: Vector2, response: Double, inertia: Double) throws {
        guard response.isFinite, response >= 0, response < 1 else {throw Failure.invalidInput}
        let stiffness=inertia*response/(1-response)
        // The fitted contour owns bulk recovery. Its prescribed isolated
        // response must not be divided again by local curvature's row bound:
        // that bound stays positive even on a zero-residual long-wave mode.
        shapeDisplacement[i] -= residual*response
        diagonal[i] += stiffness
    }

    mutating func addEdge(i: Int, j: Int, normal: Vector2, residual: Double, stiffness: Double) {
        let g=normal*(stiffness*residual)
        materialGradient[i] -= g
        materialGradient[j] += g
        // ||C_i|| sum_j ||C_j|| = 2 for this scalar edge row.
        diagonal[i] += 2*stiffness
        diagonal[j] += 2*stiffness
    }

    mutating func addCurvature(i: Int, p: Int, q: Int, u: Double, v: Double,
                              stiffness: Double, positions: [Vector2]) {
        let px=Vector2(x:u-1,y:-v),qx=Vector2(x:-u,y:v)
        let py=Vector2(x:v,y:u-1),qy=Vector2(x:-v,y:-u)
        let rx=positions[i].x+px.dot(positions[p])+qx.dot(positions[q])
        let ry=positions[i].y+py.dot(positions[p])+qy.dot(positions[q])
        curvatureGradient[i] += Vector2(x:rx,y:ry)*stiffness
        curvatureGradient[p] += (px*rx+py*ry)*stiffness
        curvatureGradient[q] += (qx*rx+qy*ry)*stiffness
        // These two scalar rows form one vector similarity row. The blocks
        // are scaled rotations, so their spectral norms equal these lengths.
        let np=px.length,nq=qx.length,total=1+np+nq
        diagonal[i] += stiffness*total
        diagonal[p] += stiffness*np*total
        diagonal[q] += stiffness*nq*total
    }

    /// A merged sparse vector-similarity row. Rest-coordinate interpolation
    /// supplies fixed complex blocks; their exact transpose scatters the load.
    struct VectorTerm {
        let vertex:Int
        let real:Double
        let imaginary:Double
    }

    mutating func addVectorRow(terms:[VectorTerm],stiffness:Double,positions:[Vector2]) {
        var residual=Vector2.zero,total=0.0
        for term in terms {
            let p=positions[term.vertex]
            residual += Vector2(x:term.real*p.x-term.imaginary*p.y,
                                y:term.imaginary*p.x+term.real*p.y)
            total += hypot(term.real,term.imaginary)
        }
        for term in terms {
            curvatureGradient[term.vertex] += Vector2(
                x:term.real*residual.x+term.imaginary*residual.y,
                y:-term.imaginary*residual.x+term.real*residual.y)*stiffness
            diagonal[term.vertex] += stiffness*hypot(term.real,term.imaginary)*total
        }
    }

    func displacement(areaGradient: [Vector2], curvatureCap: Double) throws -> (total: [Vector2], curvature: [Vector2]) {
        guard areaGradient.count==diagonal.count,curvatureCap>=0,
              diagonal.allSatisfy({$0.isFinite && $0>0}) else {throw Failure.nonfiniteResponse}
        var curvature=curvatureGradient.indices.map {curvatureGradient[$0]*(-1/diagonal[$0])}
        var areaChange=0.0,areaCompliance=0.0
        for i in diagonal.indices {
            areaChange += areaGradient[i].dot(curvature[i])
            areaCompliance += areaGradient[i].dot(areaGradient[i])/diagonal[i]
        }
        guard areaChange.isFinite,areaCompliance.isFinite else {throw Failure.nonfiniteResponse}
        if areaCompliance>0 {
            let multiplier=areaChange/areaCompliance
            for i in diagonal.indices {curvature[i] -= areaGradient[i]*(multiplier/diagonal[i])}
        }
        var result=curvature
        for i in diagonal.indices {
            // Only curvature is area-neutral and subject to the existing
            // bending cap. Bulk recovery from shape and tension remains live.
            let length=curvature[i].length
            if curvatureCap.isFinite,length>curvatureCap {curvature[i] *= curvatureCap/length}
            result[i]=shapeDisplacement[i]+materialGradient[i]*(-1/diagonal[i])+curvature[i]
            guard result[i].x.isFinite,result[i].y.isFinite else {throw Failure.nonfiniteResponse}
        }
        return (result,curvature)
    }
}
