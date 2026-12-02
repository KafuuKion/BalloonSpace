#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// 区域类型：腔记账气体并有面积硬约束；喉道区不记气体、不施加面积约束，拉伸目标由相邻腔压差决定。
public enum RegionKind: String, Codable, Sendable {
    case chamber
    case throat
}

/// 气球内部的一个区域（腔或喉道区）。对应算法设计5.1与试验脚本的`Chamber`。
/// 引用语义：一只气球内的区域由`SoftBalloon`持有并逐子步更新。
/// 区域的2D面积到3D体积映射（设计第3节口径）。
public enum RegionVolumeModel: String, Codable, Sendable {
    /// 团块腔：等效球V = c'(A - A_defl)^(3/2)。
    case blob
    /// 管状区（环形扇区）：绕骨架旋转体V = (π/4)w²ℓ_arc = (π/2)(A - A_defl)²/ℓ_膜,std，深度D = π(A - A_defl)/ℓ_膜,std。
    case tube
}

public final class Region {
    // Ephemeral same-step capacity offset; never changes inventory or authored calibration.
    var pressureDepthField: PressureDepthVolumeField?
    package internal(set) var pressureDepthDisplacedVolume: Double = 0

#if BALLOON_DONUT_PRODUCT_PREPARATION
// SOURCE-ONLY INSERTION FRAGMENT: inside active Region class.
// Call only through the body's unpublished detachment operation, once after
// selected birth preparation and before installing owned runtime state.
// If this helper must be cross-file, internal is acceptable ONLY as a cloning
// operation on a construction Region; never return the authoritative clone.
func detachedOwnedConstructionClone() throws -> Region {
    #if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
    guard donutZeroExitOwner == nil, selectedDryTarget?.donutExitSupport == nil else {
        throw OwnedRegionOperationFailure.unsupportedZeroExitClone
    }
    #endif
    let copy=Region(name:name,kind:kind,vertexIDs:vertexIDs,
        deflatedArea:deflatedArea,standardArea:standardArea,lambdaStd:lambdaStd,
        moles:moles,boundaryDomain:boundaryDomain)
    copy.localMaterialReference = localMaterialReference
    copy.mechanicalPerimeter0 = mechanicalPerimeter0
    copy.selectedFluidReference = selectedFluidReference
    #if BALLOON_SHARED_WET_REFERENCE_FUTURE
    copy.selectedWetCavity = selectedWetCavity
    #endif
    copy.volumeModel = volumeModel
    copy.maxLambdaFraction = maxLambdaFraction
    copy.thicknessScale = thicknessScale
    copy.derivesLambdaStdFromThickness = derivesLambdaStdFromThickness
    copy.edgeThicknessFactors = edgeThicknessFactors
    copy.lambdaCap = lambdaCap
    copy.lambdaCapRatio = lambdaCapRatio
    copy.branchLambda = branchLambda
    copy.derivesThicknessFromChamberPressure = derivesThicknessFromChamberPressure
    copy.edgeIDs = edgeIDs
    copy.clusterIDs = clusterIDs
    copy.deflatedArea = deflatedArea
    copy.volumeCoefficient = volumeCoefficient
    copy.lambdaStd = lambdaStd
    copy.moles = moles
    copy.meanMolarMass = meanMolarMass
    copy.liquidVolume = liquidVolume
    copy.area = area
    copy.perimeter = perimeter
    copy.perimeter0 = perimeter0
    copy.lambdaMean = lambdaMean
    copy.virialPressure = virialPressure
    copy.imposedPressure = imposedPressure
    copy.frozenArea = frozenArea
    copy.shapeMatchingStiffnessScale = shapeMatchingStiffnessScale
    copy.targetGrowthLimitPerSubstep = targetGrowthLimitPerSubstep
    copy.surfaceTilt = surfaceTilt
    copy.surfaceTiltRate = surfaceTiltRate
    copy.surfaceWave = surfaceWave
    copy.surfaceWaveRate = surfaceWaveRate
    copy.lastChamberVelocity = lastChamberVelocity
    copy.hasChamberVelocity = hasChamberVelocity
    // selectedFluidReference includes only an immutable BodyGasReference class.
    // Its stored fields are all let in pinned 7956. Rebuild every pose/target
    // cache after installing this clone in its new private owning body.
    copy.selectedDryGeometry=nil; copy.selectedDryBulkDemand=nil
    copy.selectedDryEmptyMeasurement=nil; copy.selectedDryGeometryPoints=[]
    copy.selectedDryGeometryProvisional=false; copy.selectedDryTarget=nil
    copy.lastValidatedDryDisplayShapeCoordinate=nil
    copy.targetArea=nil; copy.targetPressureReference=nil; copy.tipLambdaScale=[:]
    // No runtime observer closures or old owner pointers are inherited.
    return copy
}

#endif
    #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    // Kept separate from perimeter0, which retains its original scalar-reference
    // meaning in this experiment. There is still exactly one fluid chamber.
    private(set) var localMaterialReference: LocalNeckThermodynamicReference?
    private(set) var mechanicalPerimeter0: Double?
    // Dormant selection storage. Do not activate until all dry query call sites
    // have checked dispatch; this storage patch does not rewrite legacy getters.
    private(set) var selectedFluidReference: RegionFluidReference = .legacyFrozen
    #if BALLOON_SHARED_WET_REFERENCE_FUTURE
    var selectedWetCavity: SelectedWetCavity?
    #endif
    var selectedFluidStockIsValid: Bool {
        #if BALLOON_SHARED_WET_REFERENCE_FUTURE
        if let wet=selectedWetCavity { return wet.validates(region:self) }
        #endif
        return liquidVolume == 0
    }

    var selectedDryGeometry: BodyGasReference.TrialSnapshot?
    var selectedDryBulkDemand: BodyGasReference.BulkDemandSnapshot?
    var selectedDryEmptyMeasurement: BodyGasReference.FinitePoseMeasurement?
    var selectedDryGeometryProvisional = false
    var selectedDryGeometryPoints: [Vector2] = []
    var selectedDryTarget: SelectedDryTarget?
    var lastValidatedDryDisplayShapeCoordinate: Double?
    func installDryBodyReference(_ binding: DryBodyReferenceBinding) throws {
        guard case .legacyFrozen = selectedFluidReference else {
            throw DryBodyReferenceBindingFailure.alreadyInstalled
        }
        guard !isThroat, volumeModel == .blob, localMaterialReference != nil,
              liquidVolume == 0, binding.evaluator.normalVolume == standardVolume,
              ((binding.descriptor.schemaVersion == 1 && (boundaryDomain == nil || binding.descriptor.mechanicalMaterialArchive?.preservesRegisteredAssetMaterial == true)) ||
               (binding.descriptor.schemaVersion == 2 && boundaryDomain != nil && binding.descriptor.holeMaterialIdentity != nil && binding.descriptor.mechanicalMaterialArchive == nil && binding.descriptor.holeMaterialIdentity?.bodyCycles == boundaryDomain?.cycles)),
              binding.descriptor.referenceVersion == BodyGasReference.version else {
            throw DryBodyReferenceBindingFailure.invalidInstallation
        }
        selectedFluidReference = .dryBody(binding)
        lastValidatedDryDisplayShapeCoordinate = 0 // authenticated standard birth display only
    }
    func installLocalMaterialReference(_ reference: LocalNeckThermodynamicReference,
                                       mechanicalPerimeter: Double) throws {
        guard localMaterialReference == nil, !isThroat, mechanicalPerimeter.isFinite, mechanicalPerimeter > 0 else {
            throw LocalNeckMaterialRecipe.Failure.ownerMismatch
        }
        localMaterialReference = reference
        mechanicalPerimeter0 = mechanicalPerimeter
    }
    #endif
    public let name: String
    public let kind: RegionKind
    /// 体积映射模型（默认团块；环形扇区由资产加载设为管状）。
    public var volumeModel: RegionVolumeModel = .blob
    /// 极限气量n_max对应的拉伸比占λ_max的比例（默认0.985，与默认值推导同口径）。管状扇区膨胀不自相似：
    /// 外弧先到λ_max而面积目标仍要求更大，硬面积约束与边上限互相拉扯会发散，因此按较低比例定义。
    public var maxLambdaFraction: Double = 0.985
    /// 球皮厚度因子（需求方口径：形状复杂的气球在薄弱处或需稳定处加厚）。乘在本区域膜张力上：腔的一维平衡、
    /// 喉道的压差到λ反推、n_std与n_max的自洽定义都按加厚后的张力算。默认1.0（乘1.0逐位不变，参考试验不受影响）。
    public var thicknessScale: Double = 1.0
    /// 为true时由GasNetwork构造时按厚度反推λ_std：气嘴在所连腔的标准压差下的平衡拉伸比就是它的λ_std
    /// （资产画出的气嘴几何即标准形态；未充气 = 标准/λ_std；极限时按同一厚度只鼓起一点）。原先固定λ_std = 1.15再反推厚度
    /// 会得到0.3倍的薄气嘴，极限气压37 kPa下反推λ落到高分支，气嘴鼓成比主体颈部还宽的六边形（round极限预览未过审）。
    public var derivesLambdaStdFromThickness: Bool = false
    /// 喉道区逐边厚度因子（膜边起点编号 → 相对本区域厚度的倍数，缺省1）：气嘴只在结口端逐级增厚（决策55），
    /// 该边的目标λ按压差dp/f反推、刚度乘f。空字典时求解路径与原来逐位相同。
    public var edgeThicknessFactors: [Int: Double] = [:]
    /// 喉道区λ(dp)的上限（默认无穷，`min(x, .infinity) = x`逐位不变）。气嘴取λ_std×1.5：T(λ)·k0/λ在λ≈1.5到2有局部峰，
    /// 极限气压高于峰值时按物理会跳到高分支（真实气球颈部「鼓出第二个泡」），随结口装饰尺寸不同时有时无（heart出现、round没有），
    /// 视觉上不可接受，按需求方口径「气嘴膨胀比例与主体接近」直接限幅。
    public var lambdaCap: Double = .infinity
    /// 气嘴λ上限相对λ_std的倍数（`GasNetwork`构造时据此设`lambdaCap`；nil表示不设上限）。
    public var lambdaCapRatio: Double?
    /// 压差到λ求根的分支锚点（通常取λ_std）：nil时取上升分支第一个根（原行为）。见`lambda(atPressure:)`。
    public var branchLambda: Double?
    /// 为true时由`GasNetwork`构造按腔的标准压差反推本区域厚度（决策74）。只对资产喉道开启；
    /// 参考试验与程序化几何的喉道保持原厚度，否则试验B的哑铃细颈行为会变（本机复现）。
    public var derivesThicknessFromChamberPressure: Bool = false
    /// 每子步由`projectGasArea`刷新：加厚边的目标λ相对区域目标λ的比例。
    var tipLambdaScale: [Int: Double] = [:]
    /// 组成该区域多边形的外环顶点序列（腔：一段连续顶点，闭合弦自动连成；喉道区：两段膜边加两条弦）。
    public let boundaryDomain: RegionBoundaryDomain?
    public let vertexIDs: [Int]
    /// 属于本区域的膜边（以起点顶点编号表示），在`SoftBalloon`初始化时填充。
    public internal(set) var edgeIDs: [Int] = []
    /// 形状匹配簇：腔 = 自身顶点 + 相邻喉道区全部顶点；喉道区 = 自身。
    public var clusterIDs: [Int]
    /// 未充气形态面积，m²。
    public internal(set) var deflatedArea: Double
    /// 标准形态面积，m²。
    public let standardArea: Double
    /// 标准状态等效体积，m³。
    public let standardVolume: Double
    /// 体积映射系数c'：V = c'(A - A_defl)^(3/2)。
    public internal(set) var volumeCoefficient: Double
    /// 预拉伸比λ_std（该区域标准形态相对未充气形态）。
    public internal(set) var lambdaStd: Double

