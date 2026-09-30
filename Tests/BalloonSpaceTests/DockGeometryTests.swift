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

}
