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
        /// 结口（打结处）腰身宽相对根宽（逐形状覆盖见 `balloon-assets/overrides/`）。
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
        // 环逆时针：在基点处沿切向确定 A/B 两侧，去掉根部 ±w/2 内的原顶点（小尖）。
        let prev = pts[(baseIndex - 1 + n) % n], next = pts[(baseIndex + 1) % n]
        let tangent = (next - prev).normalized(or: s)
        let sideA = tangent.dot(s) < 0 ? s : Vector2(x: -s.x, y: -s.y)
        let sideB = Vector2(x: -sideA.x, y: -sideA.y)
        let rootA = b + sideA * (w / 2), rootB = b + sideB * (w / 2)
        let knotA = b + d * (l * spec.knotPosition) + sideA * (w * spec.knotWidthRatio / 2)
        let knotB = b + d * (l * spec.knotPosition) + sideB * (w * spec.knotWidthRatio / 2)
        let lipA = b + d * l + sideA * (w * spec.lipWidthRatio / 2)
        let lipB = b + d * l + sideB * (w * spec.lipWidthRatio / 2)
        let neck = [rootA, knotA, lipA, lipB, knotB, rootB]
        // 从 baseIndex+1 起按环序遍历，在第一个被去掉的顶点处插入颈部。
        var out: [Vector2] = []
        var inserted = false
        for offset in 1...n {
            let idx = (baseIndex + offset) % n
            if pts[idx].distance(to: b) > w * 0.5 {
                out.append(pts[idx])
            } else if !inserted {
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
