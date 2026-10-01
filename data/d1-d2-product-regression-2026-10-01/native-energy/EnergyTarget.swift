import AppKit
import Foundation
let marker = CommandLine.arguments[1]
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
try Data(String(ProcessInfo.processInfo.processIdentifier).utf8).write(to: URL(fileURLWithPath: marker + ".started"))
let timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
    if FileManager.default.fileExists(atPath: marker + ".stop") { app.terminate(nil) }
}
let deadline = Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { _ in app.terminate(nil) }
app.run()
withExtendedLifetime((timer, deadline)) {}