    // ---- 运行时状态 ----
    /// 气体总摩尔数（喉道区恒为0）。物种向量由`GasNetwork`记账并同步到这里。
    public var moles: Double
    /// 内容气体的混合摩尔质量，kg/mol（默认空气；由`GasNetwork`更新）。
    public var meanMolarMass: Double = PhysicsConstants.molarMassAir
    /// 腔内液体体积V_liq，m³（Q8：液态水按等体积记账；喉道区恒为0）。
    public var liquidVolume: Double = 0
    public internal(set) var area: Double
    public internal(set) var perimeter: Double = 0
    /// 未拉伸膜周长ℓ0 = Σ L0_e。
    public internal(set) var perimeter0: Double = 0
    /// 腔平均拉伸比λ = ℓ/ℓ0。
    public internal(set) var lambdaMean: Double = 1
    /// 均匀张力virial压差读数，Pa。
    public internal(set) var virialPressure: Double = 0
    /// 喉道区承受的施加压差（相邻腔平衡压差的平均），Pa。
    public var imposedPressure: Double = 0
    /// 本子步的目标面积（腔：A_eq；喉道区：A_defl·λ_eq²）。
    public internal(set) var targetArea: Double?
    /// 刚体模式（柔软程度0）冻结的面积；非nil时A_eq恒等于它（Q4）。
    public var frozenArea: Double?
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
    weak var donutZeroExitOwner: SoftBalloon?
#endif
    /// 形状匹配刚度倍率（默认1）。气嘴区等小而硬的结口部位可调高，使其不被接触与相邻腔的约束揉皱。
    public var shapeMatchingStiffnessScale: Double = 1.0
    /// 喉道区目标面积单子步最大变化倍率（默认无限大，即目标随施加压差瞬时跳变，与Python参考一致）。
    /// 世界对气嘴区设1.05：越过压力峰值时目标面积一步跳12倍会让气嘴顶点达到约5 m/s，限幅后约0.2 s内完成「脖子鼓起」。
    public var targetGrowthLimitPerSubstep: Double = .infinity
    /// 上次真正求解目标面积时所用的施加压差（决策114的死区参考值）。
    public var targetPressureReference: Double?

    // ---- 液面晃荡（水位可视化，IF提案；只作渲染修饰，不进静压力） ----
    /// 液面相对水平的倾角θ，rad。有效重力g_eff = g - a_腔的方向经一个阻尼振子跟随。
    public var surfaceTilt: Double = 0
    /// θ的变化率，rad/s。
    public var surfaceTiltRate: Double = 0
    /// 一阶驻波振幅，m。
    public var surfaceWave: Double = 0
    /// 一阶驻波振幅的变化率，m/s。
    public var surfaceWaveRate: Double = 0
    /// 上一帧该腔顶点的平均速度，m/s（求腔加速度用）。
    public var lastChamberVelocity: Vector2 = .zero
    /// 是否已经记过一帧速度（第一帧不能由0直接差分出巨大的加速度）。
    public var hasChamberVelocity: Bool = false

    public var isThroat: Bool { kind == .throat }

