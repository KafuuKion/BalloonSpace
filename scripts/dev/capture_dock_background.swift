import AppKit
import ApplicationServices
import Foundation

// Read geometry only. Do not prompt for access, enumerate icon bounds, or perform AX actions.
func attribute(_ element: AXUIElement, _ name: String) -> (AXError, CFTypeRef?) {
    var value: CFTypeRef?
    let status = AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return (status, value)
}
func geometry(_ element: AXUIElement) -> [String: Any] {
    let (roleStatus, role) = attribute(element, kAXRoleAttribute)
    let (positionStatus, position) = attribute(element, kAXPositionAttribute)
    let (sizeStatus, size) = attribute(element, kAXSizeAttribute)
    var result: [String: Any] = ["roleStatus": roleStatus.rawValue, "positionStatus": positionStatus.rawValue, "sizeStatus": sizeStatus.rawValue, "role": role as? String ?? ""]
    if let position, CFGetTypeID(position) == AXValueGetTypeID() {
        var point = CGPoint.zero
        if AXValueGetValue(position as! AXValue, .cgPoint, &point) { result["position"] = ["x": point.x, "y": point.y] }
    }
    if let size, CFGetTypeID(size) == AXValueGetTypeID() {
        var bounds = CGSize.zero
        if AXValueGetValue(size as! AXValue, .cgSize, &bounds) { result["size"] = ["width": bounds.width, "height": bounds.height] }
    }
    return result
}
var observations: [[String: Any]] = []
for app in NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock") {
    let root = AXUIElementCreateApplication(app.processIdentifier)
    let timeoutStatus = AXUIElementSetMessagingTimeout(root, 0.02)
    let (childrenStatus, value) = attribute(root, kAXChildrenAttribute)
    let children = value as? [AXUIElement] ?? []
    // Dock's top-level AXList is the background container. No descendant icon geometry is requested.
    observations.append(["pid": app.processIdentifier, "bundleIdentifier": app.bundleIdentifier ?? "", "timeoutStatus": timeoutStatus.rawValue, "childrenStatus": childrenStatus.rawValue, "root": geometry(root), "children": children.map(geometry)])
}
let output: [String: Any] = ["utc": ISO8601DateFormatter().string(from: Date()), "readOnly": true, "accessTrusted": AXIsProcessTrusted(), "timeoutSeconds": 0.02, "observations": observations]
let data = try JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys])
FileHandle.standardOutput.write(data)
FileHandle.standardOutput.write(Data([10]))
