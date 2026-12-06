# audit-patch.py <test file>: add stored-vs-actual contact velocity sums to WaterSleepDiagTests.StageAudit
import sys
p = sys.argv[1]
s = open(p).read()
old = '''        var fC = 0.0, fN = 0.0, fCy = 0.0, nContact = 0.0, kickC = 0.0'''
new = '''        var fC = 0.0, fN = 0.0, fCy = 0.0, nContact = 0.0, kickC = 0.0
        var lastX0: [Vector2] = []
        var vSum = (cStored: 0.0, cActual: 0.0, fStored: 0.0, fActual: 0.0, cM: 0.0, fM: 0.0, n: 0)
        var stageSlide: [String: Double] = [:]
        var lastCX = 0.0'''
assert old in s; s = s.replace(old, new)
old = '''            if stored {
                contact = Set(b.positions.indices.filter { b.positions[$0].y < 1e-3 })'''
new = '''            if stored {
                let xs = b.positions, ms = b.masses
                if lastX0.count == xs.count {
                    let cs = Set(xs.indices.filter { xs[$0].y < 1e-3 })
                    for i in xs.indices {
                        let actual = (xs[i].x - lastX0[i].x) * 240
                        if cs.contains(i) { vSum.cStored += ms[i] * b.velocities[i].x; vSum.cActual += ms[i] * actual; vSum.cM += ms[i] }
                        else { vSum.fStored += ms[i] * b.velocities[i].x; vSum.fActual += ms[i] * actual; vSum.fM += ms[i] }
                    }
                    vSum.n += 1
                }
                lastX0 = xs
                contact = Set(b.positions.indices.filter { b.positions[$0].y < 1e-3 })'''
assert old in s; s = s.replace(old, new)
# per stage mean x displacement of contact vertices (position, not momentum)
old = '''            rows.append("\\(substep),\\(name),'''
new = '''            if !contact.isEmpty {
                var cx = 0.0; for i in contact { cx += b.positions[i].x }; cx /= Double(contact.count)
                if substep > 0 && !(stored && substep == 1) { stageSlide[name, default: 0] += cx - lastCX }
                lastCX = cx
            }
            rows.append("\\(substep),\\(name),'''
assert old in s; s = s.replace(old, new)
old = '''        out += String(format: "\\n  hydro on contact vertices'''
new = '''        let vs = audit.vSum
        out += String(format: "\\n  contact vx stored %+.3f mm/s actual %+.3f mm/s; free vx stored %+.3f actual %+.3f mm/s (%d substeps)",
                      vs.cStored / max(vs.cM, 1e-12) * 1e3, vs.cActual / max(vs.cM, 1e-12) * 1e3,
                      vs.fStored / max(vs.fM, 1e-12) * 1e3, vs.fActual / max(vs.fM, 1e-12) * 1e3, vs.n)
        for n in audit.names { if let d = audit.stageSlide[n] { out += String(format: "\\n    slide %@ %+.3f um/substep", n as NSString, d * 1e6 / Double(max(audit.substep, 1))) } }
        out += String(format: "\\n  hydro on contact vertices'''
assert old in s; s = s.replace(old, new)
open(p, 'w').write(s)
print("patched")
