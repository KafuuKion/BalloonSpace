import AppKit
import XCTest
@testable import BalloonSpace

final class DockGeometryTests: XCTestCase {
    private let main = NSRect(x: 0, y: 0, width: 1512, height: 982)
    private let upper = NSRect(x: -462, y: 982, width: 2560, height: 1440)

    func testVisibleBottomBackgroundMatchesCorrectScreen() {
        let bar = NSRect(x: 100, y: 983, width: 800, height: 72)
        XCTAssertEqual(DockGeometry.backgroundRect(bar, screens: [main, upper], edge: .bottom), bar)
        XCTAssertNil(DockGeometry.backgroundRect(bar, screens: [main], edge: .bottom))
    }

    func testHiddenOrUnrelatedDockWindowsAreNotObstacles() {
        XCTAssertNil(DockGeometry.backgroundRect(NSRect(x: 100, y: -60, width: 800, height: 72),
                                                screens: [main], edge: .bottom))
        XCTAssertNil(DockGeometry.backgroundRect(NSRect(x: 700, y: 470, width: 90, height: 90),
                                                screens: [main], edge: .bottom))
        XCTAssertNil(DockGeometry.backgroundRect(NSRect(x: 0, y: 0, width: 1512, height: 982),
                                                screens: [main], edge: .bottom))
        XCTAssertNil(DockGeometry.backgroundRect(NSRect(x: 100, y: 0, width: 800, height: 72),
                                                screens: [main], edge: .left))
    }

    func testSideBackgroundsAndNativeCoordinates() {
        let left = NSRect(x: main.minX + 2, y: 200, width: 80, height: 520)
        let right = NSRect(x: upper.maxX - 82, y: 1200, width: 80, height: 520)
        XCTAssertEqual(DockGeometry.backgroundRect(left, screens: [main, upper], edge: .left), left)
        XCTAssertEqual(DockGeometry.backgroundRect(right, screens: [main, upper], edge: .right), right)
        XCTAssertNil(DockGeometry.backgroundRect(right, screens: [main, upper], edge: .left))
    }

    func testTriggerBandsFollowEachScreenAndEdge() {
        let screens = [main, upper]
        let bottom = DockGeometry.triggerRects(screens: screens, edge: .bottom)
        XCTAssertEqual(bottom[0], NSRect(x: 0, y: 0, width: 1512, height: 12))
        XCTAssertEqual(bottom[1], NSRect(x: -462, y: 982, width: 2560, height: 12))
        let left = DockGeometry.triggerRects(screens: screens, edge: .left)
        XCTAssertEqual(left[1], NSRect(x: -462, y: 982, width: 12, height: 1440))
        let right = DockGeometry.triggerRects(screens: screens, edge: .right)
        XCTAssertEqual(right[1], NSRect(x: 2086, y: 982, width: 12, height: 1440))
    }
    func testSlidingBackgroundUsesOnlyVisiblePartOfNativeRect() {
        let bottom = NSRect(x: 100, y: -40, width: 800, height: 72)
        XCTAssertEqual(DockGeometry.backgroundRect(bottom, screens: [main], edge: .bottom),
                       NSRect(x: 100, y: 0, width: 800, height: 32))
        let left = NSRect(x: -40, y: 100, width: 72, height: 600)
        XCTAssertEqual(DockGeometry.backgroundRect(left, screens: [main], edge: .left),
                       NSRect(x: 0, y: 100, width: 32, height: 600))
        let right = NSRect(x: main.maxX - 32, y: 100, width: 72, height: 600)
        XCTAssertEqual(DockGeometry.backgroundRect(right, screens: [main], edge: .right),
                       NSRect(x: main.maxX - 32, y: 100, width: 32, height: 600))
    }

    func testNoScreenOrHiddenSliverDoesNotInventBackground() {
        let bar = NSRect(x: 100, y: 0, width: 800, height: 72)
        XCTAssertNil(DockGeometry.backgroundRect(bar, screens: [], edge: .bottom))
        for visibleHeight in [CGFloat(0), 1, 12] {
            let hidden = NSRect(x: 100, y: visibleHeight - 72, width: 800, height: 72)
            XCTAssertNil(DockGeometry.backgroundRect(hidden, screens: [main], edge: .bottom))
        }
        XCTAssertEqual(DockGeometry.triggerRects(screens: [], edge: .bottom), [])
    }

