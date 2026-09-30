import Foundation

// 统一位置求解（2D内核重构，单球阶段）的行类型。只定义数据结构，不含求解逻辑。
// 设计与推导见`docs/handoff/solver-principles-2026-09-19.md`§五与`docs/handoff/fable-single-ball-batch-2026-09-19.md`。
// 单位一律SI：位置m、质量kg、时间s、能量J、力N。
// 一条行描述一个标量广义坐标q(x)在当前迭代位置x处的一次线性化：q(x + d) ≈ q(x) + J·d。

/// 行的类别。
public enum UnifiedRowKind: Equatable, Sendable {
    /// 有限刚度能量项U(q)：`value = u = dU/dq`，`curvature = k ≈ d²U/dq² >= 0`。
    /// 内层把它写成柔度1/k的约束行C(d) = u/k + J·d；k == 0时退化为常力项u·J，直接计入预测位移。
    case energy
    /// 硬单向约束C(x) >= 0：`value = C(x)`（当前间隙），乘子lambda >= 0，分离时反力为0。
    case unilateral
    /// 硬双向约束C(x) = 0：`value = C(x)`。首批不使用，保留给确有零柔度需求的项。
    case bilateral
}

/// 行的来源，只用于诊断与逐项残差统计，不影响求解。
public enum UnifiedRowTag: UInt8, Sendable {
    case gas
    case material
    case materialLimit
    case shape
    case grab
    case grabDamping
    case wall
    case selfContact
    case window
    case other
}

/// 一条行。`indices`与`jacobian`一一对应，只列出J非零的顶点；同一气球内的顶点下标。
public struct UnifiedRow: Sendable {
    public var kind: UnifiedRowKind
    public var tag: UnifiedRowTag
    /// 参与顶点下标。
    public var indices: [Int]
    /// dq/dx（energy）或dC/dx（unilateral/bilateral），单位为q或C的单位除以m。
    public var jacobian: [Vector2]
    /// energy：u = dU/dq；unilateral/bilateral：当前C(x)。
    public var value: Double
    /// energy：k >= 0；其他类别为0。
    public var curvature: Double

    public init(kind: UnifiedRowKind, tag: UnifiedRowTag, indices: [Int], jacobian: [Vector2],
                value: Double, curvature: Double = 0) {
        precondition(indices.count == jacobian.count, "indices与jacobian长度必须一致")
        self.kind = kind
        self.tag = tag
        self.indices = indices
        self.jacobian = jacobian
        self.value = value
        self.curvature = curvature
    }

    /// J·M^-1·Jᵀ，内层Gauss-Seidel更新的分母（`masses`为逐顶点质量，kg）。
    public func diagonal(masses: [Double]) -> Double {
        var s = 0.0
        for (n, i) in indices.enumerated() {
            let j = jacobian[n]
            s += (j.x * j.x + j.y * j.y) / masses[i]
        }
        return s
    }

    /// J·d，行的线性化增量（`d`为整只气球的位移数组）。
    public func dot(_ d: [Vector2]) -> Double {
        var s = 0.0
        for (n, i) in indices.enumerated() {
            let j = jacobian[n]
            s += j.x * d[i].x + j.y * d[i].y
        }
        return s
    }
}

/// 一个子步统一求解的收敛与诊断读数，单位SI。由求解器填写、探针与测试读取。
public struct UnifiedSolveReport: Sendable {
    /// 外层重新线性化次数。
    public var outerIterations: Int = 0
    /// 内层总扫掠次数。
    public var innerSweeps: Int = 0
    /// 收敛后的真实位置平衡残差最大值，N（含惯性项、全部能量梯度与接触反力）。
    public var maxForceResidual: Double = .infinity
    /// 收敛后的单向约束最大穿入，m（正值表示违约）。
    public var maxUnilateralViolation: Double = 0
    /// 收敛后互补条件的最大乘积|C·lambda|，单位N·m。
    public var maxComplementarity: Double = 0
    /// 线搜索是否曾因可行性（面积翻转、CCD）缩步。
    public var feasibilityBacktracks: Int = 0
    /// 是否按判据收敛；未收敛时求解器必须拒绝该候选并保留输入。
    public var converged: Bool = false
    /// 求解耗时，s（仅本子步的求解阶段）。
    public var seconds: Double = 0

    public init() {}
}
