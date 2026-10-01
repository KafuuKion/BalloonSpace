import XCTest
import CoreGraphics
import ImageIO
@testable import BalloonSpace
import BalloonCore

final class OverlayCanvasDragTests: XCTestCase {
    private func loadAsset(_ shape: BalloonShape = .round) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/meshes/\(shape.rawValue).balloonmesh")
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    private func makeImage(id: UUID) throws -> PatternImage {
        let url = PatternImageLibrary.fileURL(for: id)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        let image = context.makeImage()!
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return PatternImage(id: id, name: "test", pixelWidth: 16, pixelHeight: 16,
                            sha256: "test", isMonochrome: false, hasAlpha: true)
    }

    func testHitTestingSelectsTopmostOverlappingPattern() throws {
        let asset = try loadAsset()
        let id = UUID()
        let image = try makeImage(id: id)
        defer { try? FileManager.default.removeItem(at: PatternImageLibrary.fileURL(for: id)) }
        let bottom = OverlaySlot(name: "bottom", imageID: id, halfWidth: 0.3)
        let top = OverlaySlot(name: "top", imageID: id, halfWidth: 0.3)
        let view = OverlayCanvasNSView(frame: NSRect(x: 0, y: 0, width: 240, height: 240))
        view.asset = asset
        view.images = [image]
        view.slots = [bottom, top]
        let geo = try XCTUnwrap(OverlayCanvasGeometry(asset: asset, viewSize: view.bounds.size))

        XCTAssertEqual(view.hitTest(at: NSPoint(x: 120, y: 120), asset: asset, geo: geo), top.id)
    }

    func testDragStatePreservesPointerOffsetAndUsesFlippedCanvasY() throws {
        let asset = try loadAsset()
        let geo = try XCTUnwrap(OverlayCanvasGeometry(asset: asset, viewSize: CGSize(width: 240, height: 240)))
        let originalWorld = try XCTUnwrap(asset.standardPoint(atUV: Vector2(x: 0.5, y: 0.5)))
        let originalPixel = geo.pixel(fromWorld: originalWorld)
        let offset = CGPoint(x: 13, y: -7)
        let state = OverlayCanvasDragState(slotID: UUID(), pointerOffset: offset)

        let samePosition = try XCTUnwrap(state.anchor(at: CGPoint(x: originalPixel.x + offset.x,
                                                                  y: originalPixel.y + offset.y),
                                                        geometry: geo, asset: asset))
        XCTAssertEqual(samePosition.uv.x, 0.5, accuracy: 1e-6, "按下后鼠标未移动，锚点不应跳位")
        XCTAssertEqual(samePosition.uv.y, 0.5, accuracy: 1e-6, "按下偏移需同时保留在V方向")

        let movedUp = try XCTUnwrap(state.anchor(at: CGPoint(x: originalPixel.x + offset.x,
                                                             y: originalPixel.y + offset.y - 10),
                                                   geometry: geo, asset: asset))
        let movedWorld = try XCTUnwrap(asset.standardPoint(atUV: movedUp.uv))
        XCTAssertGreaterThan(movedWorld.y, originalWorld.y, "画布向上拖动应对应标准态世界坐标向上")
        XCTAssertTrue((0...1).contains(movedUp.uv.x) && (0...1).contains(movedUp.uv.y),
                      "合法位置应落在属性面板0到1的范围内")
        XCTAssertTrue((0...1).contains(movedUp.boundaryDistance), "写回值需包含资产定义范围内的边界距离")
    }

    func testDragStateRejectsOutsideBalloonAndOutOfRangeCoordinates() throws {
        let asset = try loadAsset()
        let geo = try XCTUnwrap(OverlayCanvasGeometry(asset: asset, viewSize: CGSize(width: 240, height: 240)))
        let state = OverlayCanvasDragState(slotID: UUID(), pointerOffset: .zero)

        XCTAssertNil(state.anchor(at: CGPoint(x: 1, y: 1), geometry: geo, asset: asset),
                     "球外拖动应拒绝更新锚点")
        XCTAssertNil(state.anchor(at: CGPoint(x: -100, y: -100), geometry: geo, asset: asset),
                     "画布外拖动不得写入超出0到1的uv")
    }

    func testMouseUpAndDeletedSlotEndDragWithoutChangingOtherSlots() throws {
        let asset = try loadAsset()
        let id = UUID()
        let image = try makeImage(id: id)
        defer { try? FileManager.default.removeItem(at: PatternImageLibrary.fileURL(for: id)) }
        let first = OverlaySlot(name: "first", imageID: id, halfWidth: 0.3)
        let second = OverlaySlot(name: "second", imageID: id, halfWidth: 0.3)
        let view = OverlayCanvasNSView(frame: NSRect(x: 0, y: 0, width: 240, height: 240))
        view.asset = asset
        view.images = [image]
        view.slots = [first, second]
        var moved: [UUID] = []
        view.onMove = { id, _, _, _ in moved.append(id) }

        func event(_ type: NSEvent.EventType, x: CGFloat = 120, y: CGFloat = 120) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0,
                               windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: event(.leftMouseDown))
        view.slots = [first] // 删除当前目标，属性更新应立即取消拖动。
        view.mouseDragged(with: event(.leftMouseDragged, x: 130))
        XCTAssertTrue(moved.isEmpty, "目标被删除后不应继续写入回调")

        view.slots = [first, second]
        view.mouseDown(with: event(.leftMouseDown))
        view.mouseUp(with: event(.leftMouseUp))
        view.mouseDragged(with: event(.leftMouseDragged, x: 130))
        XCTAssertTrue(moved.isEmpty, "鼠标抬起后应清除拖动目标")

        view.mouseDown(with: event(.leftMouseDown))
        view.cancelOperation(nil)
        view.mouseDragged(with: event(.leftMouseDragged, x: 130))
        XCTAssertTrue(moved.isEmpty, "取消操作后应清除拖动目标")
    }
}
