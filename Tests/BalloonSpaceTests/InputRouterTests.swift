import XCTest
import AppKit
import BalloonCore
@testable import BalloonSpace

/// 右键在气球上的行为（决策126）：按下不弹菜单，松开时才决定弹菜单还是框选。
/// 在此之前按下即弹，右键拖拽被整个吞掉，用户没法框选多只气球去测连接与捆绑（需求方2026-09-16）。
final class InputRouterTests: XCTestCase {
    private func makeRouter(sent: @escaping ([WorldCommand]) -> Void,
                            menuOpened: @escaping (BalloonID?) -> Void,
                            marquee: @escaping (BoardRect?) -> Void) -> InputRouter {
        let router = InputRouter()
        router.send = sent
        router.onMarquee = marquee
        router.openContextMenu = { id, _, done in
            menuOpened(id)
            done()
        }
        // 1 pt = 1 mm，方便按点数推算世界坐标
        router.toWorld = { Vector2(x: Double($0.x) / 1000.0, y: Double($0.y) / 1000.0) }
        // 一只覆盖(0,0)到(1,1)的方形气球，保证命中测试落在它身上
        let q: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1)]
        let balloon = BalloonSnapshot(
            id: 7, shape: .round, color: .ice, layer: .normal,
            vertices: q, loopSizes: [4], lambdaPerVertex: [1, 1, 1, 1], regionShape: [0],
            nozzle: NozzleSnapshot(base: SIMD2(0.5, 0), axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
            contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false,
            isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
            dominantSpecies: .air, centroid: SIMD2(0.5, 0.5))
        let snap = WorldSnapshot(tick: 0, simTime: 0, balloons: [balloon], connections: [],
                                 sharedNozzleNodes: [], isPaused: false, effectiveTimeScale: 1, stepDuration: 0)
        router.snapshot = { snap }
        return router
    }

    /// 在气球上右键按下、原地松开：弹菜单。
    func testRightClickWithoutDragOpensMenu() {
        var commands: [WorldCommand] = []
        var opened: [BalloonID?] = []
        var marquees: [BoardRect?] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) },
                                menuOpened: { opened.append($0) },
                                marquee: { marquees.append($0) })
        let p = NSPoint(x: 100, y: 100)
        router.mouseDown(at: p, modifiers: [], rightButton: true)
        XCTAssertTrue(opened.isEmpty, "按下时不应该弹菜单")
        XCTAssertTrue(commands.contains { if case .grabBegin = $0 { return true } else { return false } })
        router.mouseUp(at: p, modifiers: [])
        XCTAssertEqual(opened.count, 1)
        XCTAssertEqual(opened.first ?? nil, 7)
        XCTAssertTrue(marquees.isEmpty, "没移动就不该有框选")
    }

    /// 在气球上右键按下、拖开超过阈值：放掉抓取、转成框选，且不弹菜单。
    func testRightDragFromBalloonBecomesMarquee() {
        var commands: [WorldCommand] = []
        var opened: [BalloonID?] = []
        var marquees: [BoardRect?] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) },
                                menuOpened: { opened.append($0) },
                                marquee: { marquees.append($0) })
        let start = NSPoint(x: 100, y: 100)
        router.mouseDown(at: start, modifiers: [], rightButton: true)
        let far = NSPoint(x: 100 + InputRouter.menuDragThresholdPoints + 20, y: 140)
        router.mouseDragged(to: far, modifiers: [])
        XCTAssertTrue(commands.contains { if case .grabEnd = $0 { return true } else { return false } },
                      "转成框选时要先放掉抓取")
        XCTAssertFalse(marquees.isEmpty, "应该开始画框选矩形")
        router.mouseUp(at: far, modifiers: [])
        XCTAssertTrue(opened.isEmpty, "拖开之后不该再弹菜单")
    }

    /// 阈值以内的抖动仍然算点击。
    func testTinyJitterStillOpensMenu() {
        var opened: [BalloonID?] = []
        let router = makeRouter(sent: { _ in }, menuOpened: { opened.append($0) }, marquee: { _ in })
        let start = NSPoint(x: 100, y: 100)
        router.mouseDown(at: start, modifiers: [], rightButton: true)
        router.mouseDragged(to: NSPoint(x: 102, y: 101), modifiers: [])
        router.mouseUp(at: NSPoint(x: 102, y: 101), modifiers: [])
        XCTAssertEqual(opened.count, 1)
    }
}