    /// 内容气体质量，kg。
    public var gasMass: Double { moles * meanMolarMass }
    /// 内容液体质量，kg。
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
        self.volumeCoefficient = self.standardVolume / pow(standardArea - deflatedArea, 1.5)
        self.lambdaStd = lambdaStd
        self.moles = moles
        self.area = standardArea
    }

    /// Legacy branch keeps original operation order; explicit hole domains never flatten.
    func signedBoundaryArea(in points:[Vector2])->Double {
        if let domain=boundaryDomain { return domain.signedArea(in:points) }
        return PolygonMath.signedArea(of:points,indices:vertexIDs)
    }
    func boundaryAreaGradient(in points:[Vector2])->[Vector2] {
        if let domain=boundaryDomain { return domain.gradient(in:points) }
        var g=Array(repeating:Vector2.zero,count:points.count)
        for k in vertexIDs.indices {
            let prev=points[vertexIDs[positiveModulo(k-1,vertexIDs.count)]],next=points[vertexIDs[(k+1)%vertexIDs.count]]
            g[vertexIDs[k]]=Vector2(x:0.5*(next.y-prev.y),y: -0.5*(next.x-prev.x))
        }
        return g
    }

    /// 改预拉伸比（A_defl与体积系数随之重算；`SoftBalloon.resetLambdaStd`负责同步膜边L0）。
    #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    func resetLambdaStd(_ lambda: Double) throws {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        guard localMaterialReference == nil else { throw LocalNeckMaterialRecipe.Failure.unsupportedControl("region rest") }
        #endif

        lambdaStd = lambda
        deflatedArea = standardArea / (lambda * lambda)
        volumeCoefficient = standardVolume / pow(standardArea - deflatedArea, 1.5)
    }
    #else
    func resetLambdaStd(_ lambda: Double) {
        lambdaStd = lambda
        deflatedArea = standardArea / (lambda * lambda)
        volumeCoefficient = standardVolume / pow(standardArea - deflatedArea, 1.5)
    }
    #endif

    /// 在压差dp下、标准形态膜长为ℓ_std时的平衡拉伸比：T(λ)·k_t = dp·A_std/ℓ_std（与未充气几何无关，二分求解）。
    public func lambdaAtStandardPressure(_ dp: Double, membraneLengthStd: Double, law: LatexLaw) -> Double {
        guard dp > 0, membraneLengthStd > 0, thicknessScale > 0 else { return 1.0 }
        let target = dp * standardArea / (membraneLengthStd * thicknessScale)
        var lo = 1.0, hi = law.lambdaMax * 0.98
        if law.tension(hi) <= target { return hi }
        for _ in 0..<48 {
            let mid = 0.5 * (lo + hi)
            if law.tension(mid) < target { lo = mid } else { hi = mid }
        }
        return 0.5 * (lo + hi)
    }

    /// 由标准面积与预拉伸比构造（A_defl = A_std/λ_std²）。
    public convenience init(name: String, kind: RegionKind, vertexIDs: [Int], standardArea: Double, lambdaStd: Double) {
        self.init(name: name, kind: kind, vertexIDs: vertexIDs, deflatedArea: standardArea / (lambdaStd * lambdaStd),
                  standardArea: standardArea, lambdaStd: lambdaStd)
    }

    // ---- 体积与深度 ----

    /// 标准形态的膜长ℓ_膜,std = ℓ0·λ_std（管状映射用）。
    #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    var standardMembraneLength: Double {
        if let reference = localMaterialReference { return reference.standardMembraneLength }
        return max(perimeter0 * lambdaStd, 1e-9)
    }
    #else
    var standardMembraneLength: Double { max(perimeter0 * lambdaStd, 1e-9) }
    #endif

    /// 等效体积V(A)，m³（含液体）。
    public func volume(area a: Double? = nil) -> Double {
        unpressedVolume(area: a) - pressureDepthDisplacedVolume
    }
    // Authored volume is kept separate for normal/MAX inventory calibration.
    public func unpressedVolume(area a: Double? = nil) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if let b = selectedDryBinding {
            let r=b.evaluator, span=r.normalArea.midpoint-r.deflatedArea.midpoint
            return r.normalVolume*pow(max((a ?? area)-r.deflatedArea.midpoint,0)/span,1.5)
        }
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let volumeModel = localMaterialReference?.volumeModel ?? self.volumeModel
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        let volumeCoefficient = localMaterialReference?.volumeCoefficient ?? self.volumeCoefficient
        #endif
        let a = a ?? area
        switch volumeModel {
        case .blob:
            return volumeCoefficient * pow(max(a - deflatedArea, 0.0), 1.5)
        case .tube:
            let d = max(a - deflatedArea, 0.0)
            return Double.pi / 2.0 * d * d / standardMembraneLength
        }
    }

    /// 由体积反求面积（体积映射的逆）。
    func area(forVolume v: Double) -> Double {
        let v = v + pressureDepthDisplacedVolume
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if let b = selectedDryBinding {
            let r=b.evaluator
            return r.deflatedArea.midpoint+(r.normalArea.midpoint-r.deflatedArea.midpoint)*pow(max(v,0)/r.normalVolume,2.0/3.0)
        }
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let volumeModel = localMaterialReference?.volumeModel ?? self.volumeModel
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        let volumeCoefficient = localMaterialReference?.volumeCoefficient ?? self.volumeCoefficient
        #endif
        switch volumeModel {
        case .blob: return deflatedArea + pow(max(v, 0) / volumeCoefficient, 2.0 / 3.0)
        case .tube: return deflatedArea + (max(v, 0) * 2.0 * standardMembraneLength / Double.pi).squareRoot()
        }
    }

    /// 气体占据的体积V(A) - V_liq，m³。
    public func gasVolume(area a: Double? = nil) -> Double {
        volume(area: a) - liquidVolume
    }

    /// 液体单独占满时的面积：V(A) = V_liq。无液体时等于A_defl。
    public var liquidOnlyArea: Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if let b = selectedDryBinding { return b.evaluator.deflatedArea.midpoint }
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        #endif
        if liquidVolume <= 0 { return deflatedArea }
        return area(forVolume: liquidVolume)
    }

    /// 极限面积A_max（λ = λ_max时当前形状自相似缩放的面积）。
    public func maxArea(law: LatexLaw, perimeterNow: Double, areaNow: Double) -> Double {
        area(atLambda: law.lambdaMax, perimeterNow: perimeterNow, areaNow: areaNow)
    }

    /// 有效深度D = dV/dA，m。团块腔用等效球；喉道区用绕骨架旋转体口径D = πA/ℓ_膜。
    public func depth(area a: Double? = nil) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if let b = selectedDryBinding {
            let r=b.evaluator, span=r.normalArea.midpoint-r.deflatedArea.midpoint
            let normalDerivative=1.5*r.normalVolume/span
            return max(normalDerivative*max(((a ?? area)-r.deflatedArea.midpoint)/span,0).squareRoot(),0.1*normalDerivative)
        }
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let volumeModel = localMaterialReference?.volumeModel ?? self.volumeModel
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        let volumeCoefficient = localMaterialReference?.volumeCoefficient ?? self.volumeCoefficient
        let perimeter0 = localMaterialReference?.perimeter0 ?? self.perimeter0
        let lambdaStd = localMaterialReference?.lambdaStd ?? self.lambdaStd
        #endif
        let a = a ?? area
        if isThroat && perimeter > 0 {
            let d = Double.pi * max(a, 1e-9) / perimeter
            let floor = 0.1 * Double.pi * standardArea / max(perimeter0 * lambdaStd, 1e-9)
            return max(d, floor)
        }
        if volumeModel == .tube {
            let d = Double.pi * max(a - deflatedArea, 0.0) / standardMembraneLength
            let floor = 0.1 * Double.pi * (standardArea - deflatedArea) / standardMembraneLength
            return max(d, floor)
        }
        let d = 1.5 * volumeCoefficient * max(a - deflatedArea, 0.0).squareRoot()
        let floor = 0.1 * 1.5 * volumeCoefficient * (standardArea - deflatedArea).squareRoot()
        return max(d, floor)
    }

    /// 平均深度D̄ = V/A，m（液面求解与静压用，算法设计5.2）。
    public func meanDepth(area a: Double? = nil) -> Double {
        let a = a ?? area
        let v = volume(area: a)
        if a <= 1e-12 || v <= 1e-15 { return depth(area: a) }
        return v / a
    }

    /// 气体在环境压强下自由占据的面积；p_env→0时为无限大。
    public func freeArea(env: GasEnvironment) -> Double {
        if env.pressure <= 0 { return moles > 0 ? Double.infinity : liquidOnlyArea }
        let vFree = moles * env.rt / env.pressure + liquidVolume
        return area(forVolume: vFree)
    }

    /// 当前形状自相似缩放到腔平均拉伸比λ时的面积。
    public func area(atLambda lambda: Double, perimeterNow: Double, areaNow: Double) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected reference requires its checked query API")
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let perimeter0 = localMaterialReference?.perimeter0 ?? self.perimeter0
        #endif
        if perimeterNow <= 0 || perimeter0 <= 0 { return areaNow }
        let r = lambda * perimeter0 / perimeterNow
        return areaNow * r * r
    }

    /// 一维平衡解：气体压差 = 膜张力压差（均匀张力virial Δp = T(λ)·ℓ/A）。见算法设计5.3。
    /// 刚体模式返回冻结面积；零张力模式（tensionScale ≤ 0）返回min(A_free, A_max)（Q3、Q4）。
    public func equilibriumArea(perimeterNow: Double, areaNow: Double, env: GasEnvironment, law: LatexLaw,
                                tensionScale: Double) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected dry inverse requires checked API")
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let volumeModel = localMaterialReference?.volumeModel ?? self.volumeModel
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        let perimeter0 = localMaterialReference?.perimeter0 ?? self.perimeter0
        let thicknessScale = localMaterialReference?.thicknessScale ?? self.thicknessScale
        #endif
        if let frozen = frozenArea { return frozen }
        let aLiquid = liquidOnlyArea
        if perimeter0 <= 0 { return max(deflatedArea, aLiquid) }
        // 管状区（环形扇区）按未充气参考几何均匀缩放求解，不用当前多边形自相似（决策67）：
        // 扇区是细长区域、面积由与相邻扇区共享的弦角点决定，形状一旦变形，perimeter/area之比失真会把λ推高、
        // A_eq随之下降，下一子步形状更差，形成塌缩正反馈（donut出生后40帧内塌到A_defl，本机实测）。
        // 与喉道区`lambda(atPressure:)`的理由相同（见设计5.3与Python参考注释）。团块腔保持原路径，参考试验逐位不变。
        let useReference = volumeModel == .tube
        let aMax = useReference ? deflatedArea * law.lambdaMax * law.lambdaMax
                                : area(atLambda: law.lambdaMax, perimeterNow: perimeterNow, areaNow: areaNow)
        if tensionScale <= 0 {
            return max(min(freeArea(env: env), aMax * 0.998), aLiquid)
        }
        if moles <= 0 { return max(deflatedArea, aLiquid) }
        let nRT = moles * env.rt
        let p0 = perimeter0
        let vLiq = liquidVolume
        func f(_ a: Double) -> Double {
            let v = volume(area: a) - vLiq
            if v <= 1e-12 { return Double.infinity }
            let pGas = nRT / v - env.pressure
            let lam = useReference ? (a / max(deflatedArea, 1e-12)).squareRoot() : perimeterNow * (a / areaNow).squareRoot() / p0
            let per = useReference ? p0 * lam : perimeterNow * (a / areaNow).squareRoot()
            let dpMem = lam > 1.0 ? law.tension(lam) * tensionScale * thicknessScale * per / a : 0.0
            return pGas - dpMem
        }
        var lo = max(deflatedArea, aLiquid) * (1.0 + 1e-6)
        var hi = min(freeArea(env: env) * 1.05, aMax * 1.02) + 1e-9
        // 注意：极端揉皱时hi可能小于lo；此时下面的二分从上方收敛到lo，与Python参考逐位一致，不要加提前返回
        if f(hi) > 0 { return hi }
        for _ in 0..<40 {
            let mid = 0.5 * (lo + hi)
            if f(mid) > 0 { lo = mid } else { hi = mid }
        }
        return 0.5 * (lo + hi)
    }

    /// 喉道区：给定施加压差，用未充气参考几何均匀缩放求膜拉伸比（上升分支第一个根，超过峰值取高分支）。
    public func lambda(atPressure dp: Double, law: LatexLaw, tensionScale: Double, applyCap: Bool = true) -> Double {
        let lambdaCap = applyCap ? self.lambdaCap : .infinity
        if perimeter0 <= 0 || dp <= 0 { return 1.0 }
        if tensionScale <= 0 { return law.lambdaMax * 0.98 }
        let k0 = perimeter0 / deflatedArea
        func dpMem(_ lam: Double) -> Double {
            lam > 1.0 ? law.tension(lam) * tensionScale * thicknessScale * k0 / lam : 0.0
        }
        // 分支跟随（决策75）：dp_mem(λ) = T(λ)·k_t·k0/λ先升后降再升，同一压差可能有两个根。
        // 默认取上升分支第一个根（气嘴、参考试验的细颈都应如此）。资产里被拉伸的附肢（耳、脚、腔间细颈）
        // 在标准状态本来就处在高分支：bunny耳朵的λ_std = 4.35，而标准腔压下第一个根只有1.35，
        // 目标面积只剩A_std的10%，耳朵出生时就瘪着（本机实测）。`branchLambda`给出锚点后改为从锚点出发找最近的根。
        if let anchor = branchLambda, anchor > 1.0 {
            let hiLimit = law.lambdaMax * 0.98
            let a = min(max(anchor, 1.0 + 1e-6), hiLimit)
            let steps = 64
            if dpMem(a) < dp {
                var prevL = a, prevV = dpMem(a) - dp
                for k in 1...steps {
                    let lam = a + (hiLimit - a) * Double(k) / Double(steps)
                    let v = dpMem(lam) - dp
                    if prevV < 0 && v >= 0 {
                        var lo = prevL, hi = lam
                        for _ in 0..<30 {
                            let mid = 0.5 * (lo + hi)
                            if dpMem(mid) - dp < 0 { lo = mid } else { hi = mid }
                        }
                        return min(0.5 * (lo + hi), lambdaCap)
                    }
                    prevL = lam; prevV = v
                }
                return min(hiLimit, lambdaCap)
            } else {
                var prevL = a, prevV = dpMem(a) - dp
                for k in 1...steps {
                    let lam = a + (1.0 - a) * Double(k) / Double(steps)
                    let v = dpMem(lam) - dp
                    if prevV > 0 && v <= 0 {
                        var lo = lam, hi = prevL
                        for _ in 0..<30 {
                            let mid = 0.5 * (lo + hi)
                            if dpMem(mid) - dp < 0 { lo = mid } else { hi = mid }
                        }
                        return min(0.5 * (lo + hi), lambdaCap)
                    }
                    prevL = lam; prevV = v
                }
                return min(1.0, lambdaCap)
            }
        }
        var lo = 1.0 + 1e-6
        var hi = law.lambdaMax * 0.98
        if dpMem(hi) < dp { return min(hi, lambdaCap) }
        let steps = 64
        var prevL = lo
        var prevV = dpMem(lo) - dp
        // 施加压差小于λ = 1 + 1e-6处的膜张力压差：根在[1, lo]内，取λ≈1。否则扫描永远找不到「由负变正」而错取高分支λ_max·0.98
        // （气嘴所连腔首次读数接近0 Pa时气嘴目标面积瞬间变成极限值，顶点被甩出2 cm以上；环形资产实测复现）。
        if prevV >= 0 { return lo }
        var found = false
        for k in 1...steps {
            let lam = lo + (hi - lo) * Double(k) / Double(steps)
            let v = dpMem(lam) - dp
            if prevV < 0 && v >= 0 {
                lo = prevL
                hi = lam
                found = true
                break
            }
            prevL = lam
            prevV = v
        }
        if !found { return min(hi, lambdaCap) }
        for _ in 0..<30 {
            let mid = 0.5 * (lo + hi)
            if dpMem(mid) - dp < 0 { lo = mid } else { hi = mid }
        }
        return min(0.5 * (lo + hi), lambdaCap)
    }

    /// 喉道区目标面积A_defl·λ_eq²。
    public func area(atPressure dp: Double, law: LatexLaw, tensionScale: Double) -> Double {
        let lam = lambda(atPressure: dp, law: law, tensionScale: tensionScale)
        return deflatedArea * lam * lam
    }

    /// 用当前实际面积代入气体定律的压差（只作诊断，约束残差会被放大）。
    public func gasLawPressure(env: GasEnvironment) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected reference requires its checked query API")
        #endif
        let v = max(volume() - liquidVolume, 1e-9)
        return moles * env.rt / v - env.pressure
    }

    /// 平衡压差：n·R·T/(V(A_eq) - V_liq) - p_env，A_eq由当前形状求得；喉道区返回施加压差。唯一对外读数。
    public func equilibriumPressure(env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected dry inverse requires checked API")
        #endif
        if isThroat { return imposedPressure }
        return equilibriumPressure(moles: moles, env: env, law: law, tensionScale: tensionScale)
    }

    /// 纯液体腔的平衡压差：液体不可压缩，气体定律给不出压力，压力由膜张力给出。
    ///
    /// 这是气量n→0的**连续极限**，不是新模型：`equilibriumPressure(moles:)`解的是p_gas(A_eq) = dp_mem(A_eq)，
    /// n减小时A_eq降到液体涨满的那个面积A_liq，压差读数趋于dp_mem(A_liq)。原先n ≤ 0直接返回0，
    /// 于是「全是水」的气球对外报0 Pa，喉道施加压差为0（附肢瘪掉）、喷射分支的`dp > 0`永不成立（解开气嘴不排水）。
    ///
    /// 只有液体把腔涨满（A_eq ≤ A_liq）时膜才压在液体上；刚体冻结面积或液量少于未充气体积时膜是松的，返回0。
    public func liquidMembranePressure(env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let volumeModel = localMaterialReference?.volumeModel ?? self.volumeModel
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        let perimeter0 = localMaterialReference?.perimeter0 ?? self.perimeter0
        let thicknessScale = localMaterialReference?.thicknessScale ?? self.thicknessScale
        #endif
        if liquidVolume <= 0 || tensionScale <= 0 || perimeter0 <= 0 { return 0 }
        let perimeterNow = max(perimeter, 1e-9)
        let areaNow = max(area, 1e-9)
        let aEq = equilibriumArea(perimeterNow: perimeterNow, areaNow: areaNow, env: env, law: law,
                                  tensionScale: tensionScale)
        let aLiquid = liquidOnlyArea
        if aEq > aLiquid * (1.0 + 1e-9) || aEq <= 0 { return 0 }
        // 与`equilibriumArea`里f(a)的膜项同一口径（管状区用未充气参考几何，团块腔用当前多边形自相似）
        let useReference = volumeModel == .tube
        let lam = useReference ? (aEq / max(deflatedArea, 1e-12)).squareRoot()
                               : perimeterNow * (aEq / areaNow).squareRoot() / perimeter0
        let per = useReference ? perimeter0 * lam : perimeterNow * (aEq / areaNow).squareRoot()
        return lam > 1.0 ? law.tension(lam) * tensionScale * thicknessScale * per / aEq : 0.0
    }

    /// 假设气量为n时（形状不变）的平衡压差，用于流动的线性化。
    /// 无气体时：有液体则取液体被膜挤压的压差（见`liquidMembranePressure`），完全空时为0。
    public func equilibriumPressure(moles n: Double, env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected dry inverse requires checked API")
        #endif
        if n <= 0 {
            if liquidVolume > 0 { return liquidMembranePressure(env: env, law: law, tensionScale: tensionScale) }
            return 0
        }
        let saved = moles
        moles = n
        let aEq = equilibriumArea(perimeterNow: max(perimeter, 1e-9), areaNow: max(area, 1e-9), env: env, law: law,
                                  tensionScale: tensionScale)
        moles = saved
        let v = max(volume(area: aEq) - liquidVolume, 1e-12)
        return n * env.rt / v - env.pressure
    }

    /// 使本腔在给定拉伸比λ（当前形状自相似）下自身平衡所需的气量：n = (p_env + T(λ)·ℓ/A)·V(A)/RT，
    /// A = A_defl·λ²、ℓ = ℓ0·λ。对圆形腔退化为球形气球公式；对任意形状与体积映射都使A_eq(n)恰等于该形态面积。
    public func molesForEquilibrium(atLambda lambda: Double, env: GasEnvironment, law: LatexLaw) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected dry inverse requires checked API")
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        #endif
        let a = deflatedArea * lambda * lambda
        let v = volume(area: a)
        return (env.pressure + membranePressure(atLambda: lambda, law: law)) * v / env.rt
    }

    /// 未充气参考几何自相似缩放到λ时的膜张力压差T(λ)·k_t·ℓ0·λ/(A_defl·λ²)。
    public func membranePressure(atLambda lambda: Double, law: LatexLaw) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected reference requires its checked query API")
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let perimeter0 = localMaterialReference?.perimeter0 ?? self.perimeter0
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        let thicknessScale = localMaterialReference?.thicknessScale ?? self.thicknessScale
        #endif
        if lambda <= 1 || deflatedArea <= 0 { return 0 }
        let a = deflatedArea * lambda * lambda
        let l = perimeter0 * lambda
        return law.tension(lambda) * thicknessScale * l / a
    }

    /// 形态参数s_key∈[-1,1]：-1未充气、0标准、1极限，按目标面积在A_defl、A_std、A_max间分段线性反查（P1无面积表时的近似）。
    public func shapeParameter(law: LatexLaw) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if hasSelectedDryGasReference {
            guard let display = lastValidatedDryDisplayShapeCoordinate else {
                preconditionFailure("Selected dry display was not initialized")
            }
            return display // display-only cache; force consumers use checked target API
        }
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        #endif
        let aT = targetArea ?? area
        let aMax = deflatedArea * law.lambdaMax * law.lambdaMax
        if aT <= standardArea {
            let span = max(standardArea - deflatedArea, 1e-12)
            return max(-1.0, (aT - deflatedArea) / span - 1.0)
        }
        let span = max(aMax - standardArea, 1e-12)
        return min(1.0, (aT - standardArea) / span)
    }
    // BEGIN transactional capture (generated by wf5/core/gen.py; Workflow 5 rollback, see eval-txn/README.md)
    /// Copies every stored member; the returned function assigns them back into THIS object.
    func transactionalCapture() -> () -> Void {
        let tx_pressureDepthField=pressureDepthField;let tx_pressureDepthDisplacedVolume=pressureDepthDisplacedVolume;let tx_volumeModel=volumeModel;let tx_maxLambdaFraction=maxLambdaFraction;let tx_thicknessScale=thicknessScale;let tx_derivesLambdaStdFromThickness=derivesLambdaStdFromThickness
        let tx_edgeThicknessFactors=edgeThicknessFactors;let tx_lambdaCap=lambdaCap;let tx_lambdaCapRatio=lambdaCapRatio;let tx_branchLambda=branchLambda;let tx_derivesThicknessFromChamberPressure=derivesThicknessFromChamberPressure;let tx_tipLambdaScale=tipLambdaScale
        let tx_edgeIDs=edgeIDs;let tx_clusterIDs=clusterIDs;let tx_deflatedArea=deflatedArea;let tx_volumeCoefficient=volumeCoefficient;let tx_lambdaStd=lambdaStd;let tx_moles=moles
        let tx_meanMolarMass=meanMolarMass;let tx_liquidVolume=liquidVolume;let tx_area=area;let tx_perimeter=perimeter;let tx_perimeter0=perimeter0;let tx_lambdaMean=lambdaMean
        let tx_virialPressure=virialPressure;let tx_imposedPressure=imposedPressure;let tx_targetArea=targetArea;let tx_frozenArea=frozenArea;let tx_shapeMatchingStiffnessScale=shapeMatchingStiffnessScale;let tx_targetGrowthLimitPerSubstep=targetGrowthLimitPerSubstep
        let tx_targetPressureReference=targetPressureReference;let tx_surfaceTilt=surfaceTilt;let tx_surfaceTiltRate=surfaceTiltRate;let tx_surfaceWave=surfaceWave;let tx_surfaceWaveRate=surfaceWaveRate;let tx_lastChamberVelocity=lastChamberVelocity
        let tx_hasChamberVelocity=hasChamberVelocity
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let tx_localMaterialReference=localMaterialReference;let tx_mechanicalPerimeter0=mechanicalPerimeter0;let tx_selectedFluidReference=selectedFluidReference;let tx_selectedDryGeometry=selectedDryGeometry;let tx_selectedDryBulkDemand=selectedDryBulkDemand;let tx_selectedDryEmptyMeasurement=selectedDryEmptyMeasurement
        let tx_selectedDryGeometryProvisional=selectedDryGeometryProvisional;let tx_selectedDryGeometryPoints=selectedDryGeometryPoints;let tx_selectedDryTarget=selectedDryTarget;let tx_lastValidatedDryDisplayShapeCoordinate=lastValidatedDryDisplayShapeCoordinate
#endif
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
#if BALLOON_SHARED_WET_REFERENCE_FUTURE
        let tx_selectedWetCavity=selectedWetCavity
#endif
#endif
        func transactionalRestore() {
            pressureDepthField=tx_pressureDepthField;pressureDepthDisplacedVolume=tx_pressureDepthDisplacedVolume;volumeModel=tx_volumeModel;maxLambdaFraction=tx_maxLambdaFraction;thicknessScale=tx_thicknessScale;derivesLambdaStdFromThickness=tx_derivesLambdaStdFromThickness
            edgeThicknessFactors=tx_edgeThicknessFactors;lambdaCap=tx_lambdaCap;lambdaCapRatio=tx_lambdaCapRatio;branchLambda=tx_branchLambda;derivesThicknessFromChamberPressure=tx_derivesThicknessFromChamberPressure;tipLambdaScale=tx_tipLambdaScale
            edgeIDs=tx_edgeIDs;clusterIDs=tx_clusterIDs;deflatedArea=tx_deflatedArea;volumeCoefficient=tx_volumeCoefficient;lambdaStd=tx_lambdaStd;moles=tx_moles
            meanMolarMass=tx_meanMolarMass;liquidVolume=tx_liquidVolume;area=tx_area;perimeter=tx_perimeter;perimeter0=tx_perimeter0;lambdaMean=tx_lambdaMean
            virialPressure=tx_virialPressure;imposedPressure=tx_imposedPressure;targetArea=tx_targetArea;frozenArea=tx_frozenArea;shapeMatchingStiffnessScale=tx_shapeMatchingStiffnessScale;targetGrowthLimitPerSubstep=tx_targetGrowthLimitPerSubstep
            targetPressureReference=tx_targetPressureReference;surfaceTilt=tx_surfaceTilt;surfaceTiltRate=tx_surfaceTiltRate;surfaceWave=tx_surfaceWave;surfaceWaveRate=tx_surfaceWaveRate;lastChamberVelocity=tx_lastChamberVelocity
            hasChamberVelocity=tx_hasChamberVelocity
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
            localMaterialReference=tx_localMaterialReference;mechanicalPerimeter0=tx_mechanicalPerimeter0;selectedFluidReference=tx_selectedFluidReference;selectedDryGeometry=tx_selectedDryGeometry;selectedDryBulkDemand=tx_selectedDryBulkDemand;selectedDryEmptyMeasurement=tx_selectedDryEmptyMeasurement
            selectedDryGeometryProvisional=tx_selectedDryGeometryProvisional;selectedDryGeometryPoints=tx_selectedDryGeometryPoints;selectedDryTarget=tx_selectedDryTarget;lastValidatedDryDisplayShapeCoordinate=tx_lastValidatedDryDisplayShapeCoordinate
#endif
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
#if BALLOON_SHARED_WET_REFERENCE_FUTURE
            selectedWetCavity=tx_selectedWetCavity
#endif
#endif
        }
        return transactionalRestore
    }
    // END transactional capture
}
#else
import Foundation

