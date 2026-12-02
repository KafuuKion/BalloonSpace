import AppKit
import Darwin

// Keep each sparse solve deterministic and avoid nested library parallelism.
// Independent contact islands have their own bounded worker lanes in 2.1.
setenv("VECLIB_MAXIMUM_THREADS", "1", 1)

do {
    try LiquidReleaseBootstrap.prepare()
    // Acquire the existing stable lease before allocating a run directory.
    NC7OrdinaryAppCandidate.prepareOrExit()
    try LiquidReleaseBootstrap.prepareRun()
}
catch {
    fputs("BalloonSpace could not prepare its private data directory: \(error)\n", stderr)
    if !LiquidReleaseBootstrap.isHeadless {
        NSApplication.shared.setActivationPolicy(.regular)
        NSAlert(error: error).runModal()
    }
    exit(EXIT_FAILURE)
}

// Acquire before constructing AppDelegate or any eager settings/world/IPC singleton.
// Keep the descriptor open for the process lifetime. Never unlink the lock file.
let candidateInstanceFD: Int32 = {
    // The early stable descriptor lease already holds the process lock.
    return -1
}()

_ = candidateInstanceFD
let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(LiquidReleaseBootstrap.isHeadless ? .prohibited : .regular)
application.run()

do {
    try LiquidReleaseBootstrap.closeStorageIfNeeded()
}
catch { fputs("Stable close/flush failed: \(error)\n", stderr); exit(EXIT_FAILURE) }
