#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
import Foundation

/// Generator-only sparse restoration QP with at most one protected signed equality.
/// The original dense owner solver is untouched. Missing coefficients mean exact
/// +zero; nonzero contributions retain ascending component/active-row order.
enum DonutRuntimeSparseQP {
    typealias Row = DonutRuntimeCandidateGenerator.Row
    typealias Coefficient = DonutRuntimeCandidateGenerator.Coefficient
    typealias Budget = DonutRuntimeCandidateGenerator.Budget
    typealias Result = DonutRuntimeCandidateGenerator.QPSolution
    typealias Interval = SoftBalloon.RestorationInterval
    struct Failure: Error {let reason:String;init(_ s:String){reason=s}}
    private struct Normalized {let coefficients:[Coefficient];let rhs:Double;let name:String}
    private final class Counts {
        var values:[String:Int]=[:]
        func add(_ key:String,_ amount:Int=1){values[key,default:0]+=amount}
    }
    @inline(never) private static func add(_ a:Double,_ b:Double)->Double {a+b}
    @inline(never) private static func sub(_ a:Double,_ b:Double)->Double {a-b}
    @inline(never) private static func mul(_ a:Double,_ b:Double)->Double {a*b}
    @inline(never) private static func div(_ a:Double,_ b:Double)->Double {a/b}
    private static func finite(_ x:Double)throws->Double {guard x.isFinite else{throw Failure("nonfinite_arithmetic")};return x}
    private static func dot(_ a:[Double],_ b:[Double],count:Int,c:Counts)throws->Double {
        var sum=0.0
        for i in 0..<count {sum=try finite(add(sum,mul(a[i],b[i])));c.add("ordinaryDotTerms")}
        return sum
    }
    private static func sparseDot(_ a:[Coefficient],_ z:[Double],c:Counts)throws->Double {
        var sum=0.0
        for x in a {sum=try finite(add(sum,mul(x.value,z[x.component])));c.add("sparseDotTerms")}
        return sum
    }
    private static func intervalDot(_ a:[Interval],_ b:[Interval],count:Int,c:Counts)throws->Interval {
        var sum=Interval.zero
        for i in 0..<count {sum=try sum+a[i]*b[i];c.add("intervalFactorDotTerms")}
        return sum
    }
    private static func gram(_ a:[Coefficient],_ b:[Coefficient],c:Counts)throws->(Double,Interval) {
        var i=0,j=0,sum=0.0,enclosure=Interval.zero
        while i<a.count && j<b.count {
            c.add("sparseGramMergeComparisons")
            if a[i].component<b[j].component {i+=1}
            else if a[i].component>b[j].component {j+=1}
            else {
                sum=try finite(add(sum,mul(a[i].value,b[j].value)))
                enclosure=try enclosure+Interval(a[i].value)*Interval(b[j].value)
                c.add("sparseGramProducts");i+=1;j+=1
            }
        }
        return (sum,enclosure)
    }
    private static func residual(_ row:Normalized,_ z:[Double],_ support:[Double],_ gamma:Double,c:Counts)throws->(Double,Double) {
        let value=try finite(sub(sparseDot(row.coefficients,z,c:c),row.rhs));var scale=0.0
        for x in row.coefficients {
            let reconstruction=add(abs(z[x.component]),support[x.component])
            scale=try finite(add(scale,finite(mul(abs(x.value),reconstruction))));c.add("residualScaleTerms")
        }
        scale=try finite(add(scale,abs(row.rhs)))
        return (value,try finite(mul(gamma,scale)))
    }
    private static func schur(_ B:[Normalized],dimension:Int,c:Counts)throws->([Double],[Double],[Double]) {
        let k=B.count
        guard k>0,k<=64 else {throw Failure("active_row_budget")}
        c.add("schurCalls");c.values["maximumActiveRows"]=max(c.values["maximumActiveRows",default:0],k)
        var G=Array(repeating:Array(repeating:0.0,count:k),count:k)
        var E=Array(repeating:Array(repeating:Interval.zero,count:k),count:k)
        var L=E,factor=G
        for i in 0..<k {for j in 0..<k {let pair=try gram(B[i].coefficients,B[j].coefficients,c:c);G[i][j]=pair.0;E[i][j]=pair.1}}
        for j in 0..<k {
            let pivot=try E[j][j]-intervalDot(L[j],L[j],count:j,c:c)
            guard pivot.lo>0 else {throw Failure("rank_unresolved")}
            L[j][j]=try pivot.squareRoot()
            if j+1<k {for i in (j+1)..<k {L[i][j]=try (E[i][j]-intervalDot(L[i],L[j],count:j,c:c))/L[j][j]}}
        }
        for j in 0..<k {
            let pivot=try sub(G[j][j],dot(factor[j],factor[j],count:j,c:c))
            guard pivot.isFinite,pivot>0 else {throw Failure("computed_pivot_invalid")}
            factor[j][j]=pivot.squareRoot()
            if j+1<k {for i in (j+1)..<k {factor[i][j]=try finite(div(sub(G[i][j],dot(factor[i],factor[j],count:j,c:c)),factor[j][j]))}}
        }
        var y=Array(repeating:0.0,count:k),mu=y
        for i in 0..<k {y[i]=try finite(div(sub(B[i].rhs,dot(factor[i],y,count:i,c:c)),factor[i][i]))}
        for i in stride(from:k-1,through:0,by:-1) {
            var sum=0.0
            if i+1<k {for j in (i+1)..<k {sum=try finite(add(sum,mul(factor[j][i],mu[j])));c.add("ordinaryDotTerms")}}
            mu[i]=try finite(div(sub(y[i],sum),factor[i][i]))
        }
        var z=Array(repeating:0.0,count:dimension),support=z
        // For each coordinate, additions still occur in original active-row order.
        for j in 0..<k {for x in B[j].coefficients {
            let product=try finite(mul(x.value,mu[j]))
            z[x.component]=try finite(add(z[x.component],product))
            support[x.component]=try finite(add(support[x.component],abs(product)));c.add("reconstructionTerms")
        }}
        let gamma=try SoftBalloon.restorationGamma(dimension:dimension,activeCount:k)
        for row in B {let r=try residual(row,z,support,gamma,c:c);guard abs(r.0)<=r.1 else {throw Failure("backward_residual_unresolved")}}
        return (z,mu,support)
    }
    /// Exact signed-unit structural insertion, same policy as the existing owner.
    /// Ambiguous gap/ratio means append then ordinary factor/refuse; no row deleted.
    private static func isolatedInsertion(_ B:[Normalized],active:[Int],incoming:Int,c:Counts)throws->Int? {
        var block:[(index:Int,row:Int,alpha:Double)]=[]
        for x in B[incoming].coefficients {
            let owners=active.indices.filter{k in B[active[k]].coefficients.contains{$0.component==x.component}}
            guard owners.count==1 else{return nil};let k=owners[0],row=active[k]
            guard B[row].coefficients.count==1 else{return nil}
            let sign=B[row].coefficients[0].value
            guard (sign==1 || sign == -1),B[row].rhs>=0 else{return nil}
            block.append((k,row,sign==1 ? x.value : -x.value))
        }
        var sum=Interval.zero
        for x in block {sum=try sum+Interval(x.alpha)*Interval(B[x.row].rhs)}
        let gap=try Interval(B[incoming].rhs)-sum
        guard gap.lo>0 else{return nil}
        let blockers=block.filter{$0.alpha>0}
        guard !blockers.isEmpty else{throw Failure("dependent_inequality_infeasible")}
        let zeros=blockers.filter{B[$0.row].rhs==0};var chosen=blockers[0]
        if let first=zeros.min(by:{$0.row<$1.row}) {chosen=first}
        else {for x in blockers.dropFirst(){let a=div(B[x.row].rhs,x.alpha),b=div(B[chosen.row].rhs,chosen.alpha);if a<b || (a==b && x.row<chosen.row){chosen=x}}}
        let numerator=B[chosen.row].rhs
        let ratio:Interval
        if numerator==0 {ratio=Interval.zero}
        else {ratio=try Interval(numerator)/Interval(chosen.alpha)}
        for other in blockers where other.row != chosen.row {
            let rhs=B[other.row].rhs
            if (numerator==0 && rhs==0) || (numerator==rhs && chosen.alpha==other.alpha) {guard chosen.row<other.row else{return nil}}
            else if numerator==0 {guard rhs>0 else{return nil}}
            else {let bound=try Interval(rhs)/Interval(other.alpha);guard ratio.hi<bound.lo else{return nil}}
        }
        c.add("isolatedDependentReleases");return chosen.index
    }
    static func solve(masses:[Double],rows:[Row],budget:Budget)->Result {
        let counts=Counts();var active:[Int]=[],passes=0,releases:[[String:Any]]=[]
        var refiner:BoundedDyadic.Context?=nil
        func result(_ delta:[Vector2]?,_ reason:String)->Result {Result(delta:delta,reason:reason,pivots:passes,work:counts.values,rankReleases:releases)}
        do {
            guard SoftBalloon.restorationFloatingPointSupported(),!masses.isEmpty,masses.count<=512,rows.count<=10_000,
                  masses.allSatisfy({$0.isFinite && $0>0}) else {throw Failure("invalid_input")}
            let dimension=2*masses.count
            try budget.charge("QP_normalization_headers",16*rows.count+16*dimension)
            var nnz=0,protectedRow:Int?=nil
            for (index,row) in rows.enumerated() {
                if row.equality {guard protectedRow==nil else{throw Failure("multiple_equalities_unsupported")};protectedRow=index}
                guard row.dimension==dimension,row.rhs.isFinite,!row.coefficients.isEmpty,row.coefficients.count<=dimension else{throw Failure("invalid_row")}
                nnz+=row.coefficients.count
            }
            try budget.charge("QP_normalization_terms",16*nnz)
            for row in rows {
                var previous = -1
                for x in row.coefficients {guard x.component>previous,x.component<dimension,x.value.isFinite,x.value != 0 else{throw Failure("invalid_sparse_row")};previous=x.component}
            }
            var root:[Double]=[]
            for mass in masses {let value=mass.squareRoot();root.append(value);root.append(value)}
            var B:[Normalized]=[]
            for row in rows {
                var raw:[Coefficient]=[],squared=0.0
                for x in row.coefficients {
                    let value=try finite(div(x.value,root[x.component]));raw.append(Coefficient(component:x.component,value:value))
                    squared=try finite(add(squared,mul(value,value)));counts.add("normalizationTerms")
                }
                let norm=squared.squareRoot();guard norm.isFinite,norm>0 else{throw Failure("degenerate_row")}
                let scaled=try raw.map{x in Coefficient(component:x.component,value:try finite(div(x.value,norm)))}
                // Do not reinterpret a computed nonzero-support underflow as
                // structural zero; unsupported arithmetic refuses explicitly.
                guard scaled.allSatisfy({$0.value != 0}) else {throw Failure("normalization_support_underflow")}
                B.append(Normalized(coefficients:scaled,rhs:try finite(div(row.rhs,norm)),name:row.name))
            }
            counts.values["protectedEqualityRows"]=protectedRow == nil ? 0 : 1
            if let equality=protectedRow {active=[equality]}
            for _ in 0..<128 {
                let k=active.count,A=active.reduce(0){$0+B[$1].coefficients.count}
                guard k<=64 else{throw Failure("active_row_budget")}
                try budget.charge("QP_pivot_\(k)",32*nnz+64*k*A+64*k*k*k+64*A+32*rows.count+128*dimension)
                passes+=1;var z=Array(repeating:0.0,count:dimension),support=z,mu:[Double]=[]
                if !active.isEmpty {
                    do {let solved=try schur(active.map{B[$0]},dimension:dimension,c:counts);z=solved.0;mu=solved.1;support=solved.2}
                    catch let error as Failure {
                        guard error.reason=="rank_unresolved" else{throw error}
                        if refiner==nil {
                            // Full selected Context profile, reserved once for this QP.
                            // Ordinary25M stays unchanged; the explicit wide candidate
                            // profile controls both reservation and cap. No refunds.
                            if dimension>512 {
                                try budget.charge("refiner_context_reservation",BoundedDyadic.streamedGeneratorLimbBudget + 600_000)
                                refiner=try BoundedDyadic.Context.forStreamedGenerator()
                            } else {
                                try budget.charge("refiner_context_reservation",25_600_000)
                                refiner=try BoundedDyadic.Context()
                            }
                        }
                        try budget.charge("refiner_dense_active_materialization",16*k*dimension)
                        let dense=active.map{i->[Double] in var row=Array(repeating:0.0,count:dimension);for x in B[i].coefficients{row[x.component]=x.value};return row}
                        let report:RefinedNegativeDual.Report
                        if dimension>512 {
                            counts.add("streamedRefinerCalls")
                            report=DonutRuntimeStreamedNegativeDual.certify(B:dense,d:active.map{B[$0].rhs},context:refiner!)
                        } else {
                            report=RefinedNegativeDual.certify(B:dense,d:active.map{B[$0].rhs},context:refiner!)
                        }
                        counts.values["refinerLimbSteps"]=report.counters.limbSteps
                        counts.values["refinerIntervalOperations"]=report.counters.intervalOperations
                        counts.values["refinerAttempts"]=report.counters.attempts
                        guard let proof=report.certificate,proof.activeIndex>=0,proof.activeIndex<k,
                              proof.multiplierBounds.count==k,proof.unitRows.count+proof.remainingRows.count==k,
                              !proof.remainingRows.isEmpty,proof.reducedPivotBounds.count==proof.remainingRows.count,
                              proof.multiplierBounds.allSatisfy({$0.lower.isFinite && $0.upper.isFinite && $0.lower<=$0.upper}),
                              proof.reducedPivotBounds.allSatisfy({$0.lower.isFinite && $0.upper.isFinite && $0.lower>0 && $0.lower<=$0.upper}),
                              proof.multiplierBounds[proof.activeIndex].upper<0,
                              proof.multiplierBounds.indices.allSatisfy({$0==proof.activeIndex || proof.multiplierBounds[proof.activeIndex].upper<proof.multiplierBounds[$0].lower}) else {
                            throw Failure("rank_unresolved_"+(report.kernelRefusal?.rawValue ?? report.refusal?.rawValue ?? "certificate_missing"))
                        }
                        let index=proof.activeIndex,row=active[index],bounds=proof.multiplierBounds[index]
                        guard protectedRow != row else{throw Failure("protected_equality_refiner_winner")}
                        counts.add("certifiedNegativeReleases")
                        if releases.count<4 {releases.append(["pass":passes,"row":row,"name":B[row].name,"precision":proof.precision,
                            "lower":bounds.lower,"upper":bounds.upper,"limbSteps":report.counters.limbSteps,"intervalOperations":report.counters.intervalOperations])}
                        active.remove(at:index);continue
                    }
                    var minimum:Int?=nil
                    for i in mu.indices where protectedRow != active[i] {
                        if minimum==nil || mu[i]<mu[minimum!] {minimum=i}
                    }
                    if let index=minimum,mu[index]<0 {active.remove(at:index);counts.add("ordinaryNegativeReleases");continue}
                }
                guard support.allSatisfy({$0.isFinite && $0>=0}),z.allSatisfy({$0.isFinite}) else{throw Failure("invalid_reconstruction")}
                let gamma=try SoftBalloon.restorationGamma(dimension:dimension,activeCount:active.count)
                let activeSet=Set(active);var worst:Int?,worstScore=0.0,worstValue=0.0,worstAllowance=0.0
                // Every original row is checked, including active rows; no screened
                // or duplicate row is removed from the source residual policy.
                for i in B.indices {
                    let r=try residual(B[i],z,support,gamma,c:counts);counts.add("fullListResidualRows")
                    if protectedRow==i,abs(r.0)>r.1 {throw Failure("equality_backward_residual") }
                    if !activeSet.contains(i) {
                        let score=try finite(add(r.0,r.1))
                        if worst==nil || score<worstScore {worst=i;worstScore=score;worstValue=r.0;worstAllowance=r.1}
                    }
                }
                if worst==nil || worstValue >= -worstAllowance {
                    var delta:[Vector2]=[]
                    for i in masses.indices {delta.append(Vector2(x:try finite(div(z[2*i],root[2*i])),y:try finite(div(z[2*i+1],root[2*i+1]))))}
                    return result(delta,"solved")
                }
                let incoming=worst!
                if let index=try isolatedInsertion(B,active:active,incoming:incoming,c:counts){
                    guard protectedRow != active[index] else{throw Failure("protected_equality_dependency")}
                    active.remove(at:index)
                }
                guard active.count<64 else{throw Failure("active_row_budget")}
                active.append(incoming)
            }
            throw Failure("qp_budget_128")
        } catch let error as Failure {return result(nil,error.reason)}
          catch let error as DonutRuntimeCandidateGenerator.Failure {return result(nil,error.reason)}
          catch let error as SoftBalloon.RestorationNumericalError {return result(nil,error.reason)}
          catch {return result(nil,"generator_budget_or_numerical_refusal_\(error)")}
    }
}

#endif
