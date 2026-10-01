import AppKit
import Metal
import QuartzCore

let layer = CAMetalLayer()
func report(_ stage: String) {
    print("\(stage): colorspace=\(String(describing: layer.colorspace))")
}
report("bare")
layer.device = MTLCreateSystemDefaultDevice()
report("device-bound")
layer.frame = NSRect(x: 0, y: 0, width: 64, height: 64)
layer.isOpaque = false
layer.pixelFormat = .bgra8Unorm
layer.framebufferOnly = true
layer.contentsScale = 2
layer.drawableSize = CGSize(width: 128, height: 128)
report("sdr-surface-configured")
