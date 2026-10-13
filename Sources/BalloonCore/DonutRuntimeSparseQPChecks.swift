#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
import Foundation

/// Focused native pre-campaign checks; no owner construction or simulation step.
/// The campaign harness must fail closed if these report any failed check.
enum DonutRuntimeSparseQPChecks {
    static func run()->[String:Any] {
        typealias Generator=DonutRuntimeCandidateGenerator
        var passed:[String]=[],failed:[String]=[]
        func check(_ name:String,_ value:Bool){if value{passed.append(name)}else{failed.append(name)}}
        func row(_ values:[Double],_ rhs:Double,_ name:String)->Generator.Row {
            Generator.Row(dimension:values.count,coefficients:values.enumerated().filter{$0.element != 0}.map{Generator.Coefficient(component:$0.offset,value:$0.element)},rhs:rhs,name:name)
        }
        func sameBits(_ a:[Vector2]?,_ b:[Vector2]?)->Bool {
            guard let a,let b,a.count==b.count else{return a==nil && b==nil}
            return zip(a,b).allSatisfy{pair in pair.0.x.bitPattern==pair.1.x.bitPattern && pair.0.y.bitPattern==pair.1.y.bitPattern}
        }
        let cases:[([Double],[Generator.Row])]=[
            ([1],[]),
            ([1,4],[row([1,0,1,0],1,"weighted_sum")]),
            ([1],[row([1,0],1,"x"),row([0,1],2,"y")]),
            ([1,2],[row([1,0,-1,0],0.1,"separation"),row([0,1,0,-1],0.2,"separation_y"),row([1,1,1,1],0.5,"coupled")]),
            ([1],[row([1,0],1,"lower"),row([-1,0],0,"upper_conflict")])
        ]
        for (index,test) in cases.enumerated() {
            let budget=Generator.Budget()
            let sparse=DonutRuntimeSparseQP.solve(masses:test.0,rows:test.1,budget:budget)
            let denseRows=test.1.map{r->SoftBalloon.RestorationRow in
                var values=Array(repeating:Vector2.zero,count:test.0.count)
                for c in r.coefficients {
                    let i=c.component/2
                    values[i]=c.component%2==0 ? Vector2(x:c.value,y:values[i].y):Vector2(x:values[i].x,y:c.value)
                }
                return SoftBalloon.RestorationRow(coefficients:values,rhs:r.rhs,name:r.name)
            }
            let dense=SoftBalloon.solveRestorationQP(masses:test.0,rows:denseRows)
            check("dense_sparse_delta_bits_\(index)",sameBits(sparse.delta,dense.delta))
            check("dense_sparse_pivots_\(index)",sparse.pivots==dense.pivots)
            check("finite_work_\(index)",budget.used<=Generator.maximumWork)
        }
        let exhausted=Generator.Budget()
        do {try exhausted.charge("fixture_exhaustion",Generator.maximumWork)}catch{failed.append("exhaustion_setup")}
        let stopped=DonutRuntimeSparseQP.solve(masses:[1],rows:[row([1,0],1,"limit")],budget:exhausted)
        check("budget_refusal_before_first_pivot",stopped.delta==nil && stopped.pivots==0)
        check("budget_has_no_refunds",exhausted.used==Generator.maximumWork)
        let invalid=Generator.Row(dimension:2,coefficients:[Generator.Coefficient(component:2,value:1)],rhs:1,name:"invalid_component")
        check("invalid_sparse_component",DonutRuntimeSparseQP.solve(masses:[1],rows:[invalid],budget:Generator.Budget()).delta==nil)
        let underflow=row([Double.leastNonzeroMagnitude,0,1,0],1,"unsupported_normalization_underflow")
        let uf=DonutRuntimeSparseQP.solve(masses:[Double.greatestFiniteMagnitude,1],rows:[underflow],budget:Generator.Budget())
        check("computed_support_underflow_refuses",uf.delta==nil && uf.reason=="normalization_support_underflow")
        func equality(_ values:[Double],_ rhs:Double,_ name:String)->Generator.Row {
            let r=row(values,rhs,name)
            return Generator.Row(dimension:r.dimension,coefficients:r.coefficients,rhs:r.rhs,name:r.name,equality:true)
        }
        let negative=DonutRuntimeSparseQP.solve(masses:[1],rows:[equality([1,0],-1,"signed_equality")],budget:Generator.Budget())
        check("signed_equality_negative_dual_retained",negative.reason=="solved" && negative.delta?[0].x == -1)
        check("one_permanent_equality_reported",negative.work["protectedEqualityRows"]==1)
        check("signed_equality_single_pivot",negative.pivots==1)
        let weighted=DonutRuntimeSparseQP.solve(masses:[1,4],rows:[equality([1,0,1,0],-1,"weighted_equality")],budget:Generator.Budget())
        check("weighted_equality_sum",weighted.delta.map{abs($0[0].x+$0[1].x+1)<1e-14} ?? false)
        check("weighted_equality_mass_metric",weighted.delta.map{abs($0[0].x-4*$0[1].x)<1e-14} ?? false)
        let mixed=DonutRuntimeSparseQP.solve(masses:[1],rows:[equality([1,1],1,"sum_equality"),row([1,0],2,"lower_x")],budget:Generator.Budget())
        check("equality_with_inequality",mixed.delta.map{abs($0[0].x-2)<1e-14 && abs($0[0].y+1)<1e-14} ?? false)
        let zero=DonutRuntimeSparseQP.solve(masses:[1],rows:[equality([1,1],0,"zero_sum")],budget:Generator.Budget())
        check("zero_rhs_equality_retained",zero.reason=="solved" && zero.pivots==1 && zero.work["maximumActiveRows"]==1)
        let conflict=DonutRuntimeSparseQP.solve(masses:[1],rows:[equality([1,0],0,"fixed_x"),row([1,0],1,"conflicting_lower")],budget:Generator.Budget())
        check("contradictory_inequality_cannot_release_equality",conflict.delta==nil)
        let multiple=DonutRuntimeSparseQP.solve(masses:[1],rows:[equality([1,0],0,"x"),equality([0,1],0,"y")],budget:Generator.Budget())
        check("multiple_equalities_fail_closed",multiple.delta==nil && multiple.reason=="multiple_equalities_unsupported")
        let wide=Generator.Row(dimension:558,coefficients:[Generator.Coefficient(component:556,value:1)],rhs:-1,name:"wide_equality",equality:true)
        let wideResult=DonutRuntimeSparseQP.solve(masses:Array(repeating:1.0,count:279),rows:[wide],budget:Generator.Budget())
        check("558_dimension_ordinary_equality",wideResult.reason=="solved" && wideResult.delta?[278].x == -1)
        let equalityExhausted=Generator.Budget()
        do {try equalityExhausted.charge("fixture_exhaustion",Generator.maximumWork)}catch{failed.append("equality_exhaustion_setup")}
        let equalityStopped=DonutRuntimeSparseQP.solve(masses:[1],rows:[equality([1,0],-1,"limited_equality")],budget:equalityExhausted)
        check("equality_precharge_exhaustion",equalityStopped.delta==nil && equalityStopped.pivots==0)
        check("equality_budget_no_refunds",equalityExhausted.used==Generator.maximumWork)
        func bound(_ low:Double,_ high:Double)->Double? {try? Generator.representationRoundingBound(low:low,high:high)}
        check("float_bound_zero_subnormal",bound(0,0)==Double(Float.leastNonzeroMagnitude)*0.5)
        check("float_bound_power_transition",bound(1.0-0.002,1.0+0.002)==0x1p-24)
        check("float_bound_negative_box",bound(-1.0-0.002,-1.0+0.002)==0x1p-24)
        check("float_bound_subnormal_interval",bound(-Double(Float.leastNonzeroMagnitude),Double(Float.leastNonzeroMagnitude))==Double(Float.leastNonzeroMagnitude)*0.5)
        check("float_bound_double_overflow_refuses",bound(0,Double.greatestFiniteMagnitude)==nil)
        check("float_bound_max_float_neighbor_refuses",bound(0,Double(Float.greatestFiniteMagnitude))==nil)
        check("float_bound_nonfinite_refuses",bound(0,Double.infinity)==nil)
        check("float_bound_reversed_interval_refuses",bound(1,0)==nil)
        // Bounded streamed certificate tests are synthetic; no stored owner pose.
        func vectors(_ dimension:Int)->[[Double]] {
            var a=Array(repeating:0.0,count:dimension),b=a
            a[0]=1;b[0]=1;b[dimension-1]=0x1p-40
            return [a,b]
        }
        func streamed(_ B:[[Double]],_ rhs:[Double],_ limits:BoundedDyadic.Limits=BoundedDyadic.Limits())->RefinedNegativeDual.Report? {
            guard let c=try? BoundedDyadic.Context(limits:limits) else{return nil}
            return DonutRuntimeStreamedNegativeDual.certify(B:B,d:rhs,context:c)
        }
        let wideB=vectors(558),proof=streamed(wideB,[1,2])
        check("streamed_558_certificate",proof?.certificate != nil)
        check("streamed_complete_multiplier_bounds",proof?.certificate?.multiplierBounds.count==2)
        check("streamed_positive_full_pivots",proof?.certificate?.reducedPivotBounds.allSatisfy{$0.lower>0} ?? false)
        check("streamed_original_order_winner",proof?.certificate?.activeIndex==0 && (proof?.certificate?.multiplierBounds[0].upper ?? 1) < 0)
        check("streamed_context_counters_bounded",proof.map{$0.counters.limbSteps<=25_000_000 && $0.counters.intervalOperations<=600_000 && $0.counters.peakIntervalCells<=10_000 && $0.counters.liveIntervalCells==0} ?? false)
        if let context=try? BoundedDyadic.Context() {
            let first=DonutRuntimeStreamedNegativeDual.certify(B:wideB,d:[1,2],context:context)
            let second=DonutRuntimeStreamedNegativeDual.certify(B:wideB,d:[1,2],context:context)
            check("streamed_shared_context_permanent",first.certificate != nil && second.certificate != nil && second.counters.attempts==2 && second.counters.limbSteps>first.counters.limbSteps)
        } else {failed.append("streamed_shared_context_permanent")}
        check("streamed_legacy_dimension_refused",streamed(vectors(512),[1,2])?.refusal == .invalidShape)
        check("streamed_dimension_cap",streamed(vectors(1025),[1,2])?.refusal == .invalidShape)
        check("streamed_matrix_product_cap",streamed(Array(repeating:wideB[0],count:64),Array(repeating:1,count:64))?.refusal == .invalidShape)
        var nonfiniteB=wideB;nonfiniteB[0][0]=Double.nan
        check("streamed_nonfinite_refuses",streamed(nonfiniteB,[1,2])?.refusal == .nonfinite)
        check("streamed_singular_refuses",streamed([wideB[0],wideB[0]],[1,2])?.certificate == nil)
        var identityB=wideB;identityB[1][0]=0;identityB[1][557]=1
        check("streamed_no_negative_refuses",streamed(identityB,[1,1])?.refusal == .winnerUnresolved)
        check("streamed_tied_negative_refuses",streamed(identityB,[-1,-1])?.refusal == .winnerUnresolved)
        var limbLimit=BoundedDyadic.Limits();limbLimit.limbSteps=0
        check("streamed_limb_exhaustion",streamed(wideB,[1,2],limbLimit)?.kernelRefusal == .limbBudget)
        var cellLimit=BoundedDyadic.Limits();cellLimit.liveIntervalCells=0
        check("streamed_cell_exhaustion",streamed(wideB,[1,2],cellLimit)?.kernelRefusal == .cellBudget)
        var attemptLimit=BoundedDyadic.Limits();attemptLimit.attempts=0
        check("streamed_attempt_exhaustion",streamed(wideB,[1,2],attemptLimit)?.kernelRefusal == .attemptBudget)
        do {
            let defaultContext=try BoundedDyadic.Context()
            let wideContext=try BoundedDyadic.Context.forStreamedGenerator()
            check("ordinary_context_remains_25M",defaultContext.limits.limbSteps==25_000_000)
            #if SELECTED_OWNER_REFINER_75M_EXPERIMENT
            check("streamed_context_is_75M_experiment",wideContext.limits.limbSteps==75_000_000)
#else
            check("streamed_context_is_50M",wideContext.limits.limbSteps==50_000_000)
#endif
            check("streamed_other_limits_unchanged",wideContext.limits.intervalOperations==600_000 && wideContext.limits.tierIntervalOperations==300_000 && wideContext.limits.attempts==4 && wideContext.limits.liveIntervalCells==10_000 && wideContext.limits.alignmentWords==264 && wideContext.limits.productWords==10 && wideContext.limits.divisionWords==12 && wideContext.limits.divisionSteps==384)
            var forbidden=BoundedDyadic.Limits();forbidden.limbSteps=50_000_000
            check("ordinary_rejects_50M_limits",(try? BoundedDyadic.Context(limits:forbidden))==nil)
            let context=try BoundedDyadic.Context()
            try context.beginAttempt();try context.beginTier(128)
            func interval(_ lo:Double,_ hi:Double)throws->BoundedDyadic.Interval {
                try BoundedDyadic.interval(BoundedDyadic.fromDoubleBits(lo.bitPattern,context),BoundedDyadic.fromDoubleBits(hi.bitPattern,context),context)
            }
            let intervals:[(Double,Double)]=[(-2,-1),(-2,0),(-1,1),(0,0),(0,1),(1,2),(0x1p-80,0x1p-79),(-0x1p-80,0x1p-80)]
            var productParity=true,quotientParity=true
            for x in intervals {for y in intervals {
                let a=try interval(x.0,x.1),b=try interval(y.0,y.1)
                let reference=try BoundedDyadic.binary(.multiply,a,b,context)
                let optimized=try DonutRuntimeStreamedNegativeDual.operationForCheck(.multiply,a,b,context:context)
                productParity = productParity && reference.lower==optimized.lower && reference.upper==optimized.upper
            }}
            for x in intervals {for y in [(0.5,1.0),(1.0,2.0),(0x1p-40,0x1p-39)] {
                let a=try interval(x.0,x.1),b=try interval(y.0,y.1)
                let reference=try BoundedDyadic.binary(.divide,a,b,context)
                let optimized=try DonutRuntimeStreamedNegativeDual.operationForCheck(.divide,a,b,context:context)
                quotientParity = quotientParity && reference.lower==optimized.lower && reference.upper==optimized.upper
            }}
            check("sign_directed_product_endpoint_parity",productParity)
            check("positive_quotient_endpoint_parity",quotientParity)
            let one=try interval(1,1),negativeDenominator=try interval(-2,-1)
            check("negative_denominator_fail_closed",(try? DonutRuntimeStreamedNegativeDual.operationForCheck(.divide,one,negativeDenominator,context:context))==nil)
            try context.endTier()
            check("sign_helper_context_balanced",context.counters.liveIntervalCells==0 && context.counters.limbSteps<=25_000_000)
        } catch {failed.append("streamed_optimized_profile_checks_threw")}
        return ["passed":failed.isEmpty,"passCount":passed.count,"checks":passed,"failedChecks":failed,
                "scope":"focused kernel parity and refusal checks; no owner or physical-step evidence"]
    }
}

#endif
