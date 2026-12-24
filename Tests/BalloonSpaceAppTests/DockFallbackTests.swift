import AppKit
import Testing
import BalloonCore
@testable import BalloonSpace

@Suite struct DockFallbackTests {
    private func rawWindow(id: Int, pid: Int32, layer: Int = 20, owner: String = "Dock",
                           alpha: Double = 1, frame: CGRect) -> [String: Any] {
        [
            kCGWindowNumber as String: id,
            kCGWindowOwnerPID as String: pid,
            kCGWindowOwnerName as String: owner,
            kCGWindowLayer as String: layer,
            kCGWindowAlpha as String: alpha,
            kCGWindowBounds as String: frame.dictionaryRepresentation
        ]
    }

    @Test func fallbackDockRectSupportsAllEdgesAndReturnsNilForAutoHideOrThinBars() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)

        let bottomVisible = NSRect(x: 0, y: 64, width: 1440, height: 811)
        #expect(DockGeometry.fallbackDockRect(frame: screen, visibleFrame: bottomVisible, edge: .bottom)
            == NSRect(x: 0, y: 0, width: 1440, height: 64))

        let leftVisible = NSRect(x: 72, y: 0, width: 1368, height: 875)
        #expect(DockGeometry.fallbackDockRect(frame: screen, visibleFrame: leftVisible, edge: .left)
            == NSRect(x: 0, y: 0, width: 72, height: 900))

        let rightVisible = NSRect(x: 0, y: 0, width: 1372, height: 875)
        #expect(DockGeometry.fallbackDockRect(frame: screen, visibleFrame: rightVisible, edge: .right)
            == NSRect(x: 1372, y: 0, width: 68, height: 900))

        // Auto-hide Dock leaves visibleFrame equal to frame (or only trimmed at top for menu bar).
        #expect(DockGeometry.fallbackDockRect(frame: screen, visibleFrame: screen, edge: .bottom) == nil)
        #expect(DockGeometry.fallbackDockRect(frame: screen, visibleFrame: screen, edge: .left) == nil)
        #expect(DockGeometry.fallbackDockRect(frame: screen, visibleFrame: screen, edge: .right) == nil)

        let thinBottom = NSRect(x: 0, y: 12, width: 1440, height: 863)
        #expect(DockGeometry.fallbackDockRect(frame: screen, visibleFrame: thinBottom, edge: .bottom) == nil)
    }

    @Test func pointerWindowRegionsExcludesDockContainerAndBarButIncludesDockPopover() {
        let screen = ScreenProbe(
            displayID: 1,
            frame: NSRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: NSRect(x: 0, y: 64, width: 1440, height: 811)
        )
        let dockPID: pid_t = 44
        let container = rawWindow(id: 1, pid: dockPID, layer: 20, owner: "Dock",
                                  frame: CGRect(x: 0, y: 0, width: 1440, height: 900))
        let dockBar = rawWindow(id: 2, pid: dockPID, layer: 20, owner: "Dock",
                                frame: CGRect(x: 320, y: 836, width: 800, height: 64))
        // Non-fullscreen Dock Stack/popover floating above the Dock bar.
        let dockPopover = rawWindow(id: 3, pid: dockPID, layer: 20, owner: "Dock",
                                    frame: CGRect(x: 500, y: 420, width: 320, height: 380))
        let hiddenPopover = rawWindow(id: 4, pid: dockPID, layer: 20, owner: "Dock", alpha: 0,
                                      frame: CGRect(x: 100, y: 100, width: 200, height: 200))

        let regions = WindowTracker.pointerWindowRegions(
            [container, dockBar, dockPopover, hiddenPopover],
            ownPID: 99,
            mainScreenTop: 900,
            dockPIDs: [dockPID],
            screens: [screen],
            dockEdge: .bottom
        )

        #expect(regions == [NSRect(x: 500, y: 100, width: 320, height: 380)])
    }

    @Test func pointerWindowRegionsExcludesHighLayerFullscreenOverlay() {
        let screen = ScreenProbe(
            displayID: 2,
            frame: NSRect(x: 0, y: 0, width: 3840, height: 2160),
            visibleFrame: NSRect(x: 0, y: 0, width: 3840, height: 2129)
        )
        let clickOverlay = rawWindow(id: 10, pid: 10292, layer: 103, owner: "BA Click EX",
                                     frame: CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let floatingOverlay = rawWindow(id: 11, pid: 10293, layer: 3, owner: "CursorFX",
                                        frame: CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let appWindow = rawWindow(id: 12, pid: 725, layer: 0, owner: "Firefox",
                                  frame: CGRect(x: 100, y: 100, width: 1200, height: 800))

        let regions = WindowTracker.pointerWindowRegions(
            [clickOverlay, floatingOverlay, appWindow],
            ownPID: 99,
            mainScreenTop: 2160,
            dockPIDs: [],
            screens: [screen],
            dockEdge: .bottom
        )

        #expect(regions == [NSRect(x: 100, y: 1260, width: 1200, height: 800)])
    }
}
