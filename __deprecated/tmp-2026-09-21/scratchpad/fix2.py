p='Sources/BalloonCore/UnifiedHoopEnergy.swift'
s=open(p).read()

s = s.replace('''    /// 当前位置下的逐顶点站点读数。
    public struct Sample: Sendable {
        /// 当前半径r_i，m（无站点为0）。
        public var radius: [Double]
        /// 径向单位向量e_i（无站点为零向量）。
        public var direction: [Vector2]
        public var valid: [Bool]
        public var fits: [Fit]
    }''',
'''    /// 当前位置下的逐顶点站点读数。`medial`是这一次拟合搬过来的中轴点，
    /// 体积与深度的**解析导数都以它为冻结量**，所以它必须能被外部单独拿去做有限差分。
    public struct Sample: Sendable {
        /// 当前中轴点m_i（无站点为零向量）。
        public var medial: [Vector2]
        /// 当前半径r_i，m（无站点为0）。
        public var radius: [Double]
        /// 径向单位向量e_i（无站点为零向量）。
        public var direction: [Vector2]
        public var valid: [Bool]
        public var fits: [Fit]
    }''')

s = s.replace('''    public func sample(_ x: [Vector2]) -> Sample {
        let f = fits(x)
        var radius = [Double](repeating: 0, count: vertexCount)
        var direction = [Vector2](repeating: .zero, count: vertexCount)
        var valid = [Bool](repeating: false, count: vertexCount)
        for s in stations {
            let m = f[s.cluster].map(s.restMedial)
            let d = x[s.center] - m
            let r = d.length
            if r < 1e-12 { continue }
            radius[s.center] = r
            direction[s.center] = d * (1.0 / r)
            valid[s.center] = true
        }
        return Sample(radius: radius, direction: direction, valid: valid, fits: f)
    }''',
'''    public func sample(_ x: [Vector2]) -> Sample {
        let f = fits(x)
        var medial = [Vector2](repeating: .zero, count: vertexCount)
        var radius = [Double](repeating: 0, count: vertexCount)
        var direction = [Vector2](repeating: .zero, count: vertexCount)
        var valid = [Bool](repeating: false, count: vertexCount)
        for s in stations {
            let m = f[s.cluster].map(s.restMedial)
            let d = x[s.center] - m
            let r = d.length
            if r < 1e-12 { continue }
            medial[s.center] = m
            radius[s.center] = r
            direction[s.center] = d * (1.0 / r)
            valid[s.center] = true
        }
        return Sample(medial: medial, radius: radius, direction: direction, valid: valid, fits: f)
    }''')

s = s.replace('''    /// 旋转体体积`V = ½·Σ pi·r_i²·Dz_i`，只对`members`求和，m³。
    public func volume(_ x: [Vector2], sample: Sample, members: [Int]) -> Double {
        var total = 0.0
        for i in members where sample.valid[i] {
            let c = (x[nextVertex[i]] - x[prevVertex[i]]) * 0.5
            let e = sample.direction[i]
            let t = Vector2(x: -e.y, y: e.x)
            let r = sample.radius[i]
            total += r * r * abs(c.x * t.x + c.y * t.y)
        }
        return 0.5 * Double.pi * total
    }''',
'''    /// 旋转体体积`V = ½·Σ pi·r_i²·Dz_i`，只对`members`求和，m³。
    /// `medial`是冻结的中轴点；`r_i`与`e_i`都由当前位置与它现算，所以这个函数对`x`的导数
    /// 恰好就是`addVolumeGradient`给的那一个（有限差分可以直接核对）。
    public func volume(_ x: [Vector2], medial: [Vector2], valid: [Bool], members: [Int]) -> Double {
        var total = 0.0
        for i in members where valid[i] {
            let d = x[i] - medial[i]
            let r = d.length
            if r < 1e-12 { continue }
            let e = d * (1.0 / r)
            let c = (x[nextVertex[i]] - x[prevVertex[i]]) * 0.5
            let t = Vector2(x: -e.y, y: e.x)
            total += r * r * abs(c.x * t.x + c.y * t.y)
        }
        return 0.5 * Double.pi * total
    }

    /// 便捷重载：用一次`sample`的中轴点。
    @inline(__always)
    public func volume(_ x: [Vector2], sample: Sample, members: [Int]) -> Double {
        volume(x, medial: sample.medial, valid: sample.valid, members: members)
    }''')

s = s.replace('''    public func addVolumeGradient(_ x: [Vector2], sample: Sample, members: [Int],
                                  into out: inout [Vector2]) {
        let half = 0.5 * Double.pi
        for i in members where sample.valid[i] {
            let c = (x[nextVertex[i]] - x[prevVertex[i]]) * 0.5
            let e = sample.direction[i]
            let t = Vector2(x: -e.y, y: e.x)
            let r = sample.radius[i]''',
'''    public func addVolumeGradient(_ x: [Vector2], medial: [Vector2], valid: [Bool], members: [Int],
                                  into out: inout [Vector2]) {
        let half = 0.5 * Double.pi
        for i in members where valid[i] {
            let d = x[i] - medial[i]
            let r = d.length
            if r < 1e-12 { continue }
            let e = d * (1.0 / r)
            let c = (x[nextVertex[i]] - x[prevVertex[i]]) * 0.5
            let t = Vector2(x: -e.y, y: e.x)''')

s = s.replace('''            out[nextVertex[i]] = out[nextVertex[i]] + t * w
            out[prevVertex[i]] = out[prevVertex[i]] - t * w
        }
    }''',
'''            out[nextVertex[i]] = out[nextVertex[i]] + t * w
            out[prevVertex[i]] = out[prevVertex[i]] - t * w
        }
    }

    /// 便捷重载：用一次`sample`的中轴点。
    @inline(__always)
    public func addVolumeGradient(_ x: [Vector2], sample: Sample, members: [Int],
                                  into out: inout [Vector2]) {
        addVolumeGradient(x, medial: sample.medial, valid: sample.valid, members: members, into: &out)
    }''')
open(p,'w').write(s)
print("geo ok")

p='Tests/BalloonCoreTests/UnifiedEnergyTests.swift'
s=open(p).read()
s = s.replace('''            let sample = geometry.sample(x)
            var grad = [Vector2](repeating: .zero, count: x.count)
            geometry.addVolumeGradient(x, sample: sample, members: members, into: &grad)''',
'''            let sample = geometry.sample(x)
            let medial = sample.medial, valid = sample.valid
            var grad = [Vector2](repeating: .zero, count: x.count)
            geometry.addVolumeGradient(x, medial: medial, valid: valid, members: members, into: &grad)''')
s = s.replace('''                    let plus = geometry.volume(probe, sample: sample, members: members)''',
'''                    let plus = geometry.volume(probe, medial: medial, valid: valid, members: members)''')
s = s.replace('''                    let minus = geometry.volume(probe, sample: sample, members: members)''',
'''                    let minus = geometry.volume(probe, medial: medial, valid: valid, members: members)''')
open(p,'w').write(s)
print("test ok")
