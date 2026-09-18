import Foundation

// 只读探针：复刻`Sources/BalloonSpace/TemperatureSource.swift`里`HIDTemperatureSource`的取数路径，
// 把本机所有温度传感器的名字与读数打出来，用来核对「die 筛选口径」选中的是哪些、最大值是多少。
// 不写任何文件、不改任何系统状态。

typealias ClientCreateFn = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
typealias SetMatchingFn = @convention(c) (AnyObject, CFDictionary) -> Int32
typealias CopyServicesFn = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
typealias CopyPropertyFn = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
typealias CopyEventFn = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
typealias EventGetFloatFn = @convention(c) (AnyObject, Int32) -> Double

let eventTypeTemperature: Int64 = 15
let eventFieldTemperature = Int32(15 << 16)
let needles = ["tdie", "soc die", "soc mtr temp", "eacc mtr temp", "pacc mtr temp"]
let plausible: ClosedRange<Double> = 1.0...150.0

guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else {
    print("dlopen failed"); exit(1)
}
func sym<T>(_ name: String, _ t: T.Type) -> T? {
    guard let p = dlsym(handle, name) else { return nil }
    return unsafeBitCast(p, to: T.self)
}
guard let clientCreate = sym("IOHIDEventSystemClientCreate", ClientCreateFn.self),
      let setMatching = sym("IOHIDEventSystemClientSetMatching", SetMatchingFn.self),
      let copyServices = sym("IOHIDEventSystemClientCopyServices", CopyServicesFn.self),
      let copyProperty = sym("IOHIDServiceClientCopyProperty", CopyPropertyFn.self),
      let copyEvent = sym("IOHIDServiceClientCopyEvent", CopyEventFn.self),
      let eventGetFloat = sym("IOHIDEventGetFloatValue", EventGetFloatFn.self) else {
    print("dlsym failed"); exit(1)
}
guard let client = clientCreate(kCFAllocatorDefault)?.takeRetainedValue() else {
    print("client create failed"); exit(1)
}
_ = setMatching(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
guard let arr = copyServices(client)?.takeRetainedValue() else { print("no services"); exit(1) }
let services = arr as [AnyObject]
print("服务总数: \(services.count)")

var rows: [(String, Double)] = []
for s in services {
    guard let name = copyProperty(s, "Product" as CFString)?.takeRetainedValue() as? String else { continue }
    guard let e = copyEvent(s, eventTypeTemperature, 0, 0) else { continue }
    let v = eventGetFloat(e.takeRetainedValue(), eventFieldTemperature)
    rows.append((name, v))
}
print("有读数的传感器: \(rows.count)")
var best: Double?
var bestName = ""
for (n, v) in rows.sorted(by: { $0.1 > $1.1 }) {
    let lower = n.lowercased()
    let isDie = needles.contains { lower.contains($0) }
    let ok = v.isFinite && plausible.contains(v)
    let mark = isDie ? (ok ? "选中" : "选中但越界") : "排除"
    print(String(format: "  %-30@ %8.2f  %@", n as NSString, v, mark))
    if isDie && ok, best == nil || v > best! { best = v; bestName = n }
}
print("—— die 口径最高: \(bestName) \(best.map { String(format: "%.2f", $0) } ?? "nil") °C")