    func testInvalidGeometryIsIgnored() {
        for invalid in [NSRect(x: CGFloat.nan, y: 0, width: 800, height: 72),
                        NSRect(x: 100, y: CGFloat.infinity, width: 800, height: 72),
                        NSRect(x: 100, y: 0, width: -800, height: 72),
                        NSRect(x: 100, y: 0, width: 800, height: 0)] {
            XCTAssertNil(DockGeometry.backgroundRect(invalid, screens: [main], edge: .bottom))
            XCTAssertEqual(DockGeometry.triggerRects(screens: [invalid], edge: .bottom), [])
        }
        XCTAssertEqual(DockGeometry.triggerRects(screens: [main], edge: .bottom, width: -1), [])
        XCTAssertEqual(DockGeometry.triggerRects(screens: [main], edge: .bottom, width: CGFloat.nan), [])
    }

    func testNativeCGDockCoordinatesConvertForNegativeAndUpperScreens() {
        let screens = [main, upper].enumerated().map { ScreenProbe(displayID: $0.offset + 1, frame: $0.element) }
        let top = WindowTracker.mainScreenTopPoints(screens: screens)
        let actual = NSRect(x: -300, y: upper.minY + 1, width: 800, height: 72)
        let cg = CGRect(x: actual.minX, y: top - actual.maxY, width: actual.width, height: actual.height)
        let converted = WindowTracker.pointsFrame(cgBounds: cg, mainScreenTop: top, insetPoints: 0)
        XCTAssertEqual(converted, actual)
        XCTAssertEqual(DockGeometry.backgroundRect(converted, screens: [main, upper], edge: .bottom), actual)
    }

    func testNativeAXListFrameUsesRealOnscreenCGContainerIDInsteadOfFullScreenBounds() {
        let nativeBar = CGRect(x: 300, y: 902, width: 700, height: 80)
        let container = WindowTracker.DockWindowDescriptor(id: 40, pid: 1199, name: "Dock",
            cgBounds: CGRect(x: 0, y: 0, width: 1512, height: 982), onScreen: true)
        let result = WindowTracker.dockAXBackgrounds(windows: [container], frames: [1199: [nativeBar]],
            mainScreenTop: 982, screens: [main], edge: .bottom)
        XCTAssertEqual(result, [40: NSRect(x: 300, y: 0, width: 700, height: 80)])
        XCTAssertNotEqual(result[40], main)
    }

    func testNativeAXListBindsClippedVisibleBackgroundAcrossSizesAndEdges() {
        let screens = [NSRect(x: 0, y: 0, width: 1000, height: 800),
                       NSRect(x: 0, y: 0, width: 1512, height: 982),
                       NSRect(x: 0, y: 0, width: 1710, height: 1112)]

        func cgFrame(_ points: NSRect, top: CGFloat) -> CGRect {
            CGRect(x: points.minX, y: top - points.maxY, width: points.width, height: points.height)
        }

        var descriptorID = 100
        for screen in screens {
            let overhang = min(screen.width, screen.height) * 0.02
            let thickness = screen.height * 0.06
            let sideThickness = screen.width * 0.06
            let bars: [(DockGeometry.Edge, NSRect)] = [
                (.bottom, NSRect(x: screen.minX - overhang, y: screen.minY + screen.height * 0.01,
                                 width: screen.width + overhang * 2, height: thickness)),
                (.left, NSRect(x: screen.minX - overhang, y: screen.minY + screen.height * 0.12,
                               width: sideThickness, height: screen.height * 0.65)),
                (.right, NSRect(x: screen.maxX - sideThickness + overhang,
                                y: screen.minY + screen.height * 0.12,
                                width: sideThickness, height: screen.height * 0.65)),
            ]
            let top = screen.maxY
            for (edge, candidatePoints) in bars {
                let id = descriptorID
                let container = WindowTracker.DockWindowDescriptor(id: id, pid: 1199, name: "Dock",
                    cgBounds: cgFrame(screen, top: top), onScreen: true)
                let visible = try! XCTUnwrap(DockGeometry.backgroundRect(candidatePoints, screens: [screen], edge: edge))
                let candidateCG = cgFrame(candidatePoints, top: top)
                let visibleCG = cgFrame(visible, top: top)
                XCTAssertFalse(container.cgBounds.contains(candidateCG), "outward AX geometry should extend beyond the CG container")
                XCTAssertTrue(container.cgBounds.contains(visibleCG), "the clipped visible background belongs to this container")
                let result = WindowTracker.dockAXBackgrounds(windows: [container], frames: [1199: [candidateCG]],
                    mainScreenTop: top, screens: [screen], edge: edge)
                XCTAssertEqual(Set(result.keys), [id], "screen=\(screen) edge=\(edge)")
                let actual = try! XCTUnwrap(result[id])
                XCTAssertEqual(actual.minX, visible.minX, accuracy: 1e-9, "screen=\(screen) edge=\(edge)")
                XCTAssertEqual(actual.minY, visible.minY, accuracy: 1e-9, "screen=\(screen) edge=\(edge)")
                XCTAssertEqual(actual.width, visible.width, accuracy: 1e-9, "screen=\(screen) edge=\(edge)")
                XCTAssertEqual(actual.height, visible.height, accuracy: 1e-9, "screen=\(screen) edge=\(edge)")
                descriptorID += 1
            }
        }
    }

