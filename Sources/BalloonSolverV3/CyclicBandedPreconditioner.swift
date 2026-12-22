import Foundation

/// Pre-allocated O(N * bw^2) Arrow-Bordered Cyclic-Banded LDL^T factorization for one closed polygon loop.
/// Reorders wrap/knot vertices into a small trailing border (`border = 12` DOFs for outer loop with 6-vertex knot,
/// `border = 8` DOFs for pure hole loops), keeping the remaining `nIn = 2N - border` interior DOFs strictly banded (`bw = 5`).
/// Performs zero heap allocations during `reset()`, `addBlock2x2(...)`, `factorize()`, and `solve(...)`.
public struct ArrowBorderedCyclicLDL: Sendable {
    public let loopStart: Int
    public let loopCount: Int
    public let dofCount: Int
    public let bw: Int
    public let border: Int
    public let nIn: Int

    /// Permuted global vertex index for each local vertex slot `0..<loopCount`.
    public let localToGlobalVertex: [Int]
    /// Inverse mapping from loop-local vertex `0..<loopCount` -> permuted local vertex `0..<loopCount`.
    public let origToPermVertex: [Int]

    // Compact factorization buffers
    private var lBand: [Double]   // (bw + 1) * nIn, column-major: lBand[offset * nIn + j] where offset = i - j
    private var dDiag: [Double]   // nIn
    private var bMat: [Double]    // nIn * border (row-major: bMat[row * border + col])
    private var cMat: [Double]    // border * border
    private var wMat: [Double]    // nIn * border
    private var lSchur: [Double]  // border * border (lower Cholesky factor of Schur complement)

    // Scratch buffers for solve (zero allocation)
    private var z1: [Double]
    private var rhs2: [Double]
    private var y2: [Double]
    private var x2: [Double]
    private var colBuf: [Double]

    public init(loopStart: Int, loopCount: Int, borderVertices: Int = 6, bw: Int = 5) {
        self.loopStart = loopStart
        self.loopCount = loopCount
        self.dofCount = 2 * loopCount
        self.bw = bw
        let bVerts = min(borderVertices, max(2, loopCount - 2))
        self.border = 2 * bVerts
        self.nIn = self.dofCount - self.border

        // Put trailing wrap/knot vertices [loopCount - leftB ... loopCount - 1, 0 ... rightB - 1] in the border.
        let rightB = bVerts / 2
        let leftB = bVerts - rightB
        var l2g = [Int](repeating: 0, count: loopCount)
        var o2p = [Int](repeating: 0, count: loopCount)
        var slot = 0
        for v in rightB..<(loopCount - leftB) {
            l2g[slot] = loopStart + v
            o2p[v] = slot
            slot += 1
        }
        for v in (loopCount - leftB)..<loopCount {
            l2g[slot] = loopStart + v
            o2p[v] = slot
            slot += 1
        }
        for v in 0..<rightB {
            l2g[slot] = loopStart + v
            o2p[v] = slot
            slot += 1
        }
        self.localToGlobalVertex = l2g
        self.origToPermVertex = o2p

        self.lBand = [Double](repeating: 0.0, count: (bw + 1) * max(1, nIn))
        self.dDiag = [Double](repeating: 1.0, count: max(1, nIn))
        self.bMat = [Double](repeating: 0.0, count: max(1, nIn * border))
        self.cMat = [Double](repeating: 0.0, count: border * border)
        self.wMat = [Double](repeating: 0.0, count: max(1, nIn * border))
        self.lSchur = [Double](repeating: 0.0, count: border * border)

        self.z1 = [Double](repeating: 0.0, count: max(1, nIn))
        self.rhs2 = [Double](repeating: 0.0, count: border)
        self.y2 = [Double](repeating: 0.0, count: border)
        self.x2 = [Double](repeating: 0.0, count: border)
        self.colBuf = [Double](repeating: 0.0, count: max(1, nIn))
    }

    public mutating func reset(regularization: Double = 1e-8) {
        for i in 0..<lBand.count { lBand[i] = 0.0 }
        for i in 0..<bMat.count { bMat[i] = 0.0 }
        for i in 0..<cMat.count { cMat[i] = 0.0 }
        for j in 0..<nIn { lBand[j] = regularization }
        for j in 0..<border { cMat[j * border + j] = regularization }
    }