/// 区域类型：腔记账气体并有面积硬约束；喉道区不记气体、不施加面积约束，拉伸目标由相邻腔压差决定。
public enum RegionKind: String, Codable, Sendable {
    case chamber
    case throat
}

/// 气球内部的一个区域（腔或喉道区）。对应算法设计5.1与试验脚本的`Chamber`。
/// 引用语义：一只气球内的区域由`SoftBalloon`持有并逐子步更新。
/// 区域的2D面积到3D体积映射（设计第3节口径）。
public enum RegionVolumeModel: String, Codable, Sendable {
    /// 团块腔：等效球V = c'(A - A_defl)^(3/2)。
    case blob
    /// 管状区（环形扇区）：绕骨架旋转体V = (π/4)w²ℓ_arc = (π/2)(A - A_defl)²/ℓ_膜,std，深度D = π(A - A_defl)/ℓ_膜,std。
    case tube
}

public final class Region {
    #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    // Kept separate from perimeter0, which retains its original scalar-reference
    // meaning in this experiment. There is still exactly one fluid chamber.
    private(set) var localMaterialReference: LocalNeckThermodynamicReference?
    private(set) var mechanicalPerimeter0: Double?
    // Dormant selection storage. Do not activate until all dry query call sites
    // have checked dispatch; this storage patch does not rewrite legacy getters.
    private(set) var selectedFluidReference: RegionFluidReference = .legacyFrozen
    #if BALLOON_SHARED_WET_REFERENCE_FUTURE
    var selectedWetCavity: SelectedWetCavity?
    #endif
    var selectedFluidStockIsValid: Bool {
        #if BALLOON_SHARED_WET_REFERENCE_FUTURE
        if let wet=selectedWetCavity { return wet.validates(region:self) }
        #endif
        return liquidVolume == 0
    }

