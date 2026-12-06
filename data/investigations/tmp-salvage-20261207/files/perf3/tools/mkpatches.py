import os
P3=os.path.expandvars("$TMPDIR/balloonspace-claude/perf3")
base=open(P3+"/patches/FDH.ae66b163.swift").read().split("\n")
new=open(P3+"/patches/components-new.swift.txt").read().rstrip("\n").split("\n")
ref=open(P3+"/patches/ref-components.txt").read().rstrip("\n").split("\n")
# lines 455..503 (1-based) are components()
assert base[454].lstrip().startswith("static func components(") and base[502]=="    }" and base[503]=="}"
committed=base[:454]+new+base[503:]
open(P3+"/patches/FDH.components-new.swift","w").write("\n".join(committed))
sweep=[new[0].replace("static func components(","static func componentsSweep(")]+new[1:]
wrapper='''    static func components(_ p:[HydroPoint],_ loops:[[Int]],_ ceiling:Double?) throws -> Int {  // P3-TEMP
        guard P3XCheck.on else { return try componentsSweep(p, loops, ceiling) }  // P3-TEMP
        let got = P3XCheck.outcome { try componentsSweep(p, loops, ceiling) }, want = P3XCheck.outcome { try P3XCheck.reference(p, loops, ceiling) }  // P3-TEMP
        P3XCheck.record(want, got, ceiling == nil ? "whole" : (ceiling! >= 0 ? "wet" : "dry"), loops.reduce(0) { $0 + $1.count })  // P3-TEMP
        if case .refused(let r) = got { throw r }  // P3-TEMP
        if case .count(let n) = got { return n }  // P3-TEMP
        fatalError("P3XCheck: unexpected error")  // P3-TEMP
    }  // P3-TEMP'''.split("\n")
refbody=[ref[0].replace("static func referenceComponents(","static func reference(")]+ref[1:]
instr='''// P3-INSTR-BEGIN (temporary, never committed): BS_P3_XCHECK=1 compares every components() call with the full scan.
enum P3XCheck {
    static let on = ProcessInfo.processInfo.environment["BS_P3_XCHECK"] == "1"
    static let lock = NSLock()
    nonisolated(unsafe) static var counts: [String: Int] = [:]
    nonisolated(unsafe) static var registered = false
    enum Outcome: Equatable { case count(Int), refused(HydrostaticRefusal), failed(String) }
    static func outcome(_ body: () throws -> Int) -> Outcome {
        do { return .count(try body()) } catch let r as HydrostaticRefusal { return .refused(r) } catch { return .failed("\\(error)") }
    }
    static func record(_ want: Outcome, _ got: Outcome, _ kind: String, _ edges: Int) {
        lock.lock()
        if !registered { registered = true; atexit { P3XCheck.lock.lock(); FileHandle.standardError.write("[p3xcheck] \\(P3XCheck.counts.sorted { $0.key < $1.key })\\n".data(using: .utf8)!); P3XCheck.lock.unlock() } }
        let label: String
        switch want { case .count(let n): label = n >= 3 ? "3+" : "\\(n)"; case .refused(let r): label = "\\(r)"; case .failed: label = "error" }
        counts[want == got ? "same \\(kind) \\(label)" : "DIFF", default: 0] += 1
        counts["edges>=100", default: 0] += edges >= 100 ? 1 : 0
        lock.unlock()
        precondition(want == got, "P3XCheck mismatch: scan \\(want) sweep \\(got)")
    }
'''.split("\n")+["    "+l if l else l for l in refbody]+["}","// P3-INSTR-END"]
xcheck=base[:454]+wrapper+sweep+base[503:]
xs="\n".join(xcheck).rstrip("\n")+"\n\n"+"\n".join(instr)+"\n"
open(P3+"/patches/FDH.components-xcheck.swift","w").write(xs)
print(len(committed),len(xcheck))