    /// Accumulates a 2x2 symmetric block into global vertex pair `(gi, gj)` (both must belong to this loop).
    @inline(__always)
    public mutating func addBlock2x2(
        globalI: Int,
        globalJ: Int,
        k00: Double,
        k01: Double,
        k10: Double,
        k11: Double
    ) {
        let li = origToPermVertex[globalI - loopStart]
        let lj = origToPermVertex[globalJ - loopStart]
        let ri = 2 * li
        let rj = 2 * lj
        addEntry(ri, rj, k00)
        addEntry(ri, rj + 1, k01)
        addEntry(ri + 1, rj, k10)
        addEntry(ri + 1, rj + 1, k11)
    }

    @inline(__always)
    private mutating func addEntry(_ r: Int, _ c: Int, _ val: Double) {
        if r < nIn && c < nIn {
            if r >= c {
                let offset = r - c
                if offset <= bw {
                    lBand[offset * nIn + c] += val
                }
            }
        } else if r < nIn && c >= nIn {
            bMat[r * border + (c - nIn)] += val
        } else if r >= nIn && c >= nIn {
            let rr = r - nIn
            let cc = c - nIn
            cMat[rr * border + cc] += val
        }
    }

    public mutating func factorize() {
        // 1. Banded LDL^T on interior [0..<nIn]
        if nIn > 0 {
            for j in 0..<nIn {
                let dj = max(lBand[j], 1e-12)
                dDiag[j] = dj
                lBand[j] = 1.0
                let iMax = min(nIn, j + bw + 1)
                let invDj = 1.0 / dj
                for i in (j + 1)..<iMax {
                    lBand[(i - j) * nIn + j] *= invDj
                }
                for k in (j + 1)..<iMax {
                    let lk = lBand[(k - j) * nIn + j] * dj
                    for i in k..<iMax {
                        lBand[(i - k) * nIn + k] -= lBand[(i - j) * nIn + j] * lk
                    }
                }
            }

            // 2. Solve A * W[:, col] = B[:, col]
            for col in 0..<border {
                for i in 0..<nIn { colBuf[i] = bMat[i * border + col] }
                solveBandInPlace(&colBuf)
                for i in 0..<nIn { wMat[i * border + col] = colBuf[i] }
            }
        }

        // 3. Schur complement S = C - B^T W, Cholesky S = L_schur L_schur^T
        for r in 0..<border {
            for c in 0...r {
                var s = 0.5 * (cMat[r * border + c] + cMat[c * border + r])
                if nIn > 0 {
                    var btW = 0.0
                    for i in 0..<nIn {
                        btW += bMat[i * border + r] * wMat[i * border + c]
                    }
                    s -= btW
                }
                lSchur[r * border + c] = s
                lSchur[c * border + r] = s
            }
        }
        for j in 0..<border {
            var sum = lSchur[j * border + j]
            for k in 0..<j { sum -= lSchur[j * border + k] * lSchur[j * border + k] }
            let diag = sqrt(max(sum, 1e-12))
            lSchur[j * border + j] = diag
            let invDiag = 1.0 / diag
            for i in (j + 1)..<border {
                var s = lSchur[i * border + j]
                for k in 0..<j { s -= lSchur[i * border + k] * lSchur[j * border + k] }
                lSchur[i * border + j] = s * invDiag
            }
        }
    }

    @inline(__always)
    private func solveBandInPlace(_ y: inout [Double]) {
        guard nIn > 0 else { return }
        for j in 0..<nIn {
            let yj = y[j]
            let iMax = min(nIn, j + bw + 1)
            for i in (j + 1)..<iMax {
                y[i] -= lBand[(i - j) * nIn + j] * yj
            }
        }
        for j in 0..<nIn { y[j] /= dDiag[j] }
        for j in stride(from: nIn - 1, through: 0, by: -1) {
            let iMax = min(nIn, j + bw + 1)
            var s = y[j]
            for i in (j + 1)..<iMax {
                s -= lBand[(i - j) * nIn + j] * y[i]
            }
            y[j] = s
        }
    }

