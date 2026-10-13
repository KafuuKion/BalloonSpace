#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
import Foundation
import CryptoKit

/// Detached proposal construction only. No target, epoch, owner or material mutation.
/// All original admission and full-step guards remain the caller's responsibility.
enum DonutRuntimeCandidateGenerator {
    static let maximumOuterPasses = 12
    static let maximumQPPasses = 128
    static let maximumActiveRows = 64
    static let maximumRows = 10_000
    static let maximumWork = 2_000_000_000
    static let constructionRadius = 0.002

    struct Input {
        let scratch: [Vector2]
        let epoch: [Vector2]
        let entry: [Vector2]
        let ccdAnchor: [Vector2]
        let masses: [Double]
        let rests: [Double]
        let lambdaMax: Double
        let next: [Int]
        let bodyCycles: [[Int]]
        let nozzleCycles: [[Int]]
        let nozzleVertices: [Int]
        let bodyTarget: Double
        // Legacy API name: authenticated native target<=minimum*(1+1e-5),
        // independently of whether the live nonnegative gas stock is exactly zero.
        let eligibleEmptyFloor: Bool
        var eligibleSelectedTarget: Bool = false
        let correctionLimit: Double
    }
    struct Coefficient {let component:Int;let value:Double}
    struct Row {
        let dimension:Int
        let coefficients: [Coefficient]
        let rhs: Double
        let name: String
        let equality: Bool
        init(dimension:Int,coefficients:[Coefficient],rhs:Double,name:String,equality:Bool=false) {
            self.dimension=dimension;self.coefficients=coefficients;self.rhs=rhs;self.name=name;self.equality=equality
        }
    }
    struct QPSolution {
        let delta: [Vector2]?
        let reason: String
        let pivots: Int
        let work:[String:Int]
        let rankReleases:[[String:Any]]
    }
    struct Result {
        let status: String
        let candidate: [Vector2]?
        let work: [String: Int]
        let outerReceipts: [[String: Any]]
    }
}

