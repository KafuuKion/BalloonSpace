import AppKit
let identifier = "dev.kion.balloonspace"
let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
let bundle = url.flatMap(Bundle.init(url:))
let result: [String: Any] = [
    "bundleIdentifier": identifier,
    "resolvedPath": url?.path ?? NSNull(),
    "resolvedBuild": bundle?.object(forInfoDictionaryKey: "CFBundleVersion") ?? NSNull(),
    "resolvedVersion": bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? NSNull(),
    "runningOwnedApplications": NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == identifier }.map { ["pid": $0.processIdentifier, "path": $0.bundleURL?.path ?? ""] as [String: Any] }
]
let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
print(String(decoding: data, as: UTF8.self))
