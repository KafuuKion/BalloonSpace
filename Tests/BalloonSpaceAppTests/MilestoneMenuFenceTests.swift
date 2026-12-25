import Testing
import Foundation
import AppKit
import BalloonCore
@testable import BalloonSpace

/// Milestone UI fences (2026-12-06): unpin entry, refused water/over-inflation items disabled with a reason,
/// custom-shape availability following the bundled generator manifest.
@MainActor
@Suite struct MilestoneMenuFenceTests {
    private func balloon(pinned: Bool) -> BalloonSnapshot {
        let p = SIMD2<Float>(0.1, 0.1)
        return BalloonSnapshot(
            id: 1, shape: .round, color: .ice, layer: .normal,
            vertices: [p, SIMD2(0.15, 0.1), SIMD2(0.1, 0.15)], loopSizes: [3],
            lambdaPerVertex: [1, 1, 1], regionShape: [0],
            nozzle: NozzleSnapshot(base: p, axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
            contactNormals: [], isSelected: false, isGrabbed: false, isPinned: pinned,
            isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
            dominantSpecies: .air, centroid: p)
    }

    private func controller(pinned: Bool, refuse: @escaping (WorldCommand) -> Bool = { _ in false },
                            sent: @escaping ([WorldCommand]) -> Void = { _ in }) -> ContextMenuController {
        let c = ContextMenuController()
        let snap = WorldSnapshot(tick: 1, simTime: 0, balloons: [balloon(pinned: pinned)], connections: [],
                                 sharedNozzleNodes: [], isPaused: false, effectiveTimeScale: 1, stepDuration: 0)
        c.snapshot = { snap }
        c.permitsCommand = { !refuse($0) }
        c.send = sent
        return c
    }

    private func item(_ menu: NSMenu, _ title: String) -> NSMenuItem? {
        menu.items.first { $0.title == title }
    }

    @Test func pinnedBalloonOffersUnpinInsteadOfPin() {
        var sent: [WorldCommand] = []
        let owner = controller(pinned: true, sent: { sent += $0 })  // the menu items hold it weakly
        let menu = owner.build(for: 1)
        #expect(item(menu, L("贴住")) == nil)
        let unpin = item(menu, L("取消贴住"))
        #expect(unpin != nil)
        #expect(unpin?.isEnabled == true)
        if let unpin, let index = menu.items.firstIndex(of: unpin) { menu.performActionForItem(at: index) }
        #expect(sent == [.unpin(id: 1)])
        withExtendedLifetime(owner) {}
    }

    @Test func unpinnedBalloonOffersPin() {
        let menu = controller(pinned: false).build(for: 1)
        #expect(item(menu, L("贴住")) != nil)
        #expect(item(menu, L("取消贴住")) == nil)
    }

    @Test func waterRefusalsDisableAutoInflate() {
        let refuse: (WorldCommand) -> Bool = {
            switch $0 {
            case .autoInflate(_, true): return true
            default: return false
            }
        }
        let menu = controller(pinned: false, refuse: refuse).build(for: 1)
        let auto = item(menu, L("启用自动充气"))
        #expect(auto?.isEnabled == false)
        #expect(auto?.toolTip == ContextMenuController.waterRefusedTip)
    }

    @Test func inflateModesRefusedAreDisabledWithReason() {
        let menu = controller(pinned: false, refuse: { if case .inflate = $0 { return true }; return false }).build(for: 1)
        for title in ["充气", "极限充气", "标准充气"] {
            #expect(item(menu, L(title))?.isEnabled == false)
            #expect(item(menu, L(title))?.toolTip?.isEmpty == false)
        }
        #expect(item(menu, L("放气"))?.isEnabled == true)
    }

    /// Menu-bar bulk items (「全部启用自动充气」…): the runtime refuses only the water balloons and applies the rest, so the
    /// item stays enabled and says how many are skipped; with every balloon refused it is disabled with the reason.
    @Test func bulkItemsGateEachBalloon() {
        func gated(_ permits: [Bool]) -> NSMenuItem {
            let item = NSMenuItem(title: L("全部启用自动充气"), action: nil, keyEquivalent: "")
            MenuStructure.gateBulk(item, permits: permits, refusedTip: ContextMenuController.waterRefusedTip)
            return item
        }
        let none = gated([false, false])
        #expect(none.isEnabled == false)
        #expect(none.toolTip == ContextMenuController.waterRefusedTip)
        let some = gated([true, false, true, false])
        #expect(some.isEnabled == true)
        #expect(some.toolTip == String(format: L("%d 只气球（液态水或共享水检查未通过）不支持此操作，将跳过"), 2))
        for permits in [[true, true], []] {
            let all = gated(permits)
            #expect(all.isEnabled == true)
            #expect(all.toolTip == nil)
        }
    }

    @Test func customShapeAvailabilityUsesPureSwiftSVGv2Pipeline() {
        #expect(CustomShapeAuthoringProvider.availableInProfile == true)
        #expect(CustomShapeAuthoringProvider.hasBundledManifest(in: Bundle.main) == true)
        let empty = Bundle(path: NSTemporaryDirectory()) ?? Bundle()
        #expect(CustomShapeAuthoringProvider.hasBundledManifest(in: empty) == false)
    }
}
