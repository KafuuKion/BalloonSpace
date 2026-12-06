let a = CommandLine.arguments
let f = loadRL(a[1])
var k = 2
while k + 1 < a.count { probeCase(f, Int(a[k])!, Int(a[k + 1])!); k += 2 }
