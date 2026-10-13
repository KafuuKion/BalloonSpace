import BalloonWorld2
import Foundation
do { try BoundaryPrototypeDriver.run() }
catch { fputs("boundaryprobe rejected: \(error)\n", stderr); exit(2) }
