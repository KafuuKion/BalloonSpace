import Foundation
import Dispatch
// Wall cost of one concurrentPerform(20) with ~W us of work per iteration, versus doing the same work serially.
func spin(_ us: Double) -> Double { var x = 1.0; let n = Int(us * 300); for i in 0..<n { x = x * 1.0000001 + Double(i & 7) * 1e-9 }; return x }
let work = Double(CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "13")!
let reps = 400
var sink = 0.0
// calibrate
var t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
for _ in 0..<200 { sink += spin(work) }
let perIt = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t0) / 200 / 1000
var walls: [Double] = []
for _ in 0..<reps {
    let a = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    var out = [Double](repeating: 0, count: 20)
    out.withUnsafeMutableBufferPointer { o in DispatchQueue.concurrentPerform(iterations: 20) { k in o[k] = spin(work) } }
    sink += out.reduce(0, +)
    walls.append(Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - a) / 1000)
    // a serial gap like the substep's serial sections
    sink += spin(300)
}
walls.sort()
print(String(format: "work/iter %.1f us (serial 20x = %.0f us); concurrentPerform(20) wall median %.0f us, p90 %.0f us", perIt, perIt * 20, walls[reps/2], walls[reps*9/10]))
if sink == 42 { print(sink) }
