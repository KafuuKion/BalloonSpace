import Foundation
import BalloonCore

/// Fill an actual interpolation gap, not physical mesh refinement: a triangle
/// whose three samples lie on the material boundary otherwise has zero optical
/// depth everywhere. The inserted sample stays at its current material triangle
/// barycentre under deformation; original boundary samples/indices stay intact.
struct ReferenceInteriorSampling {
    static func refine(vertices: inout [BalloonMeshBuffers.Vertex], triangles: inout [[Int]],
                       asset: BalloonMeshAsset) -> Bool {
        let n=asset.vertexCount, reference=asset.keyframes.standard
        guard reference.count==n, vertices.count>=n,
              let peak=asset.interior.boundaryDistance.indices.dropFirst(n).max(by: {
                  asset.interior.boundaryDistance[$0] < asset.interior.boundaryDistance[$1]
              }), asset.interior.interiorPoints.indices.contains(peak-n) else { return false }
        var edges:[(Vector2,Vector2,Double)]=[]
        for loop in asset.loops {
            for k in 0..<loop.count {
                let a=reference[loop.start+k], b=reference[loop.start+(k+1)%loop.count], e=b-a
                edges.append((a,e,e.dot(e)))
            }
        }
        func distance(_ point:Vector2)->Double {
            var minimum=Double.infinity
            for (a,e,ee) in edges {
                let delta=point-a,t=ee>0 ? min(1,max(0,delta.dot(e)/ee)):0
                let residual=delta-e*t;minimum=min(minimum,residual.dot(residual))
            }
            return sqrt(max(0,minimum))
        }
        // Same reference-distance normalization used by the existing asset
        // Triangulator. Do not normalize each tiny triangle into a full balloon.
        let norm=distance(asset.interior.interiorPoints[peak-n])
        guard norm.isFinite,norm>0 else {return false}
        var result:[[Int]]=[];result.reserveCapacity(triangles.count);var changed=false
        for tri in triangles {
            guard tri.count==3,tri.allSatisfy({$0>=0 && $0<n && vertices[$0].boundaryDistance==0}) else {
                result.append(tri);continue
            }
            let a=tri[0],b=tri[1],c=tri[2]
            let materialPoint=(reference[a]+reference[b]+reference[c])*(1.0/3.0)
            let depth=Float(min(1,distance(materialPoint)/norm))
            guard depth.isFinite,depth>0 else {result.append(tri);continue}
            let va=vertices[a],vb=vertices[b],vc=vertices[c],index=vertices.count
            vertices.append(.init(position:(va.position+vb.position+vc.position)/3,
                uv:(va.uv+vb.uv+vc.uv)/3,lambda:(va.lambda+vb.lambda+vc.lambda)/3,
                boundaryDistance:depth,regionShape:(va.regionShape+vb.regionShape+vc.regionShape)/3,
                inPlaneNormal:(va.inPlaneNormal+vb.inPlaneNormal+vc.inPlaneNormal)/3))
            result += [[a,b,index],[b,c,index],[c,a,index]];changed=true
        }
        if changed {triangles=result};return changed
    }
}


extension ReferenceInteriorSampling {
    /// Current shared-wet closure comes from its accepted Core domain.
    /// Legacy callers without that observation retain their knot-to-knot path.
    /// w encodes nozzle material slot+1; zero disables clipping. The clipping
    /// applies only to nozzle water shading, not geometry or other chambers.
    static func liquidSeal(vertices:[SIMD2<Float>],asset:BalloonMeshAsset,effectiveIndices:[Int]? = nil)->SIMD4<Float> {
        if let indices=effectiveIndices {
            // Core outer loop is CCW. Its directed closing edge last -> first
            // has water-domain interior on the LEFT in physical world metres.
            guard let throat=asset.throats.firstIndex(where:{$0.isNozzle}),
                  indices.count==2,indices[0] != indices[1],indices.allSatisfy({vertices.indices.contains($0)}) else {return .zero}
            let a=vertices[indices[0]],b=vertices[indices[1]],edge=b-a
            let squared=edge.x*edge.x+edge.y*edge.y
            guard squared.isFinite,squared>0 else {return .zero}
            let normal=SIMD2(-edge.y,edge.x)/sqrt(squared)
            return SIMD4(normal.x,normal.y,-(normal.x*a.x+normal.y*a.y),Float(asset.chambers.count+throat+1))
        }
        guard let throat=asset.throats.firstIndex(where:{$0.isNozzle}),
              asset.nozzle.knot.count==2,
              asset.nozzle.vertices.allSatisfy({vertices.indices.contains($0)}),
              asset.nozzle.knot.allSatisfy({vertices.indices.contains($0)}) else {return .zero}
        let a=vertices[asset.nozzle.knot[0]],b=vertices[asset.nozzle.knot[1]],edge=b-a
        let squared=edge.x*edge.x+edge.y*edge.y
        guard squared.isFinite,squared>0 else {return .zero}
        let excluded=Set(asset.nozzle.knot+asset.nozzle.lips)
        let roots=asset.nozzle.vertices.filter{!excluded.contains($0)}
        guard !roots.isEmpty else {return .zero}
        let root=roots.reduce(SIMD2<Float>.zero){$0+vertices[$1]}/Float(roots.count)
        var normal=SIMD2(-edge.y,edge.x)/sqrt(squared)
        if (root.x-a.x)*normal.x+(root.y-a.y)*normal.y<0 {normal = -normal}
        return SIMD4(normal.x,normal.y,-(normal.x*a.x+normal.y*a.y),Float(asset.chambers.count+throat+1))
    }
}


extension ReferenceInteriorSampling {
    /// Exact local outlet removed by the accepted directed seal. The physical
    /// outer loop supplies the arc; never extend its closing chord globally.
    static func sharedWetOutlet(vertices: [SIMD2<Float>], asset: BalloonMeshAsset,
                                seal: [Int]) -> [SIMD2<Float>]? {
        guard let loop=asset.loops.first, loop.count>=3, seal.count==2,
              seal[0] != seal[1] else { return nil }
        var ids=Array(loop.start..<(loop.start+loop.count))
        guard ids.allSatisfy({vertices.indices.contains($0)}),
              seal.allSatisfy({ids.contains($0)}) else { return nil }
        let origin=vertices[ids[0]]
        var area: Float=0
        for k in ids.indices {
            let a=vertices[ids[k]]-origin,b=vertices[ids[(k+1)%ids.count]]-origin
            area += a.x*b.y-a.y*b.x
        }
        guard area.isFinite, area != 0 else { return nil }
        if area<0 { ids.reverse() }
        guard var index=ids.firstIndex(of:seal[0]) else { return nil }
        var arc=[seal[0]]
        while arc.last != seal[1] {
            index=(index+1)%ids.count;arc.append(ids[index])
            guard arc.count<=ids.count else { return nil }
        }
        let omitted=Set(arc.dropFirst().dropLast())
        guard Set(asset.nozzle.lips).isSubset(of:omitted),
              omitted.isSubset(of:Set(asset.nozzle.vertices)) else { return nil }
        return arc.map { vertices[$0] }
    }
}
