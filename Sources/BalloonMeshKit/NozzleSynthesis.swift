import Foundation
import BalloonCore

/// 资产轮廓通常只在底部画一个小尖并另画结口装饰，没有可作气嘴区的颈部；这里按结口装饰尺寸在基点合成一段短颈：
/// 根宽 = 装饰宽，长 = 装饰高×1.5，唇宽 = 根宽×0.9，结处（85%长）宽 = 根宽×0.35。返回新轮廓与放在唇中点的气嘴提示
///（提示宽度取颈半周长，使重采样把6个气嘴顶点正好落在颈上）。美术可在覆盖里改颈长与根宽，或直接提供带颈的轮廓。
public enum NozzleSynthesis {
    public struct NeckSpec: Equatable, Sendable {
        public var rootWidth: Double
        public var length: Double
        /// 唇（卷边）宽相对根宽：卷边略窄于颈根、宽于结处腰身。原0.5、0.75的锥形看起来像已打结的吹嘴（需求方2026-09-15）。
        public var lipWidthRatio: Double = 0.9
        /// 结口（打结处）腰身宽相对根宽。**0.85改成0.35（需求方1.0.0实机「结口小三角仍不可见」）。**
        ///
        /// 0.85那一版剖面是根100%、结处85%、唇90%，几乎是直筒：重采样把六个气嘴顶点落到末端之后，
        /// 量出来的剖面**从颈根到唇尖单调变窄**（round 24.1→22.4→14.3 mm），唇比结口还窄7.3 px，
        /// 根本没有「先勒紧再翻出」的那一段，渲染出来只能是一根收敛的短刺。
        /// 决策154记的0.35是**运行期**的`MeshInstantiation.knotWidthRatio`（打结保留宽度），
        /// 不是这里的资产剖面；资产剖面从来没有过腰。
        ///
        /// 0.35 = 决策154给需求方的那个「结口宽度比」口径（结口收到根宽的35%到45%），
        /// 唇仍是0.9（需求方2026-09-15定的），于是结口之外自然翻出一段小三角。
        /// 实测（900 px/m，运行时标准态）：round 腰7.7 mm→最宽15.7 mm，宽度差7.2 px。
        /// bunny与treble逐形状覆盖，见`balloon-assets/overrides/`。
        public var knotWidthRatio: Double = 0.35
        /// 结口（卷边起点）在颈长上的位置：现实气球只有末端很小一段是预先卷起的吹嘴，其余颈身可随气压膨胀
        /// （需求方2026-09-15）。原0.55让加厚段占了颈的45%。
        public var knotPosition: Double = 0.85
        public init(rootWidth: Double, length: Double) {
            self.rootWidth = rootWidth
            self.length = length
        }
    }

    public static func insertNeck(outline: [Vector2], base: Vector2, direction: Vector2, spec: NeckSpec) -> (outline: [Vector2], hint: NozzleHint) {
        let pts = Resampler.makeCounterClockwise(outline)
        let n = pts.count
        let d = direction.normalized(or: Vector2(x: 0, y: -1))
        // 逆时针环上，沿d朝外时的「左侧」= 环行进方向；根点L在环序上先出现
        let s = Vector2(x: -d.y, y: d.x)  // d逆时针旋转90°
        guard let baseIndex = pts.indices.min(by: { pts[$0].distance(to: base) < pts[$1].distance(to: base) }) else {
            return (outline, NozzleHint(base: base, direction: d))
        }
        let b = pts[baseIndex]
        let w = spec.rootWidth, l = spec.length
        // 去掉根部±w/2范围内的原顶点（小尖）
        var keep: [Int] = []
        for i in 0..<n where pts[i].distance(to: b) > w * 0.5 { keep.append(i) }
        // 在环序上找插入点：baseIndex之后第一个保留顶点
        var afterIdx = keep.first { positiveModulo($0 - baseIndex, n) > 0 && positiveModulo($0 - baseIndex, n) < n / 2 } ?? keep.first!
        _ = afterIdx
        // 颈部点（环序：沿环行进方向先到的一侧记为A）。环逆时针：在基点处行进方向 t = 切向；A侧 = 行进方向的后方
        let prev = pts[(baseIndex - 1 + n) % n], next = pts[(baseIndex + 1) % n]
        let tangent = (next - prev).normalized(or: s)
        let sideA = tangent.dot(s) < 0 ? s : Vector2(x: -s.x, y: -s.y)   // A侧位于行进方向的反侧
        let sideB = Vector2(x: -sideA.x, y: -sideA.y)
        let rootA = b + sideA * (w / 2), rootB = b + sideB * (w / 2)
        let knotA = b + d * (l * spec.knotPosition) + sideA * (w * spec.knotWidthRatio / 2)
        let knotB = b + d * (l * spec.knotPosition) + sideB * (w * spec.knotWidthRatio / 2)
        let lipA = b + d * l + sideA * (w * spec.lipWidthRatio / 2)
        let lipB = b + d * l + sideB * (w * spec.lipWidthRatio / 2)
        let neck = [rootA, knotA, lipA, lipB, knotB, rootB]
        // 组装：从baseIndex之后开始走一圈，跳过被去掉的顶点，在回到基点位置处插入颈
        var out: [Vector2] = []
        var i = (baseIndex + 1) % n
        var inserted = false
        var guardCount = 0
        // 先加入基点之后直到环末的保留顶点，再插颈，再加入基点之前的
        var ring: [Int] = []
        while guardCount < n {
            ring.append(i)
            i = (i + 1) % n
            guardCount += 1
        }
        // ring从baseIndex+1开始按环序列出全部顶点（含baseIndex在最后）
        for idx in ring {
            if pts[idx].distance(to: b) > w * 0.5 {
                out.append(pts[idx])
            } else if !inserted {
                // 第一个被去掉的顶点位置即为颈的插入处；颈按环序应为 rootB? 需保证逆时针：检查两种顺序取面积为正者
                inserted = true
                out.append(contentsOf: neck)
            }
        }
        if !inserted { out.append(contentsOf: neck) }
        if PolygonMath.signedArea(out) < 0 { out.reverse() }
        // 若颈方向被反了（面积检查后颈点顺序可能颠倒），以唇中点为提示基点即可，重采样只关心基点位置
        let lipMid = b + d * l
        let hint = NozzleHint(base: lipMid, direction: d, width: l + w * spec.lipWidthRatio / 2)
        return (out, hint)
    }
}