    var selectedDryGeometry: BodyGasReference.TrialSnapshot?
    var selectedDryBulkDemand: BodyGasReference.BulkDemandSnapshot?
    var selectedDryEmptyMeasurement: BodyGasReference.FinitePoseMeasurement?
    var selectedDryGeometryProvisional = false
    var selectedDryGeometryPoints: [Vector2] = []
    var selectedDryTarget: SelectedDryTarget?
    var lastValidatedDryDisplayShapeCoordinate: Double?
    func installDryBodyReference(_ binding: DryBodyReferenceBinding) throws {
        guard case .legacyFrozen = selectedFluidReference else {
            throw DryBodyReferenceBindingFailure.alreadyInstalled
        }
        guard !isThroat, volumeModel == .blob, localMaterialReference != nil,
              liquidVolume == 0, binding.evaluator.normalVolume == standardVolume,
              binding.descriptor.schemaVersion == 1,
              binding.descriptor.referenceVersion == BodyGasReference.version else {
            throw DryBodyReferenceBindingFailure.invalidInstallation
        }
        selectedFluidReference = .dryBody(binding)
        lastValidatedDryDisplayShapeCoordinate = 0 // authenticated standard birth display only
    }
    func installLocalMaterialReference(_ reference: LocalNeckThermodynamicReference,
                                       mechanicalPerimeter: Double) throws {
        guard localMaterialReference == nil, !isThroat, mechanicalPerimeter.isFinite, mechanicalPerimeter > 0 else {
            throw LocalNeckMaterialRecipe.Failure.ownerMismatch
        }
        localMaterialReference = reference
        mechanicalPerimeter0 = mechanicalPerimeter
    }
    #endif
    public let name: String
    public let kind: RegionKind
    /// 体积映射模型（默认团块；环形扇区由资产加载设为管状）。
    public var volumeModel: RegionVolumeModel = .blob
    /// 极限气量n_max对应的拉伸比占λ_max的比例（默认0.985，与默认值推导同口径）。管状扇区膨胀不自相似：
    /// 外弧先到λ_max而面积目标仍要求更大，硬面积约束与边上限互相拉扯会发散，因此按较低比例定义。
    public var maxLambdaFraction: Double = 0.985
    /// 球皮厚度因子（需求方口径：形状复杂的气球在薄弱处或需稳定处加厚）。乘在本区域膜张力上：腔的一维平衡、
    /// 喉道的压差到λ反推、n_std与n_max的自洽定义都按加厚后的张力算。默认1.0（乘1.0逐位不变，参考试验不受影响）。
    public var thicknessScale: Double = 1.0
    /// 为true时由GasNetwork构造时按厚度反推λ_std：气嘴在所连腔的标准压差下的平衡拉伸比就是它的λ_std
    /// （资产画出的气嘴几何即标准形态；未充气 = 标准/λ_std；极限时按同一厚度只鼓起一点）。原先固定λ_std = 1.15再反推厚度
    /// 会得到0.3倍的薄气嘴，极限气压37 kPa下反推λ落到高分支，气嘴鼓成比主体颈部还宽的六边形（round极限预览未过审）。
    public var derivesLambdaStdFromThickness: Bool = false
    /// 喉道区逐边厚度因子（膜边起点编号 → 相对本区域厚度的倍数，缺省1）：气嘴只在结口端逐级增厚（决策55），
    /// 该边的目标λ按压差dp/f反推、刚度乘f。空字典时求解路径与原来逐位相同。
    public var edgeThicknessFactors: [Int: Double] = [:]
    /// 喉道区λ(dp)的上限（默认无穷，`min(x, .infinity) = x`逐位不变）。气嘴取λ_std×1.5：T(λ)·k0/λ在λ≈1.5到2有局部峰，
    /// 极限气压高于峰值时按物理会跳到高分支（真实气球颈部「鼓出第二个泡」），随结口装饰尺寸不同时有时无（heart出现、round没有），
    /// 视觉上不可接受，按需求方口径「气嘴膨胀比例与主体接近」直接限幅。
    public var lambdaCap: Double = .infinity
    /// 气嘴λ上限相对λ_std的倍数（`GasNetwork`构造时据此设`lambdaCap`；nil表示不设上限）。
    public var lambdaCapRatio: Double?
    /// 压差到λ求根的分支锚点（通常取λ_std）：nil时取上升分支第一个根（原行为）。见`lambda(atPressure:)`。
    public var branchLambda: Double?
    /// 为true时由`GasNetwork`构造按腔的标准压差反推本区域厚度（决策74）。只对资产喉道开启；
    /// 参考试验与程序化几何的喉道保持原厚度，否则试验B的哑铃细颈行为会变（本机复现）。
    public var derivesThicknessFromChamberPressure: Bool = false
    /// 每子步由`projectGasArea`刷新：加厚边的目标λ相对区域目标λ的比例。
    var tipLambdaScale: [Int: Double] = [:]
    /// 组成该区域多边形的外环顶点序列（腔：一段连续顶点，闭合弦自动连成；喉道区：两段膜边加两条弦）。
    public let vertexIDs: [Int]
    /// 属于本区域的膜边（以起点顶点编号表示），在`SoftBalloon`初始化时填充。
    public internal(set) var edgeIDs: [Int] = []
    /// 形状匹配簇：腔 = 自身顶点 + 相邻喉道区全部顶点；喉道区 = 自身。
    public var clusterIDs: [Int]
    /// 未充气形态面积，m²。
    public internal(set) var deflatedArea: Double
    /// 标准形态面积，m²。
    public let standardArea: Double
    /// 标准状态等效体积，m³。
    public let standardVolume: Double
    /// 体积映射系数c'：V = c'(A - A_defl)^(3/2)。
    public internal(set) var volumeCoefficient: Double
    /// 预拉伸比λ_std（该区域标准形态相对未充气形态）。
    public internal(set) var lambdaStd: Double

