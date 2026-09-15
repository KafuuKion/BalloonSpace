import Foundation

/// 可注入种子的确定性随机源（SplitMix64）。世界内所有随机数（出生位置、退避抽签）只能来自它，
/// 保证同一命令序列与障碍物序列得到逐位相同的轨迹（开发指引3.1）。
public struct RandomSource: RandomNumberGenerator, Equatable, Sendable {
    public private(set) var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// [0, 1)区间均匀双精度数。
    public mutating func nextUnitDouble() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    /// 闭区间内均匀双精度数。
    public mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * nextUnitDouble()
    }

    /// [0, n)内均匀整数；n ≤ 0时返回0。
    public mutating func nextInt(below n: Int) -> Int {
        if n <= 0 { return 0 }
        return Int(next() % UInt64(n))
    }
}
