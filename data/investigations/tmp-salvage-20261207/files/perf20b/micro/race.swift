import Foundation
final class Box { var v = 0 }
let b = Box()
DispatchQueue.concurrentPerform(iterations: 8) { k in for _ in 0..<1000 { b.v += k } }
print("race demo", b.v)