    // ---- 运行时状态 ----
    /// 气体总摩尔数（喉道区恒为0）。物种向量由`GasNetwork`记账并同步到这里。
    public var moles: Double
    /// 内容气体的混合摩尔质量，kg/mol（默认空气；由`GasNetwork`更新）。
    public var meanMolarMass: Double = PhysicsConstants.molarMassAir
    /// 腔内液体体积V_liq，m³（Q8：液态水按等体积记账；喉道区恒为0）。
    public var liquidVolume: Double = 0
    public internal(set) var area: Double
    public internal(set) var perimeter: Double = 0
    /// 未拉伸膜周长ℓ0 = Σ L0_e。
    public internal(set) var perimeter0: Double = 0
    /// 腔平均拉伸比λ = ℓ/ℓ0。
    public internal(set) var lambdaMean: Double = 1
    /// 均匀张力virial压差读数，Pa。
    public internal(set) var virialPressure: Double = 0
    /// 喉道区承受的施加压差（相邻腔平衡压差的平均），Pa。
    public var imposedPressure: Double = 0
    /// 本子步的目标面积（腔：A_eq；喉道区：A_defl·λ_eq²）。
    public internal(set) var targetArea: Double?
    /// 刚体模式（柔软程度0）冻结的面积；非nil时A_eq恒等于它（Q4）。
    public var frozenArea: Double?
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
    weak var donutZeroExitOwner: SoftBalloon?
#endif
    /// 形状匹配刚度倍率（默认1）。气嘴区等小而硬的结口部位可调高，使其不被接触与相邻腔的约束揉皱。
    public var shapeMatchingStiffnessScale: Double = 1.0
    /// 喉道区目标面积单子步最大变化倍率（默认无限大，即目标随施加压差瞬时跳变，与Python参考一致）。
    /// 世界对气嘴区设1.05：越过压力峰值时目标面积一步跳12倍会让气嘴顶点达到约5 m/s，限幅后约0.2 s内完成「脖子鼓起」。
    public var targetGrowthLimitPerSubstep: Double = .infinity
    /// 上次真正求解目标面积时所用的施加压差（决策114的死区参考值）。
    public var targetPressureReference: Double?

    // ---- 液面晃荡（水位可视化，IF提案；只作渲染修饰，不进静压力） ----
    /// 液面相对水平的倾角θ，rad。有效重力g_eff = g - a_腔的方向经一个阻尼振子跟随。
    public var surfaceTilt: Double = 0
    /// θ的变化率，rad/s。
    public var surfaceTiltRate: Double = 0
    /// 一阶驻波振幅，m。
    public var surfaceWave: Double = 0
    /// 一阶驻波振幅的变化率，m/s。
    public var surfaceWaveRate: Double = 0
    /// 上一帧该腔顶点的平均速度，m/s（求腔加速度用）。
    public var lastChamberVelocity: Vector2 = .zero
    /// 是否已经记过一帧速度（第一帧不能由0直接差分出巨大的加速度）。
    public var hasChamberVelocity: Bool = false

    public var isThroat: Bool { kind == .throat }

    /// 内容气体质量，kg。
    public var gasMass: Double { moles * meanMolarMass }
    /// 内容液体质量，kg。
    public var liquidMass: Double { liquidVolume * PhysicsConstants.waterDensity }

    public init(name: String, kind: RegionKind, vertexIDs: [Int], deflatedArea: Double, standardArea: Double,
                lambdaStd: Double, moles: Double = 0) {
        self.name = name
        self.kind = kind
        self.vertexIDs = vertexIDs
        self.clusterIDs = vertexIDs
        self.deflatedArea = deflatedArea
        self.standardArea = standardArea
        self.standardVolume = PhysicsConstants.areaToVolumeCoefficient * pow(standardArea, 1.5)
        self.volumeCoefficient = self.standardVolume / pow(standardArea - deflatedArea, 1.5)
        self.lambdaStd = lambdaStd
        self.moles = moles
        self.area = standardArea
    }

    /// 改预拉伸比（A_defl与体积系数随之重算；`SoftBalloon.resetLambdaStd`负责同步膜边L0）。
    #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    func resetLambdaStd(_ lambda: Double) throws {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        guard localMaterialReference == nil else { throw LocalNeckMaterialRecipe.Failure.unsupportedControl("region rest") }
        #endif