extension DonutRuntimeCandidateGenerator {
    struct Failure: Error { let reason: String; init(_ reason:String){self.reason=reason} }
    private struct SparseRow { let coefficients:[Int:Double]; let rhs:Double; let name:String }
    private struct Pair: Hashable, Comparable {
        let a:Int,b:Int,c:Int,d:Int
        static func < (l:Self,r:Self)->Bool {
            if l.a != r.a {return l.a<r.a};if l.b != r.b{return l.b<r.b}
            if l.c != r.c{return l.c<r.c};return l.d<r.d
        }
    }
    final class Budget {
        private(set) var used=0
        private(set) var counters:[String:Int]=[:]
        func charge(_ label:String,_ value:Int) throws {
            guard value>=0,value<=maximumWork-used else {throw Failure("total_generator_work_budget_"+label)}
            used+=value;counters[label,default:0]+=value
        }
    }
    @inline(never) private static func add(_ a:Double,_ b:Double)->Double {a+b}
    @inline(never) private static func subtract(_ a:Double,_ b:Double)->Double {a-b}
    @inline(never) private static func multiply(_ a:Double,_ b:Double)->Double {a*b}
    @inline(never) private static func divide(_ a:Double,_ b:Double)->Double {a/b}
    private static func point(_ x:Double,_ y:Double)->Vector2 {Vector2(x:x,y:y)}
    private static func sub(_ a:Vector2,_ b:Vector2)->Vector2 {point(subtract(a.x,b.x),subtract(a.y,b.y))}
    private static func scaled(_ a:Vector2,_ s:Double)->Vector2 {point(multiply(a.x,s),multiply(a.y,s))}
    private static func dot(_ a:Vector2,_ b:Vector2)->Double {add(multiply(a.x,b.x),multiply(a.y,b.y))}
    private static func length(_ a:Vector2,_ b:Vector2)->Double {dot(sub(a,b),sub(a,b)).squareRoot()}
    private static func coordinate(_ v:Vector2,_ k:Int)->Double {k==0 ? v.x:v.y}
    private static func area(_ q:[Vector2],_ cycles:[[Int]])->Double {
        let origin=q[cycles[0][0]];var sum=0.0
        for c in cycles {for k in c.indices {
            let a=sub(q[c[k]],origin),b=sub(q[c[(k+1)%c.count]],origin)
            sum=add(sum,multiply(subtract(multiply(a.x,b.y),multiply(a.y,b.x)),0.5))
        }}
        return sum
    }
    private static func gradient(_ q:[Vector2],_ cycles:[[Int]])->[Vector2] {
        var g=Array(repeating:point(0,0),count:q.count)
        for c in cycles {for k in c.indices {
            let before=q[c[(k+c.count-1)%c.count]],after=q[c[(k+1)%c.count]]
            g[c[k]]=point(multiply(0.5,subtract(after.y,before.y)),-multiply(0.5,subtract(after.x,before.x)))
        }}
        return g
    }
    private static func halfULP(_ x:Double)->Double {multiply(0.5,max(subtract(x.nextUp,x),subtract(x,x.nextDown)))}
    private static func areaRoundoff(_ q:[Vector2],_ cycles:[[Int]])->Double {
        let origin=q[cycles[0][0]];var error=0.0,terms=0.0,count=0
        for c in cycles {
            let u=c.map{point(halfULP(q[$0].x),halfULP(q[$0].y))};count+=c.count
            for k in c.indices {
                let nx=(k+1)%c.count,pr=(k+c.count-1)%c.count,i=c[k],j=c[nx]
                let g=point(multiply(0.5,subtract(q[j].y,q[c[pr]].y)),multiply(0.5,subtract(q[c[pr]].x,q[j].x)))
                let linear=add(multiply(abs(g.x),u[k].x),multiply(abs(g.y),u[k].y))
                let quadratic=multiply(0.5,add(multiply(u[k].x,u[nx].y),multiply(u[k].y,u[nx].x)))
                error=add(error,add(linear,quadratic))
                let a=sub(q[i],origin),b=sub(q[j],origin)
                terms=add(terms,add(abs(multiply(a.x,b.y)),abs(multiply(a.y,b.x))))
            }
        }
        let operations=multiply(3,Double(count)),e=Double.ulpOfOne,gamma=divide(multiply(operations,e),subtract(1,multiply(operations,e)))
        return add(error,multiply(multiply(0.5,gamma),terms))
    }
    private static func lengthRoundoff(_ a:Vector2,_ b:Vector2)->Double {
        let ua=point(halfULP(a.x),halfULP(a.y)),ub=point(halfULP(b.x),halfULP(b.y)),e=Double.ulpOfOne
        let gamma=divide(multiply(5,e),subtract(1,multiply(5,e)))
        return add(add(dot(ua,ua).squareRoot(),dot(ub,ub).squareRoot()),multiply(gamma,length(a,b)))
    }
    private static func physicalCycles(_ next:[Int])throws->[[Int]] {
        var remaining=Set(next.indices),out:[[Int]]=[]
        while let start=remaining.min() {
            var i=start,c:[Int]=[]
            while remaining.contains(i) {c.append(i);remaining.remove(i);i=next[i]}
            guard i==start,c.count>=3 else {throw Failure("invalid_successor_graph")};out.append(c)
        }
        return out
    }
    private static func validateCycles(_ cycles:[[Int]],n:Int)throws {
        guard !cycles.isEmpty,cycles.count<=n/3,cycles.allSatisfy({$0.count>=3 && $0.count<=n}),cycles.reduce(0,{$0+$1.count})<=n else {throw Failure("invalid_cycles")}
        let ids=cycles.flatMap{$0}
        guard
              Set(ids).count==ids.count,ids.allSatisfy({$0>=0 && $0<n}) else {throw Failure("invalid_cycles")}
    }
    private static func append(_ rows:inout [SparseRow],_ coefficients:[Int:Double],_ rhs:Double,_ name:String)throws {
        let c=coefficients.filter{$0.value != 0}
        guard rhs.isFinite,c.values.allSatisfy({$0.isFinite}) else {throw Failure("nonfinite_row")}
        if c.isEmpty {if rhs>0 {throw Failure("fixed_coordinate_constraint_violated_"+name)};return}
        guard rows.count<maximumRows else {throw Failure("row_budget")}
        rows.append(SparseRow(coefficients:c,rhs:rhs,name:name))
    }
    private static func canonicalPairs(_ domains:[[[Int]]],budget:inout Budget)throws->[Pair] {
        let incidence=domains.reduce(0){s,cs in let n=cs.reduce(0){$0+$1.count};return s+n*(n-1)/2}
        var levels=0,power=1
        while power<max(1,incidence) {power*=2;levels+=1}
        try budget.charge("pair_enumeration_dedup_sort",128*incidence*(levels+1))
        var pairs:[Pair]=[]
        pairs.reserveCapacity(incidence)
        for cycles in domains {
            var edges:[(Int,Int,Int)]=[]
            for (ci,c) in cycles.enumerated(){for k in c.indices {edges.append((ci,c[k],c[(k+1)%c.count]))}}
            for i in edges.indices {
                let (ci,a,b)=edges[i]
                if i+1>=edges.count {continue}
                for j in (i+1)..<edges.count {
                    let (cj,c,d)=edges[j]
                    if ci==cj && (a==d || b==c) {continue}
                    let x=min(a,b),y=max(a,b),z=min(c,d),w=max(c,d)
                    pairs.append(x<z || (x==z && y<w) ? Pair(a:x,b:y,c:z,d:w):Pair(a:z,b:w,c:x,d:y))
                }
            }
        }
        // Bottom-up mergesort makes the precharged I*log2(I) bound explicit;
        // no hash-table collision assumption or input-dependent sort fallback.
        var buffer=pairs,width=1
        while width<pairs.count {
            var start=0
            while start<pairs.count {
                let middle=min(start+width,pairs.count),end=min(start+2*width,pairs.count)
                var i=start,j=middle,k=start
                while i<middle || j<end {
                    if j>=end || (i<middle && !(pairs[j]<pairs[i])) {buffer[k]=pairs[i];i+=1}
                    else {buffer[k]=pairs[j];j+=1}
                    k+=1
                }
                start=end
            }
            swap(&pairs,&buffer);width*=2
        }
        var unique:[Pair]=[]
        for p in pairs {if unique.last != p {unique.append(p)}}
        return unique
    }
    /// RN-even Float conversion bound over the entire closed construction box.
    /// Conversion overflow or a nonfinite neighboring Float refuses explicitly.
    static func representationRoundingBound(low:Double,high:Double)throws->Double {
        guard low.isFinite,high.isFinite,low<=high else{throw Failure("float_representation_interval")}
        let magnitude=max(abs(low),abs(high)),f=Float(magnitude)
        guard f.isFinite else{throw Failure("float_representation_overflow")}
        let upper=f.nextUp,lower:Float=f==0 ? 0:f.nextDown
        guard upper.isFinite,lower.isFinite else{throw Failure("float_representation_overflow")}
        let value=multiply(0.5,max(subtract(Double(upper),Double(f)),subtract(Double(f),Double(lower))))
        guard value.isFinite,value>=0 else{throw Failure("float_representation_bound")}
        return value
    }
    private static func representationExtraMargin(_ normal:Vector2,_ ea:[Int],_ eb:[Int],
        _ error:[Vector2],_ low:[Vector2],_ high:[Vector2])->Double {
        var quant=0.0,terms=0.0
        for edge in [ea,eb] {
            var maximum=0.0
            for i in edge {
                var value=0.0
                for k in 0..<2 {value=add(value,multiply(abs(coordinate(normal,k)),coordinate(error[i],k)))}
                maximum=max(maximum,value)
            }
            quant=add(quant,maximum)
        }
        for i in ea+eb {for k in 0..<2 {
            terms=add(terms,multiply(abs(coordinate(normal,k)),max(abs(coordinate(low[i],k)),abs(coordinate(high[i],k)))))
        }}
        // Construction allowance only, not a substitute for the final nonlinear
        // geometry, reconstruction, box, or native epoch/admission checks.
        let arithmetic=multiply(multiply(16,Double.ulpOfOne),terms)
        return add(add(quant,multiply(2,1e-12)),arithmetic)
    }
    private static func separationRows(_ input:Input,_ domains:[[[Int]]],_ support:[Int],budget:inout Budget)throws->[SparseRow] {
        let pairs=try canonicalPairs(domains,budget:&budget)
        try budget.charge("axis_traversal_upper_bound",1200*pairs.count)
        let idx=Dictionary(uniqueKeysWithValues:support.enumerated().map{($1,$0)})
        var low=input.scratch,high=input.scratch,rows:[SparseRow]=[]
        for i in support {low[i]=point(subtract(low[i].x,constructionRadius),subtract(low[i].y,constructionRadius));high[i]=point(add(high[i].x,constructionRadius),add(high[i].y,constructionRadius))}
        try budget.charge("representation_bounds",1024*input.scratch.count)
        var error:[Vector2]=[]
        for i in input.scratch.indices {
            error.append(point(try representationRoundingBound(low:low[i].x,high:high[i].x),
                               try representationRoundingBound(low:low[i].y,high:high[i].y)))
        }
        try budget.charge("representation_pair_bounds",512*pairs.count)
        func upper(_ i:Int,_ k:Int)->Double {add(add(coordinate(high[i],k),coordinate(error[i],k)),2e-12)}
        func lower(_ i:Int,_ k:Int)->Double {subtract(subtract(coordinate(low[i],k),coordinate(error[i],k)),2e-12)}
        for pair in pairs {
            let ea=[pair.a,pair.b],eb=[pair.c,pair.d]
            var disjoint=false
            for k in 0..<2 {
                if max(upper(ea[0],k),upper(ea[1],k))<min(lower(eb[0],k),lower(eb[1],k)) || max(upper(eb[0],k),upper(eb[1],k))<min(lower(ea[0],k),lower(ea[1],k)) {disjoint=true;break}
            }
            if disjoint {continue}
            var axes:[Vector2]=[]
            for e in [ea,eb] {let v=sub(input.epoch[e[1]],input.epoch[e[0]]);axes.append(point(-v.y,v.x))}
            for a in ea {for b in eb {axes.append(sub(input.epoch[a],input.epoch[b]))}}
            var best = -Double.infinity,normal=point(0,0)
            for raw in axes {
                let norm=dot(raw,raw).squareRoot();if norm==0 {continue}
                let axis=scaled(raw,divide(1,norm))
                for z in [axis,scaled(axis,-1)] {
                    let gap=subtract(min(dot(input.epoch[ea[0]],z),dot(input.epoch[ea[1]],z)),max(dot(input.epoch[eb[0]],z),dot(input.epoch[eb[1]],z)))
                    if gap>best {best=gap;normal=z}
                }
            }
            guard best.isFinite,best>0 else {throw Failure("missing_fixed_axis")}
            let margin=add(min(1e-7,multiply(best,0.1)),representationExtraMargin(normal,ea,eb,error,low,high))
            guard margin.isFinite,margin>0 else{throw Failure("float_representation_margin")}
            for a in ea {for b in eb {
                var c:[Int:Double]=[:]
                for (v,sign) in [(a,1.0),(b,-1.0)] {
                    if let index=idx[v] {for k in 0..<2 {let key=2*index+k;c[key]=add(c[key,default:0],multiply(sign,coordinate(normal,k)))}}
                }
                let rhs=subtract(margin,dot(sub(input.scratch[a],input.scratch[b]),normal))
                try append(&rows,c,rhs,"geometry_\(pair.a)_\(pair.b)_\(pair.c)_\(pair.d)_\(a)_\(b)")
            }}
        }
        return rows
    }
    private static func nonlinearRows(_ input:Input,_ current:[Vector2],_ support:[Int],_ caps:[Double])throws->[SparseRow] {
        let idx=Dictionary(uniqueKeysWithValues:support.enumerated().map{($1,$0)}),g=gradient(current,input.bodyCycles)
        let selectedTarget = !input.eligibleEmptyFloor && input.eligibleSelectedTarget
        var rows:[SparseRow]=[],rhs=subtract(input.bodyTarget,area(current,input.bodyCycles)),coeff:[Int:Double]=[:]
        if !selectedTarget {rhs=add(rhs,areaRoundoff(current,input.bodyCycles))}
        for i in current.indices {rhs=add(rhs,dot(g[i],sub(current[i],input.scratch[i])))}
        for (j,i) in support.enumerated(){coeff[2*j]=g[i].x;coeff[2*j+1]=g[i].y}
        if selectedTarget,!coeff.values.contains(where:{$0 != 0}) {throw Failure("degenerate_selected_target_equality")}
        try append(&rows,coeff,rhs,selectedTarget ? "body_selected_target_equality" : "body_native_floor_lower_bound")
        for (i,j) in input.next.enumerated() {
            let vector=sub(current[j],current[i]),norm=length(current[i],current[j])
            guard norm.isFinite,norm>0 else {throw Failure("invalid_edge_length")}
            let direction=scaled(vector,divide(1,norm));var row:[Int:Double]=[:]
            var r=subtract(norm,subtract(caps[i],lengthRoundoff(current[i],current[j])))
            for (v,sign) in [(i,1.0),(j,-1.0)] {
                let gg=scaled(direction,sign);r=add(r,dot(gg,sub(current[v],input.scratch[v])))
                if let index=idx[v] {for k in 0..<2 {let key=2*index+k;row[key]=add(row[key,default:0],coordinate(gg,k))}}
            }
            try append(&rows,row,r,"physical_source_cap_\(i)")
        }
        return rows
    }
#if BALLOON_DONUT_RUNTIME_ROW_PARITY
    static let rowParityEnabled=true
    private static func digest(_ rows:[SparseRow],dimension:Int)throws->(String,Int) {
        let byteCount=28+rows.reduce(0){$0+24+$1.name.utf8.count+16*$1.coefficients.count}
        guard byteCount<=2*1024*1024 else {throw Failure("parity_diagnostic_byte_budget")}
        var hash=SHA256()
        func bytes(_ x:UInt64)->Data {var value=x.bigEndian;return withUnsafeBytes(of:&value){Data($0)}}
        hash.update(data:Data("DRCG-ROWS-v1".utf8));hash.update(data:bytes(UInt64(dimension)));hash.update(data:bytes(UInt64(rows.count)))
        for row in rows {
            let name=Data(row.name.utf8);hash.update(data:bytes(UInt64(name.count)));hash.update(data:name)
            hash.update(data:bytes(row.rhs.bitPattern));hash.update(data:bytes(UInt64(row.coefficients.count)))
            for i in row.coefficients.keys.sorted(){hash.update(data:bytes(UInt64(i)));hash.update(data:bytes(row.coefficients[i]!.bitPattern))}
        }
        return (hash.finalize().map{String(format:"%02x",$0)}.joined(),byteCount)
    }
#else
    static let rowParityEnabled=false
#endif
    static func generate(_ input:Input,allDomainValid:([Vector2])->Bool,
                         solveQP:([Double],[Row],Budget)->QPSolution)->Result {
        var budget=Budget(),receipts:[[String:Any]]=[],counts:[String:Int]=[:]
        func finish(_ status:String,_ candidate:[Vector2]?=nil)->Result {
            var work=budget.counters
            work["maximum"]=maximumWork;work["used"]=budget.used;work["remaining"]=maximumWork-budget.used
            for (key,value) in counts {work[key]=value}
            return Result(status:status,candidate:candidate,work:work,outerReceipts:receipts)
        }
        do {
            let n=input.scratch.count
            guard n>=3,n<=512,input.next.count==n,input.masses.count==n,input.rests.count==n,
                  [input.epoch,input.entry,input.ccdAnchor].allSatisfy({$0.count==n}),
                  [input.scratch,input.epoch,input.entry,input.ccdAnchor].allSatisfy({$0.allSatisfy({$0.x.isFinite && $0.y.isFinite})}),
                  input.next.allSatisfy({$0>=0 && $0<n}),input.masses.allSatisfy({$0.isFinite && $0>0}),
                  input.rests.allSatisfy({$0.isFinite && $0>0}),input.lambdaMax.isFinite,input.lambdaMax>0,
                  input.bodyTarget.isFinite,input.bodyTarget>0,input.correctionLimit.isFinite,input.correctionLimit>0 else {throw Failure("invalid_live_input")}
            try validateCycles(input.bodyCycles,n:n);try validateCycles(input.nozzleCycles,n:n)
            guard input.nozzleVertices.count<=n else {throw Failure("invalid_nozzle_map")}
            let nozzle=Set(input.nozzleVertices),nozzleMembers=Set(input.nozzleCycles.flatMap{$0})
            guard nozzle.count==input.nozzleVertices.count,nozzle==nozzleMembers else {throw Failure("invalid_nozzle_map")}
            let physical=try physicalCycles(input.next),domains=[physical,input.bodyCycles,input.nozzleCycles]
            try budget.charge("initial_geometry",1024*n*n)
            if allDomainValid(input.scratch) {return finish("IDENTITY_ALREADY_VALID",input.scratch)}
            let selectedTarget = !input.eligibleEmptyFloor && input.eligibleSelectedTarget
            guard input.eligibleEmptyFloor || selectedTarget,physical.count==2,input.bodyCycles.count==2,input.nozzleCycles.count==1 else {throw Failure("outside_selected_target_scope")}
            try budget.charge("epoch_geometry",1024*n*n)
            guard allDomainValid(input.epoch) else {throw Failure("invalid_epoch_geometry")}
            let support=input.scratch.indices.filter{!nozzle.contains($0)},supportSet=Set(support),dimension=2*support.count
            guard !support.isEmpty,dimension<=1024 else {throw Failure("invalid_support")}
            let masses=support.map{input.masses[$0]},caps=input.rests.map{multiply(multiply(input.lambdaMax,$0),0.999)}
            guard caps.allSatisfy({$0.isFinite && $0>0}) else {throw Failure("invalid_source_cap")}
            var fixed=try separationRows(input,domains,support,budget:&budget)
            for c in 0..<dimension {
                try append(&fixed,[c:1],-constructionRadius,"lower_trust_\(c)")
                try append(&fixed,[c:-1],-constructionRadius,"upper_trust_\(c)")
            }
            let rowCount=fixed.count+1+input.next.enumerated().filter{supportSet.contains($0.offset)||supportSet.contains($0.element)}.count
            guard rowCount<=maximumRows else {throw Failure("row_budget")}
            var current=input.scratch
            for outer in 0..<maximumOuterPasses {
                // Charge sparse row storage/construction and the endpoint oracle
                // before allocation. This charge is permanent even on early refusal.
                // One body row can use dimension entries; every physical edge
                // uses at most four. Fixed rows are already sparse and bounded.
                let nnzUpper=fixed.reduce(0){$0+$1.coefficients.count}+dimension+4*input.next.enumerated().filter{supportSet.contains($0.offset)||supportSet.contains($0.element)}.count
                try budget.charge("outer_sparse_rows_and_geometry",16*nnzUpper+1024*n*n)
                let sparse=try nonlinearRows(input,current,support,caps)+fixed
                guard sparse.count==rowCount else {throw Failure("unexpected_row_cardinality")}
                #if BALLOON_DONUT_RUNTIME_ROW_PARITY
                let (signature,hashedBytes)=try digest(sparse,dimension:dimension)
#else
                let signature="DISABLED_FULL_STEP",hashedBytes=0
#endif
                let rows=sparse.enumerated().map{item->Row in
                    let r=item.element
                    return Row(dimension:dimension,coefficients:r.coefficients.keys.sorted().map{Coefficient(component:$0,value:r.coefficients[$0]!)},rhs:r.rhs,name:r.name,equality:selectedTarget && item.offset==0)
                }
                counts["outerPasses"]=outer+1;counts["maximumRows"]=max(counts["maximumRows",default:0],rows.count)
                counts["maximumNonzeroCoefficients"]=max(counts["maximumNonzeroCoefficients",default:0],rows.reduce(0){$0+$1.coefficients.count})
                let solution=solveQP(masses,rows,budget)
                counts["actualQPPasses",default:0]+=solution.pivots
                var receipt:[String:Any]=["outer":outer+1,"rows":rows.count,"dimension":dimension,"QPMaximumPasses":maximumQPPasses,"allocation":"per_pivot_permanent_precharge",
                    "orderedRowSHA256":signature,"rowParityDiagnosticEnabled":rowParityEnabled,"rowParityHashedBytes":hashedBytes,"QPReason":solution.reason,"QPpivots":solution.pivots,"QPWork":solution.work,"rankReleaseReceipts":solution.rankReleases,"generatorWorkUsed":budget.used]
                guard solution.pivots>=0,solution.pivots<=maximumQPPasses else {receipts.append(receipt);throw Failure("QP_budget_contract")}
                guard let delta=solution.delta,solution.reason=="solved",delta.count==support.count,
                      delta.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else {receipts.append(receipt);throw Failure("QP_"+solution.reason)}
                var candidate=input.scratch
                for (k,i) in support.enumerated(){candidate[i]=point(add(input.scratch[i].x,delta[k].x),add(input.scratch[i].y,delta[k].y))}
                guard candidate.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else {throw Failure("nonfinite_candidate")}
                let bodyArea=area(candidate,input.bodyCycles)
                var capPass=true,budgetPass=true,boxPass=true,maximumMove=0.0,maximumAnchorMove=0.0,capRatio=0.0
                for i in candidate.indices {
                    let capLength=length(candidate[i],candidate[input.next[i]])
                    capPass = capPass && capLength.isFinite && capLength<=caps[i];capRatio=max(capRatio,divide(capLength,caps[i]))
                    let entryMove=length(candidate[i],input.entry[i]),anchorMove=length(candidate[i],input.ccdAnchor[i])
                    maximumMove=max(maximumMove,entryMove);maximumAnchorMove=max(maximumAnchorMove,anchorMove)
                    budgetPass = budgetPass && entryMove<=input.correctionLimit && anchorMove<=input.correctionLimit
                    for k in 0..<2 {boxPass = boxPass && abs(subtract(coordinate(candidate[i],k),coordinate(input.scratch[i],k)))<=constructionRadius}
                }
                let geometryPass=allDomainValid(candidate)
                // This is a bounded construction convergence criterion only;
                // it does not replace any native area/material admission rule.
                let residual=subtract(bodyArea,input.bodyTarget)
                let residualBound=add(areaRoundoff(candidate,input.bodyCycles),halfULP(input.bodyTarget))
                let bodyConstructionSatisfied=selectedTarget ? abs(residual)<=residualBound : bodyArea>=input.bodyTarget
                receipt["bodyTargetConstructionMode"]=selectedTarget ? "selected_target_equality" : "native_floor_lower_bound"
                receipt["constructionBodyResidualBound"]=residualBound
                receipt["bodyConstructionSatisfied"]=bodyConstructionSatisfied
                receipt["DoubleBodyArea"]=bodyArea;receipt["unchangedBodyTargetBits"]=String(input.bodyTarget.bitPattern,radix:16)
                receipt["DoubleRelativeBodyResidual"]=divide(subtract(bodyArea,input.bodyTarget),input.bodyTarget)
                receipt["maximumCorrectionFromEntry"]=maximumMove;receipt["maximumCorrectionFromCCDAnchor"]=maximumAnchorMove
                receipt["maxSourceCapRatio"]=capRatio;receipt["geometryPass"]=geometryPass;receipt["strictSourceCapsPass"]=capPass
                receipt["bothActualCorrectionBudgetsPass"]=budgetPass;receipt["constructionBoxPass"]=boxPass
                receipts.append(receipt)
                guard geometryPass else {throw Failure("TOPOLOGY_CONSTRUCTION")}
                guard budgetPass,boxPass else {throw Failure("actual_or_construction_budget")}
                current=candidate
                if bodyArea.isFinite,residualBound.isFinite,bodyConstructionSatisfied,capPass {return finish("PROPOSED",candidate)}
            }
            throw Failure("OUTER_BUDGET")
        } catch let error as Failure {return finish("INCONCLUSIVE_"+error.reason)}
          catch {return finish("INCONCLUSIVE_unexpected_error")}
    }
}

#endif