    /// Applies `out = H_loop^{-1} * rhs` in global DOF coordinates (`SIMD2<Double>` array at `offset`...`offset + loopCount`).
    public mutating func solveInto(
        rhs: [SIMD2<Double>],
        rhsOffset: Int,
        out: inout [SIMD2<Double>],
        outOffset: Int
    ) {
        for slot in 0..<loopCount {
            let gIdx = localToGlobalVertex[slot] - loopStart + rhsOffset
            let p = rhs[gIdx]
            let l2 = 2 * slot
            if l2 < nIn {
                z1[l2] = p.x
                z1[l2 + 1] = p.y
            } else {
                rhs2[l2 - nIn] = p.x
                rhs2[l2 + 1 - nIn] = p.y
            }
        }

        solveBandInPlace(&z1)

        for col in 0..<border {
            var s = rhs2[col]
            if nIn > 0 {
                for i in 0..<nIn { s -= bMat[i * border + col] * z1[i] }
            }
            rhs2[col] = s
        }

        // Forward / back solve L_schur * L_schur^T * x2 = rhs2
        for i in 0..<border {
            var s = rhs2[i]
            for k in 0..<i { s -= lSchur[i * border + k] * y2[k] }
            y2[i] = s / lSchur[i * border + i]
        }
        for i in stride(from: border - 1, through: 0, by: -1) {
            var s = y2[i]
            for k in (i + 1)..<border { s -= lSchur[k * border + i] * x2[k] }
            x2[i] = s / lSchur[i * border + i]
        }

        if nIn > 0 {
            for i in 0..<nIn {
                var s = z1[i]
                for col in 0..<border { s -= wMat[i * border + col] * x2[col] }
                z1[i] = s
            }
        }

        for slot in 0..<loopCount {
            let gIdx = localToGlobalVertex[slot] - loopStart + outOffset
            let l2 = 2 * slot
            if l2 < nIn {
                out[gIdx] = SIMD2(z1[l2], z1[l2 + 1])
            } else {
                out[gIdx] = SIMD2(x2[l2 - nIn], x2[l2 + 1 - nIn])
            }
        }
    }
}

/// Pre-allocated scratch buffers for matrix-free Preconditioned Conjugate Gradient.
public struct PCGScratch: Sendable {
    public var r: [SIMD2<Double>] = []
    public var z: [SIMD2<Double>] = []
    public var p: [SIMD2<Double>] = []
    public var ap: [SIMD2<Double>] = []

    public init() {}

    public mutating func ensureCount(_ n: Int) {
        if r.count != n {
            r = [SIMD2<Double>](repeating: .zero, count: n)
            z = [SIMD2<Double>](repeating: .zero, count: n)
            p = [SIMD2<Double>](repeating: .zero, count: n)
            ap = [SIMD2<Double>](repeating: .zero, count: n)
        }
    }
}

@inline(__always)
public func dotSIMD2(_ a: [SIMD2<Double>], _ b: [SIMD2<Double>]) -> Double {
    var s = 0.0
    for i in 0..<a.count { s += a[i].x * b[i].x + a[i].y * b[i].y }
    return s
}

/// Zero-allocation Matrix-Free Preconditioned Conjugate Gradient solver.
public func solvePCG(
    scratch: inout PCGScratch,
    rhs: [SIMD2<Double>],
    outX: inout [SIMD2<Double>],
    tol: Double = 1e-7,
    maxIterations: Int = 12,
    applyPreconditioner: (_ r: [SIMD2<Double>], _ z: inout [SIMD2<Double>]) -> Void,
    applyMatrix: (_ v: [SIMD2<Double>], _ av: inout [SIMD2<Double>]) -> Void
) -> Int {
    let n = rhs.count
    scratch.ensureCount(n)
    for i in 0..<n {
        outX[i] = .zero
        scratch.r[i] = rhs[i]
    }
    applyPreconditioner(scratch.r, &scratch.z)
    for i in 0..<n { scratch.p[i] = scratch.z[i] }

    var rz = dotSIMD2(scratch.r, scratch.z)
    let rhsNorm = max(sqrt(dotSIMD2(rhs, rhs)), 1e-12)
    let tol2 = (tol * rhsNorm) * (tol * rhsNorm)

    var iters = 0
    for it in 0..<maxIterations {
        iters = it + 1
        applyMatrix(scratch.p, &scratch.ap)
        let pAp = dotSIMD2(scratch.p, scratch.ap)
        if pAp <= 1e-18 { break }
        let alpha = rz / pAp
        for i in 0..<n {
            outX[i] += alpha * scratch.p[i]
            scratch.r[i] -= alpha * scratch.ap[i]
        }
        let rr = dotSIMD2(scratch.r, scratch.r)
        if rr <= tol2 { break }
        applyPreconditioner(scratch.r, &scratch.z)
        let rzNew = dotSIMD2(scratch.r, scratch.z)
        let beta = rzNew / max(rz, 1e-18)
        for i in 0..<n {
            scratch.p[i] = scratch.z[i] + beta * scratch.p[i]
        }
        rz = rzNew
    }
    return iters
}
