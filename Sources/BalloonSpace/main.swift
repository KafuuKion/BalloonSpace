import AppKit
import Darwin

// Keep each sparse solve deterministic and avoid nested library parallelism.
// Independent contact islands have their own bounded worker lanes in 2.1.
setenv("VECLIB_MAXIMUM_THREADS", "1", 1)

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
