import AppKit
import Darwin

// Keep each sparse solve deterministic and avoid nested library parallelism.
// Independent contact islands have their own bounded worker lanes in 2.1.
setenv("VECLIB_MAXIMUM_THREADS", "1", 1)

#if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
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
#else
// Authenticate and isolate the optional 1.x route before App singletons.
NC7OrdinaryAppCandidate.prepareOrExit()
#endif

// Acquire before constructing AppDelegate or any eager settings/world/IPC singleton.
// Keep the descriptor open for the process lifetime. Never unlink the lock file.
let candidateInstanceFD: Int32 = {
    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
    // The early stable descriptor lease already holds the process lock.
    return -1
    #else
    guard NC7OrdinaryAppCandidate.selected else { return -1 }
    let root = NC7OrdinaryAppCandidate.supportDirectory
    // Reject pre-existing aliases before opening any candidate state. Ancestors may
    // be owned by root; every existing entry within our root must belong to this user.
    func requireOwnedUnaliased(_ path: String, allowRootOwner: Bool, allowMissing: Bool = false) {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            if allowMissing && errno == ENOENT { return }
            fputs("Cannot inspect candidate state path.\n", stderr); exit(EXIT_FAILURE)
        }
        let kind = info.st_mode & mode_t(S_IFMT)
        guard kind == mode_t(S_IFDIR) || kind == mode_t(S_IFREG) || kind == mode_t(S_IFSOCK),
              info.st_uid == getuid() || (allowRootOwner && info.st_uid == 0),
              kind != mode_t(S_IFREG) || info.st_nlink == 1 else {
            fputs("Candidate state aliases or ownership are unsafe.\n", stderr); exit(EXIT_FAILURE)
        }
    }
    let ownedRoots = [root, DisplayDiagnostics.logDirectory]
    for ownedRoot in ownedRoots {
      var ancestor = ownedRoot
      while true {
        requireOwnedUnaliased(ancestor.path, allowRootOwner: true, allowMissing: true)
        if ancestor.path == "/" { break }
        ancestor.deleteLastPathComponent()
      }
      do { try FileManager.default.createDirectory(at: ownedRoot, withIntermediateDirectories: true) }
      catch { fputs("Cannot create candidate state directory.\n", stderr); exit(EXIT_FAILURE) }
      requireOwnedUnaliased(ownedRoot.path, allowRootOwner: false)
    }
    let path = root.appendingPathComponent("instance.lock").path
    requireOwnedUnaliased(path, allowRootOwner: false, allowMissing: true)
    let fd = open(path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
    guard fd >= 0 else { fputs("Cannot open candidate instance lock.\n", stderr); exit(EXIT_FAILURE) }
    var lockInfo = stat()
    guard fstat(fd, &lockInfo) == 0, lockInfo.st_uid == getuid(), lockInfo.st_nlink == 1,
          (lockInfo.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
        close(fd)
        fputs("Candidate instance lock aliases or ownership are unsafe.\n", stderr)
        exit(EXIT_FAILURE)
    }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
        close(fd)
        fputs("Candidate already running, or instance lock unavailable.\n", stderr)
        exit(EXIT_FAILURE)
    }
    var inspectionFailed = false
    for ownedRoot in ownedRoots {
    guard let entries = FileManager.default.enumerator(at: ownedRoot, includingPropertiesForKeys: nil,
        options: [], errorHandler: { _, _ in inspectionFailed = true; return false }) else {
        fputs("Cannot inspect candidate state directory.\n", stderr); exit(EXIT_FAILURE)
    }
    for case let entry as URL in entries {
        requireOwnedUnaliased(entry.path, allowRootOwner: false)
    }
    }
    guard !inspectionFailed else {
        fputs("Cannot inspect candidate state directory.\n", stderr); exit(EXIT_FAILURE)
    }
    return fd
    #endif
}()

_ = candidateInstanceFD
let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
#if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
application.setActivationPolicy(LiquidReleaseBootstrap.isHeadless ? .prohibited : .regular)
#else
application.setActivationPolicy(.regular)
#endif
application.run()

#if BALLOONSPACE_NC7_ORDINARY1X_DAILY && (!BALLOONSPACE_R141_INTERACTIVE_CANDIDATE || BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE)
do {
    #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
    try LiquidReleaseBootstrap.closeStorageIfNeeded()
    #else
    try NC7StableCheckpoint.closeAfterDrain()
    #endif
}
catch { fputs("Stable close/flush failed: \(error)\n", stderr); exit(EXIT_FAILURE) }
#endif