    func testNativeAXListRejectsClippedVisibleBackgroundWithoutOneContainingCGContainer() {
        let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
        let top = screen.maxY
        let candidatePoints = NSRect(x: -24, y: 12, width: screen.width + 48, height: 64)
        let candidateCG = CGRect(x: candidatePoints.minX, y: top - candidatePoints.maxY,
                                 width: candidatePoints.width, height: candidatePoints.height)
        let undersized = WindowTracker.DockWindowDescriptor(id: 40, pid: 1199, name: "Dock",
            cgBounds: CGRect(x: 0, y: 0, width: screen.width * 0.8, height: screen.height), onScreen: true)
        XCTAssertTrue(WindowTracker.dockAXBackgrounds(windows: [undersized], frames: [1199: [candidateCG]],
            mainScreenTop: top, screens: [screen], edge: .bottom).isEmpty)
    }

    func testNativeAXListCanBindVisiblePartOnNegativeCoordinateDisplay() {
        let primary = main
        let secondary = upper
        let screens = [primary, secondary]
        let top = primary.maxY
        let overhang = min(secondary.width, secondary.height) * 0.02
        let points = NSRect(x: secondary.minX - overhang, y: secondary.minY + 10,
                            width: secondary.width + overhang * 2, height: secondary.height * 0.05)
        let visible = try! XCTUnwrap(DockGeometry.backgroundRect(points, screens: screens, edge: .bottom))
        let candidateCG = CGRect(x: points.minX, y: top - points.maxY, width: points.width, height: points.height)
        let secondaryCG = CGRect(x: secondary.minX, y: top - secondary.maxY,
                                 width: secondary.width, height: secondary.height)
        let container = WindowTracker.DockWindowDescriptor(id: 77, pid: 1199, name: "Dock",
            cgBounds: secondaryCG, onScreen: true)
        let visibleCG = CGRect(x: visible.minX, y: top - visible.maxY, width: visible.width, height: visible.height)
        XCTAssertLessThan(visible.minX, 0)
        XCTAssertFalse(secondaryCG.contains(candidateCG), "AX geometry extends beyond the negative-origin display")
        XCTAssertTrue(secondaryCG.contains(visibleCG))
        XCTAssertEqual(WindowTracker.dockAXBackgrounds(windows: [container], frames: [1199: [candidateCG]],
            mainScreenTop: top, screens: screens, edge: .bottom), [77: visible])
    }

    func testNativeAXCacheCannotCreateHiddenOrUnownedDockObstacle() {
        let bar = CGRect(x: 300, y: 902, width: 700, height: 80)
        let live = WindowTracker.DockWindowDescriptor(id: 40, pid: 1199, name: "Dock", cgBounds: main, onScreen: true)
        let hidden = WindowTracker.DockWindowDescriptor(id: 40, pid: 1199, name: "Dock", cgBounds: main, onScreen: false)
        for windows in [[], [hidden]] as [[WindowTracker.DockWindowDescriptor]] {
            XCTAssertTrue(WindowTracker.dockAXBackgrounds(windows: windows, frames: [1199: [bar]],
                mainScreenTop: 982, screens: [main], edge: .bottom).isEmpty)
        }
        XCTAssertTrue(WindowTracker.dockAXBackgrounds(windows: [live], frames: [1234: [bar]],
            mainScreenTop: 982, screens: [main], edge: .bottom).isEmpty)
        XCTAssertTrue(WindowTracker.dockAXBackgrounds(windows: [live], frames: [:],
            mainScreenTop: 982, screens: [main], edge: .bottom).isEmpty)
        XCTAssertTrue(WindowTracker.dockAXBackgrounds(windows: [live], frames: [1199: [main]],
            mainScreenTop: 982, screens: [main], edge: .bottom).isEmpty)
        XCTAssertTrue(WindowTracker.dockAXBackgrounds(windows: [live], frames: [1199: [CGRect(x: 300, y: 982, width: 700, height: 80)]],
            mainScreenTop: 982, screens: [main], edge: .bottom).isEmpty)
    }

