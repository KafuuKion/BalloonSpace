import AppKit
import Darwin

// Keep each sparse solve deterministic and avoid nested library parallelism.
// Independent contact islands have their own bounded worker lanes in 2.1.
setenv("VECLIB_MAXIMUM_THREADS", "1", 1)

do {
    try LiquidReleaseBootstrap.prepare()
    // Acquire the existing stable lease before allocating a run directory.
    try NC7StableCheckpoint.prepare(root: LiquidReleaseBootstrap.stateRoot)
    try LiquidReleaseBootstrap.prepareRun()
}
catch {
    let reason = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    fputs("BalloonSpace could not start: \(reason)\n", stderr)
    if !LiquidReleaseBootstrap.isHeadless {
        NSApplication.shared.setActivationPolicy(.regular)
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = L("BalloonSpace 无法启动")
        alert.informativeText = reason
        alert.runModal()
    }
    exit(EXIT_FAILURE)
}

// Stored records this build could not read were kept under another name or
// had single fields reset; launch continues with defaults and says so.
if !LiquidReleaseBootstrap.isHeadless, !NC7StableCheckpoint.startupNotices.isEmpty {
    NSApplication.shared.setActivationPolicy(.regular)
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = L("部分已保存的数据无法读取")
    alert.informativeText = L("应用已用默认值继续启动，原文件已保留，没有删除。") + "\n\n"
        + NC7StableCheckpoint.startupNotices.joined(separator: "\n") + "\n\n" + NC7StableCheckpoint.rootURL.path
    alert.addButton(withTitle: L("继续"))
    alert.addButton(withTitle: L("在 Finder 中显示"))
    if alert.runModal() == .alertSecondButtonReturn {
        NSWorkspace.shared.activateFileViewerSelecting([NC7StableCheckpoint.rootURL])
    }
}
// The user has been told (alert, or stderr when headless): store the repaired
// settings once so the notice does not return on every launch.
NC7StableCheckpoint.persistRepairedSettingsAfterNotice()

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