        lambdaStd = lambda
        deflatedArea = standardArea / (lambda * lambda)
        volumeCoefficient = standardVolume / pow(standardArea - deflatedArea, 1.5)
    }
    #else
    func resetLambdaStd(_ lambda: Double) {
        lambdaStd = lambda
        deflatedArea = standardArea / (lambda * lambda)
        volumeCoefficient = standardVolume / pow(standardArea - deflatedArea, 1.5)
    }
    #endif

    /// 在压差dp下、标准形态膜长为ℓ_std时的平衡拉伸比：T(λ)·k_t = dp·A_std/ℓ_std（与未充气几何无关，二分求解）。
    public func lambdaAtStandardPressure(_ dp: Double, membraneLengthStd: Double, law: LatexLaw) -> Double {
        guard dp > 0, membraneLengthStd > 0, thicknessScale > 0 else { return 1.0 }
        let target = dp * standardArea / (membraneLengthStd * thicknessScale)
        var lo = 1.0, hi = law.lambdaMax * 0.98
        if law.tension(hi) <= target { return hi }
        for _ in 0..<48 {
            let mid = 0.5 * (lo + hi)
            if law.tension(mid) < target { lo = mid } else { hi = mid }
        }
        return 0.5 * (lo + hi)
    }

    /// 由标准面积与预拉伸比构造（A_defl = A_std/λ_std²）。
    public convenience init(name: String, kind: RegionKind, vertexIDs: [Int], standardArea: Double, lambdaStd: Double) {
        self.init(name: name, kind: kind, vertexIDs: vertexIDs, deflatedArea: standardArea / (lambdaStd * lambdaStd),
                  standardArea: standardArea, lambdaStd: lambdaStd)
    }

    // ---- 体积与深度 ----

    /// 标准形态的膜长ℓ_膜,std = ℓ0·λ_std（管状映射用）。
    #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    var standardMembraneLength: Double {
        if let reference = localMaterialReference { return reference.standardMembraneLength }
        return max(perimeter0 * lambdaStd, 1e-9)
    }
    #else
    var standardMembraneLength: Double { max(perimeter0 * lambdaStd, 1e-9) }
    #endif

    /// 等效体积V(A)，m³（含液体）。
    public func volume(area a: Double? = nil) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if let b = selectedDryBinding {
            let r=b.evaluator, span=r.normalArea.midpoint-r.deflatedArea.midpoint
            return r.normalVolume*pow(max((a ?? area)-r.deflatedArea.midpoint,0)/span,1.5)
        }
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let volumeModel = localMaterialReference?.volumeModel ?? self.volumeModel
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        let volumeCoefficient = localMaterialReference?.volumeCoefficient ?? self.volumeCoefficient
        #endif
        let a = a ?? area
        switch volumeModel {
        case .blob:
            return volumeCoefficient * pow(max(a - deflatedArea, 0.0), 1.5)
        case .tube:
            let d = max(a - deflatedArea, 0.0)
            return Double.pi / 2.0 * d * d / standardMembraneLength
        }
    }

    /// 由体积反求面积（体积映射的逆）。
    func area(forVolume v: Double) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if let b = selectedDryBinding {
            let r=b.evaluator
            return r.deflatedArea.midpoint+(r.normalArea.midpoint-r.deflatedArea.midpoint)*pow(max(v,0)/r.normalVolume,2.0/3.0)
        }
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let volumeModel = localMaterialReference?.volumeModel ?? self.volumeModel
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        let volumeCoefficient = localMaterialReference?.volumeCoefficient ?? self.volumeCoefficient
        #endif
        switch volumeModel {
        case .blob: return deflatedArea + pow(max(v, 0) / volumeCoefficient, 2.0 / 3.0)
        case .tube: return deflatedArea + (max(v, 0) * 2.0 * standardMembraneLength / Double.pi).squareRoot()
        }
    }

    /// 气体占据的体积V(A) - V_liq，m³。
    public func gasVolume(area a: Double? = nil) -> Double {
        volume(area: a) - liquidVolume
    }

    /// 液体单独占满时的面积：V(A) = V_liq。无液体时等于A_defl。
    public var liquidOnlyArea: Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if let b = selectedDryBinding { return b.evaluator.deflatedArea.midpoint }
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        #endif
        if liquidVolume <= 0 { return deflatedArea }
        return area(forVolume: liquidVolume)
    }

    /// 极限面积A_max（λ = λ_max时当前形状自相似缩放的面积）。
    public func maxArea(law: LatexLaw, perimeterNow: Double, areaNow: Double) -> Double {
        area(atLambda: law.lambdaMax, perimeterNow: perimeterNow, areaNow: areaNow)
    }

    /// 有效深度D = dV/dA，m。团块腔用等效球；喉道区用绕骨架旋转体口径D = πA/ℓ_膜。
    public func depth(area a: Double? = nil) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if let b = selectedDryBinding {
            let r=b.evaluator, span=r.normalArea.midpoint-r.deflatedArea.midpoint
            let normalDerivative=1.5*r.normalVolume/span
            return max(normalDerivative*max(((a ?? area)-r.deflatedArea.midpoint)/span,0).squareRoot(),0.1*normalDerivative)
        }
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let volumeModel = localMaterialReference?.volumeModel ?? self.volumeModel
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        let volumeCoefficient = localMaterialReference?.volumeCoefficient ?? self.volumeCoefficient
        let perimeter0 = localMaterialReference?.perimeter0 ?? self.perimeter0
        let lambdaStd = localMaterialReference?.lambdaStd ?? self.lambdaStd
        #endif
        let a = a ?? area
        if isThroat && perimeter > 0 {
            let d = Double.pi * max(a, 1e-9) / perimeter
            let floor = 0.1 * Double.pi * standardArea / max(perimeter0 * lambdaStd, 1e-9)
            return max(d, floor)
        }
        if volumeModel == .tube {
            let d = Double.pi * max(a - deflatedArea, 0.0) / standardMembraneLength
            let floor = 0.1 * Double.pi * (standardArea - deflatedArea) / standardMembraneLength
            return max(d, floor)
        }
        let d = 1.5 * volumeCoefficient * max(a - deflatedArea, 0.0).squareRoot()
        let floor = 0.1 * 1.5 * volumeCoefficient * (standardArea - deflatedArea).squareRoot()
        return max(d, floor)
    }

    /// 平均深度D̄ = V/A，m（液面求解与静压用，算法设计5.2）。
    public func meanDepth(area a: Double? = nil) -> Double {
        let a = a ?? area
        let v = volume(area: a)
        if a <= 1e-12 || v <= 1e-15 { return depth(area: a) }
        return v / a
    }

    /// 气体在环境压强下自由占据的面积；p_env→0时为无限大。
    public func freeArea(env: GasEnvironment) -> Double {
        if env.pressure <= 0 { return moles > 0 ? Double.infinity : liquidOnlyArea }
        let vFree = moles * env.rt / env.pressure + liquidVolume
        return area(forVolume: vFree)
    }

    /// 当前形状自相似缩放到腔平均拉伸比λ时的面积。
    public func area(atLambda lambda: Double, perimeterNow: Double, areaNow: Double) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected reference requires its checked query API")
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let perimeter0 = localMaterialReference?.perimeter0 ?? self.perimeter0
        #endif
        if perimeterNow <= 0 || perimeter0 <= 0 { return areaNow }
        let r = lambda * perimeter0 / perimeterNow
        return areaNow * r * r
    }

    /// 一维平衡解：气体压差 = 膜张力压差（均匀张力virial Δp = T(λ)·ℓ/A）。见算法设计5.3。
    /// 刚体模式返回冻结面积；零张力模式（tensionScale ≤ 0）返回min(A_free, A_max)（Q3、Q4）。
    public func equilibriumArea(perimeterNow: Double, areaNow: Double, env: GasEnvironment, law: LatexLaw,
                                tensionScale: Double) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected dry inverse requires checked API")
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let volumeModel = localMaterialReference?.volumeModel ?? self.volumeModel
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        let perimeter0 = localMaterialReference?.perimeter0 ?? self.perimeter0
        let thicknessScale = localMaterialReference?.thicknessScale ?? self.thicknessScale
        #endif
        if let frozen = frozenArea { return frozen }
        let aLiquid = liquidOnlyArea
        if perimeter0 <= 0 { return max(deflatedArea, aLiquid) }
        // 管状区（环形扇区）按未充气参考几何均匀缩放求解，不用当前多边形自相似（决策67）：
        // 扇区是细长区域、面积由与相邻扇区共享的弦角点决定，形状一旦变形，perimeter/area之比失真会把λ推高、
        // A_eq随之下降，下一子步形状更差，形成塌缩正反馈（donut出生后40帧内塌到A_defl，本机实测）。
        // 与喉道区`lambda(atPressure:)`的理由相同（见设计5.3与Python参考注释）。团块腔保持原路径，参考试验逐位不变。
        let useReference = volumeModel == .tube
        let aMax = useReference ? deflatedArea * law.lambdaMax * law.lambdaMax
                                : area(atLambda: law.lambdaMax, perimeterNow: perimeterNow, areaNow: areaNow)
        if tensionScale <= 0 {
            return max(min(freeArea(env: env), aMax * 0.998), aLiquid)
        }
        if moles <= 0 { return max(deflatedArea, aLiquid) }
        let nRT = moles * env.rt
        let p0 = perimeter0
        let vLiq = liquidVolume
        func f(_ a: Double) -> Double {
            let v = volume(area: a) - vLiq
            if v <= 1e-12 { return Double.infinity }
            let pGas = nRT / v - env.pressure
            let lam = useReference ? (a / max(deflatedArea, 1e-12)).squareRoot() : perimeterNow * (a / areaNow).squareRoot() / p0
            let per = useReference ? p0 * lam : perimeterNow * (a / areaNow).squareRoot()
            let dpMem = lam > 1.0 ? law.tension(lam) * tensionScale * thicknessScale * per / a : 0.0
            return pGas - dpMem
        }
        var lo = max(deflatedArea, aLiquid) * (1.0 + 1e-6)
        var hi = min(freeArea(env: env) * 1.05, aMax * 1.02) + 1e-9
        // 注意：极端揉皱时hi可能小于lo；此时下面的二分从上方收敛到lo，与Python参考逐位一致，不要加提前返回
        if f(hi) > 0 { return hi }
        for _ in 0..<40 {
            let mid = 0.5 * (lo + hi)
            if f(mid) > 0 { lo = mid } else { hi = mid }
        }
        return 0.5 * (lo + hi)
    }

    /// 喉道区：给定施加压差，用未充气参考几何均匀缩放求膜拉伸比（上升分支第一个根，超过峰值取高分支）。
    public func lambda(atPressure dp: Double, law: LatexLaw, tensionScale: Double, applyCap: Bool = true) -> Double {
        let lambdaCap = applyCap ? self.lambdaCap : .infinity
        if perimeter0 <= 0 || dp <= 0 { return 1.0 }
        if tensionScale <= 0 { return law.lambdaMax * 0.98 }
        let k0 = perimeter0 / deflatedArea
        func dpMem(_ lam: Double) -> Double {
            lam > 1.0 ? law.tension(lam) * tensionScale * thicknessScale * k0 / lam : 0.0
        }
        // 分支跟随（决策75）：dp_mem(λ) = T(λ)·k_t·k0/λ先升后降再升，同一压差可能有两个根。
        // 默认取上升分支第一个根（气嘴、参考试验的细颈都应如此）。资产里被拉伸的附肢（耳、脚、腔间细颈）
        // 在标准状态本来就处在高分支：bunny耳朵的λ_std = 4.35，而标准腔压下第一个根只有1.35，
        // 目标面积只剩A_std的10%，耳朵出生时就瘪着（本机实测）。`branchLambda`给出锚点后改为从锚点出发找最近的根。
        if let anchor = branchLambda, anchor > 1.0 {
            let hiLimit = law.lambdaMax * 0.98
            let a = min(max(anchor, 1.0 + 1e-6), hiLimit)
            let steps = 64
            if dpMem(a) < dp {
                var prevL = a, prevV = dpMem(a) - dp
                for k in 1...steps {
                    let lam = a + (hiLimit - a) * Double(k) / Double(steps)
                    let v = dpMem(lam) - dp
                    if prevV < 0 && v >= 0 {
                        var lo = prevL, hi = lam
                        for _ in 0..<30 {
                            let mid = 0.5 * (lo + hi)
                            if dpMem(mid) - dp < 0 { lo = mid } else { hi = mid }
                        }
                        return min(0.5 * (lo + hi), lambdaCap)
                    }
                    prevL = lam; prevV = v
                }
                return min(hiLimit, lambdaCap)
            } else {
                var prevL = a, prevV = dpMem(a) - dp
                for k in 1...steps {
                    let lam = a + (1.0 - a) * Double(k) / Double(steps)
                    let v = dpMem(lam) - dp
                    if prevV > 0 && v <= 0 {
                        var lo = lam, hi = prevL
                        for _ in 0..<30 {
                            let mid = 0.5 * (lo + hi)
                            if dpMem(mid) - dp < 0 { lo = mid } else { hi = mid }
                        }
                        return min(0.5 * (lo + hi), lambdaCap)
                    }
                    prevL = lam; prevV = v
                }
                return min(1.0, lambdaCap)
            }
        }
        var lo = 1.0 + 1e-6
        var hi = law.lambdaMax * 0.98
        if dpMem(hi) < dp { return min(hi, lambdaCap) }
        let steps = 64
        var prevL = lo
        var prevV = dpMem(lo) - dp
        // 施加压差小于λ = 1 + 1e-6处的膜张力压差：根在[1, lo]内，取λ≈1。否则扫描永远找不到「由负变正」而错取高分支λ_max·0.98
        // （气嘴所连腔首次读数接近0 Pa时气嘴目标面积瞬间变成极限值，顶点被甩出2 cm以上；环形资产实测复现）。
        if prevV >= 0 { return lo }
        var found = false
        for k in 1...steps {
            let lam = lo + (hi - lo) * Double(k) / Double(steps)
            let v = dpMem(lam) - dp
            if prevV < 0 && v >= 0 {
                lo = prevL
                hi = lam
                found = true
                break
            }
            prevL = lam
            prevV = v
        }
        if !found { return min(hi, lambdaCap) }
        for _ in 0..<30 {
            let mid = 0.5 * (lo + hi)
            if dpMem(mid) - dp < 0 { lo = mid } else { hi = mid }
        }
        return min(0.5 * (lo + hi), lambdaCap)
    }

    /// 喉道区目标面积A_defl·λ_eq²。
    public func area(atPressure dp: Double, law: LatexLaw, tensionScale: Double) -> Double {
        let lam = lambda(atPressure: dp, law: law, tensionScale: tensionScale)
        return deflatedArea * lam * lam
    }

    /// 用当前实际面积代入气体定律的压差（只作诊断，约束残差会被放大）。
    public func gasLawPressure(env: GasEnvironment) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected reference requires its checked query API")
        #endif
        let v = max(volume() - liquidVolume, 1e-9)
        return moles * env.rt / v - env.pressure
    }

    /// 平衡压差：n·R·T/(V(A_eq) - V_liq) - p_env，A_eq由当前形状求得；喉道区返回施加压差。唯一对外读数。
    public func equilibriumPressure(env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected dry inverse requires checked API")
        #endif
        if isThroat { return imposedPressure }
        return equilibriumPressure(moles: moles, env: env, law: law, tensionScale: tensionScale)
    }

    /// 纯液体腔的平衡压差：液体不可压缩，气体定律给不出压力，压力由膜张力给出。
    ///
    /// 这是气量n→0的**连续极限**，不是新模型：`equilibriumPressure(moles:)`解的是p_gas(A_eq) = dp_mem(A_eq)，
    /// n减小时A_eq降到液体涨满的那个面积A_liq，压差读数趋于dp_mem(A_liq)。原先n ≤ 0直接返回0，
    /// 于是「全是水」的气球对外报0 Pa，喉道施加压差为0（附肢瘪掉）、喷射分支的`dp > 0`永不成立（解开气嘴不排水）。
    ///
    /// 只有液体把腔涨满（A_eq ≤ A_liq）时膜才压在液体上；刚体冻结面积或液量少于未充气体积时膜是松的，返回0。
    public func liquidMembranePressure(env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let volumeModel = localMaterialReference?.volumeModel ?? self.volumeModel
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        let perimeter0 = localMaterialReference?.perimeter0 ?? self.perimeter0
        let thicknessScale = localMaterialReference?.thicknessScale ?? self.thicknessScale
        #endif
        if liquidVolume <= 0 || tensionScale <= 0 || perimeter0 <= 0 { return 0 }
        let perimeterNow = max(perimeter, 1e-9)
        let areaNow = max(area, 1e-9)
        let aEq = equilibriumArea(perimeterNow: perimeterNow, areaNow: areaNow, env: env, law: law,
                                  tensionScale: tensionScale)
        let aLiquid = liquidOnlyArea
        if aEq > aLiquid * (1.0 + 1e-9) || aEq <= 0 { return 0 }
        // 与`equilibriumArea`里f(a)的膜项同一口径（管状区用未充气参考几何，团块腔用当前多边形自相似）
        let useReference = volumeModel == .tube
        let lam = useReference ? (aEq / max(deflatedArea, 1e-12)).squareRoot()
                               : perimeterNow * (aEq / areaNow).squareRoot() / perimeter0
        let per = useReference ? perimeter0 * lam : perimeterNow * (aEq / areaNow).squareRoot()
        return lam > 1.0 ? law.tension(lam) * tensionScale * thicknessScale * per / aEq : 0.0
    }

    /// 假设气量为n时（形状不变）的平衡压差，用于流动的线性化。
    /// 无气体时：有液体则取液体被膜挤压的压差（见`liquidMembranePressure`），完全空时为0。
    public func equilibriumPressure(moles n: Double, env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected dry inverse requires checked API")
        #endif
        if n <= 0 {
            if liquidVolume > 0 { return liquidMembranePressure(env: env, law: law, tensionScale: tensionScale) }
            return 0
        }
        let saved = moles
        moles = n
        let aEq = equilibriumArea(perimeterNow: max(perimeter, 1e-9), areaNow: max(area, 1e-9), env: env, law: law,
                                  tensionScale: tensionScale)
        moles = saved
        let v = max(volume(area: aEq) - liquidVolume, 1e-12)
        return n * env.rt / v - env.pressure
    }

    /// 使本腔在给定拉伸比λ（当前形状自相似）下自身平衡所需的气量：n = (p_env + T(λ)·ℓ/A)·V(A)/RT，
    /// A = A_defl·λ²、ℓ = ℓ0·λ。对圆形腔退化为球形气球公式；对任意形状与体积映射都使A_eq(n)恰等于该形态面积。
    public func molesForEquilibrium(atLambda lambda: Double, env: GasEnvironment, law: LatexLaw) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected dry inverse requires checked API")
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        #endif
        let a = deflatedArea * lambda * lambda
        let v = volume(area: a)
        return (env.pressure + membranePressure(atLambda: lambda, law: law)) * v / env.rt
    }

    /// 未充气参考几何自相似缩放到λ时的膜张力压差T(λ)·k_t·ℓ0·λ/(A_defl·λ²)。
    public func membranePressure(atLambda lambda: Double, law: LatexLaw) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        precondition(!hasSelectedDryGasReference, "Selected reference requires its checked query API")
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let perimeter0 = localMaterialReference?.perimeter0 ?? self.perimeter0
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        let thicknessScale = localMaterialReference?.thicknessScale ?? self.thicknessScale
        #endif
        if lambda <= 1 || deflatedArea <= 0 { return 0 }
        let a = deflatedArea * lambda * lambda
        let l = perimeter0 * lambda
        return law.tension(lambda) * thicknessScale * l / a
    }

    /// 形态参数s_key∈[-1,1]：-1未充气、0标准、1极限，按目标面积在A_defl、A_std、A_max间分段线性反查（P1无面积表时的近似）。
    public func shapeParameter(law: LatexLaw) -> Double {
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if hasSelectedDryGasReference {
            guard let display = lastValidatedDryDisplayShapeCoordinate else {
                preconditionFailure("Selected dry display was not initialized")
            }
            return display // display-only cache; force consumers use checked target API
        }
        #endif
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        let deflatedArea = localMaterialReference?.deflatedArea ?? self.deflatedArea
        #endif
        let aT = targetArea ?? area
        let aMax = deflatedArea * law.lambdaMax * law.lambdaMax
        if aT <= standardArea {
            let span = max(standardArea - deflatedArea, 1e-12)
            return max(-1.0, (aT - deflatedArea) / span - 1.0)
        }
        let span = max(aMax - standardArea, 1e-12)
        return min(1.0, (aT - standardArea) / span)
    }
}
#endif