    func testNativeAXBindingRejectsAmbiguousCGIDsAndNonDockContainerNames() {
        let bar = CGRect(x: 300, y: 902, width: 700, height: 80)
        let a = WindowTracker.DockWindowDescriptor(id: 40, pid: 1199, name: "Dock", cgBounds: main, onScreen: true)
        let b = WindowTracker.DockWindowDescriptor(id: 41, pid: 1199, name: "Dock", cgBounds: main, onScreen: true)
        let other = WindowTracker.DockWindowDescriptor(id: 42, pid: 1199, name: "Mission Control", cgBounds: main, onScreen: true)
        XCTAssertTrue(WindowTracker.dockAXBackgrounds(windows: [a, b], frames: [1199: [bar]],
            mainScreenTop: 982, screens: [main], edge: .bottom).isEmpty)
        XCTAssertTrue(WindowTracker.dockAXBackgrounds(windows: [other], frames: [1199: [bar]],
            mainScreenTop: 982, screens: [main], edge: .bottom).isEmpty)
    }

    func testNativeAXBindingRejectsDistinctListBackgroundsForOneCGID() {
        let container = WindowTracker.DockWindowDescriptor(id: 40, pid: 1199, name: "Dock", cgBounds: main, onScreen: true)
        let a = CGRect(x: 300, y: 902, width: 700, height: 80)
        let b = CGRect(x: 350, y: 902, width: 600, height: 80)
        for frames in [[a, b], [b, a]] {
            XCTAssertTrue(WindowTracker.dockAXBackgrounds(windows: [container], frames: [1199: frames],
                mainScreenTop: 982, screens: [main], edge: .bottom).isEmpty)
        }
        XCTAssertEqual(WindowTracker.dockAXBackgrounds(windows: [container], frames: [1199: [a, a]],
            mainScreenTop: 982, screens: [main], edge: .bottom), [40: NSRect(x: 300, y: 0, width: 700, height: 80)])
    }

    func testFullScreenAppFilterPreservesConfirmedDockBarFromFullScreenContainer() {
        let screens = [ScreenProbe(displayID: 1, frame: main)]
        let background = NSRect(x: 300, y: 0, width: 700, height: 80)
        XCTAssertFalse(WindowTracker.shouldExcludeFullScreenWindow(main, dockBackground: background,
            screens: screens, includeFullScreenWindows: false))
        XCTAssertTrue(WindowTracker.shouldExcludeFullScreenWindow(main, dockBackground: nil,
            screens: screens, includeFullScreenWindows: false))
        XCTAssertFalse(WindowTracker.shouldExcludeFullScreenWindow(main, dockBackground: nil,
            screens: screens, includeFullScreenWindows: true))
        XCTAssertFalse(WindowTracker.shouldExcludeFullScreenWindow(CGRect(x: 50, y: 50, width: 700, height: 700),
            dockBackground: nil, screens: screens, includeFullScreenWindows: false))
    }

    /// 前台测试步5：物理障碍用的栏体延伸到屏外，栏体与屏幕边缘之间不留能卡住气球的空隙；
    /// 相邻的另一块屏幕在那一侧时只延伸到它的边缘。
    func testPhysicsObstacleExtendsOffScreenOnlyOnTheDockedSide() {
        let floating = NSRect(x: 100, y: 6, width: 800, height: 64)
        XCTAssertEqual(DockGeometry.physicsObstacleRect(floating, screens: [main, upper], edge: .bottom),
                       NSRect(x: 100, y: -982, width: 800, height: 1052))
        let onUpper = NSRect(x: 100, y: 983, width: 800, height: 72)
        XCTAssertEqual(DockGeometry.physicsObstacleRect(onUpper, screens: [main, upper], edge: .bottom),
                       NSRect(x: 100, y: 982, width: 800, height: 73), "主屏紧贴在下方：只补上 1 点空隙")
        let left = NSRect(x: main.minX + 2, y: 200, width: 80, height: 520)
        XCTAssertEqual(DockGeometry.physicsObstacleRect(left, screens: [main, upper], edge: .left),
                       NSRect(x: -1512, y: 200, width: 1594, height: 520))
        let right = NSRect(x: upper.maxX - 82, y: 1200, width: 80, height: 520)
        XCTAssertEqual(DockGeometry.physicsObstacleRect(right, screens: [main, upper], edge: .right),
                       NSRect(x: right.minX, y: 1200, width: 82 + 2560, height: 520))
    }

}
