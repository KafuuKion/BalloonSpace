import AppKit
import BalloonCore
import CoreGraphics

final class WindowTracker {
    var onUpdate: (([WindowObstacle]) -> Void)?

    private var timer: Timer?
    private var previousFrames: [Int: BoardRect] = [:]
    private var previousSampleTime = ProcessInfo.processInfo.systemUptime
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = max(now - previousSampleTime, 0.001)
        previousSampleTime = now

        guard let rawWindows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return
        }

        let mainScreenTop = NSScreen.screens.first(where: { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return false
            }
            return CGDirectDisplayID(number.uint32Value) == CGMainDisplayID()
        })?.frame.maxY ?? NSScreen.main?.frame.maxY ?? 0

        var nextFrames: [Int: BoardRect] = [:]
        var obstacles: [WindowObstacle] = []

        for info in rawWindows {
            guard
                (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                let ownerPID = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                ownerPID != ownPID,
                let windowID = (info[kCGWindowNumber as String] as? NSNumber)?.intValue,
                let boundsDictionary = info[kCGWindowBounds as String] as? [String: Any],
                let cgBounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary),
                cgBounds.width >= 48,
                cgBounds.height >= 48,
                (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0.01
            else {
                continue
            }

            let frame = BoardRect(
                x: cgBounds.minX,
                y: mainScreenTop - cgBounds.maxY,
                width: cgBounds.width,
                height: cgBounds.height
            )
            let velocity: Vector2
            if let previous = previousFrames[windowID] {
                velocity = Vector2(
                    x: ((frame.center.x - previous.center.x) / elapsed).clamped(to: -3_000 ... 3_000),
                    y: ((frame.center.y - previous.center.y) / elapsed).clamped(to: -3_000 ... 3_000)
                )
            } else {
                velocity = .zero
            }

            nextFrames[windowID] = frame
            obstacles.append(WindowObstacle(id: windowID, frame: frame, velocity: velocity))
        }

        previousFrames = nextFrames
        onUpdate?(obstacles)
    }
}
