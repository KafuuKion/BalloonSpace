import AppKit
import Metal
import XCTest
@testable import BalloonSpace

/// Guard the encoded-color display contract. A future linear renderer must
/// replace this scope together with its decoding and compositing contract.
final class EDRLayerContractTests: XCTestCase {
    func testEncodedEDRLayerDoesNotSupplyReferenceLinearHDR10Metadata() {
        let layer = LayerManager.makeMetalLayer(device: nil, bounds: NSRect(x: 0, y: 0, width: 64, height: 64), scale: 1, pixelFormat: .rgba16Float)
        XCTAssertTrue(layer.wantsExtendedDynamicRangeContent)
        XCTAssertEqual(layer.pixelFormat, .rgba16Float)
        XCTAssertEqual(layer.colorspace?.name as String?, CGColorSpace.extendedSRGB as String)
        XCTAssertNil(layer.edrMetadata, "Encoded sRGB output cannot meet non-nil metadata's linear-transfer-function precondition")
        XCTAssertFalse(layer.isOpaque)
    }

    func testEDRConfigurationPreservesSDRLayerFactoryContract() {
        let layer = LayerManager.makeMetalLayer(device: nil, bounds: NSRect(x: 0, y: 0, width: 64, height: 64), scale: 2)
        XCTAssertEqual(layer.pixelFormat, .bgra8Unorm)
        XCTAssertFalse(layer.wantsExtendedDynamicRangeContent)
        XCTAssertNil(layer.edrMetadata)
        // Native surface initialization may resolve a color space even though
        // none was assigned. The reference preserves the pre-EDR SDR setup.
        let reference = CAMetalLayer()
        reference.device = layer.device
        reference.frame = NSRect(x: 0, y: 0, width: 64, height: 64)
        reference.isOpaque = false
        reference.pixelFormat = .bgra8Unorm
        reference.framebufferOnly = true
        reference.contentsScale = 2
        reference.drawableSize = CGSize(width: 128, height: 128)
        switch (layer.colorspace, reference.colorspace) {
        case (nil, nil): break
        case let (actual?, expected?): XCTAssertTrue(CFEqual(actual, expected))
        default: XCTFail("SDR factory must retain the native CAMetalLayer color-space default")
        }
        XCTAssertFalse(layer.isOpaque)
    }
}
