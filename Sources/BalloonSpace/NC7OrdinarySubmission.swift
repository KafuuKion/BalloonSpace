#if BALLOONSPACE_NC7_ORDINARY1X_DAILY
import Foundation
import BalloonCore

/// Shared production/fixture submission path, after actual App placement normalization.
enum NC7OrdinarySubmission {
    struct Prepared {
        var commands: [WorldCommand]
        var batch: Ordinary1xBirthBatch?
    }
    static func prepare(_ normalized: [WorldCommand], revision: UInt64,
                        reset: Bool = false, replacementArchive: Bool = false,
                        forceBirthBatch: Bool = false) -> Prepared {
        let requests = normalized.filter { command in
            switch command { case .positionedBirth, .restoreBalloon: return true; default: return false }
        }
        let archive = requests.contains { if case .restoreBalloon = $0 { return true }; return false }
        guard !requests.isEmpty || forceBirthBatch || reset || replacementArchive else {
            return Prepared(commands: normalized + [.ordinaryCommandFence(revision: revision)], batch: nil)
        }
        let purpose: Ordinary1xBirthBatch.Purpose = reset ? .reset : (archive || replacementArchive) ? .archive : .birth
        let replaceAll = reset || replacementArchive
        let batch = Ordinary1xBirthBatch(revision: revision, purpose: purpose, requestedCount: requests.count, replaceAll: replaceAll)
        // Core owns retirement after preflight. Old App IDs may lag unpublished bodies.
        let body = replaceAll ? normalized.filter { if case .removeBalloon = $0 { return false }; return true } : normalized
        return Prepared(commands: [.ordinaryBeginBirthBatch(batch)] + body + [.ordinaryCommandFence(revision: revision)], batch: batch)
    }
}
#endif
