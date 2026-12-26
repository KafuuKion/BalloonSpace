import Foundation

// 机身温度读数（需求方2026-09-18需求变更：节能设置里「设备发热时降低速率」的判据
// 从「从哪一档开始」改成用户输入的摄氏度数值）。
//
// 为什么要新写一套而不是继续用`ProcessInfo.thermalState`：
// `ProcessInfo.thermalState`只有`nominal`/`fair`/`serious`/`critical`四档、**没有温度数值**
// （`docs/power-saving-design.md`末尾「新增待办二」原本据此回复需求方"配不了温度"）。
// 需求方现在明确要温度数值，公开接口里没有任何一个给得出，只能读私有接口。
//
// 为什么选 IOKit HID 而不是 SMC：
// SMC（`AppleSMC`的`kSMCReadKey`）在 Apple Silicon 上多数温度键要 root 才读得到；
// IOKit HID 这条路（`IOHIDEventSystemClientCreate`加`PrimaryUsagePage 0xff00`/`PrimaryUsage 5`
// 匹配温度传感器，再`IOHIDServiceClientCopyEvent`取`kIOHIDEventTypeTemperature`）
// **不需要 root**，也是 smctemp／iStat／Stats 一类工具在 Apple Silicon 上的做法。
//
// 私有接口的风险（这是本文件所有防御性写法的理由，改这个文件前先读完）：
// 1. 这些符号不在任何公开头文件里，Apple 随时可以改签名、改行为或直接删掉。所以全部用
//    `dlopen`/`dlsym` **动态**取，不做链接期依赖——符号没了只是`dlsym`返回 nil，
//    不会变成启动时的动态链接失败（那会让整个应用起不来）。
// 2. 沙箱、App Store 审核、未来的 TCC 收紧都可能让`IOHIDEventSystemClientCreate`返回 nil
//    或让`CopyServices`返回空。这同样只是"读不到"。
// 3. 不同机型的传感器命名不一样，本机有的名字别的机器上未必有。
// 因此本文件的全部对外承诺只有一条：**读不到就返回 nil，绝不崩、绝不抛、绝不卡住**。
// 调用方（`ThermalPressureMonitor`）拿到 nil 时回退到`ProcessInfo.thermalState`档位判据，
// 也就是需求变更之前那套行为——私有接口哪天失效，功能降级而不是失灵。

/// 「当前机身温度」的抽象。做成协议只为一件事：让`ThermalPressureMonitor`的单测能注入
/// `FixedTemperatureSource`，不必在测试里真的去读这台机器的传感器
/// （真实读数不可复现，而且 CI／无传感器的机器上根本读不到）。
///
/// `AnyObject`约束：实现要缓存 dlsym 出来的函数指针与枚举好的服务列表，是引用语义；
/// 同时`ThermalPressureMonitor`是 struct，持有引用比持有一份会被复制的值更符合语义。
protocol TemperatureSource: AnyObject {
    /// 当前 CPU／SoC die 温度，摄氏度。读不到（无传感器、私有符号缺失、被沙箱挡住）返回 nil。
    /// 约定只在主线程调用，见`HIDTemperatureSource`的线程说明。
    func currentTemperatureCelsius() -> Double?
}

/// 测试用的温度来源：吐出构造好的值，`celsius`设成 nil 就模拟「本机读不到温度」。
final class FixedTemperatureSource: TemperatureSource {
    var celsius: Double?
    /// 被问了几次。单测用它核对「策略关闭时不该去读传感器」这类约定。
    private(set) var readCount = 0

    init(celsius: Double? = nil) { self.celsius = celsius }

    func currentTemperatureCelsius() -> Double? {
        readCount += 1
        return celsius
    }
}

/// 真机温度来源：IOKit HID 私有接口。风险与回退见文件顶注。
///
/// 线程约定：**只在主线程用**。与`AppDelegate.thermalMonitor`既有的约定一致
/// （热压力的通知回调与轮询定时器都在主线程），设置界面的「当前温度」也在主线程画，
/// 所以不加锁——加锁只会掩盖"哪天有人从物理线程调了它"这类真正的错误。
final class HIDTemperatureSource: TemperatureSource {
    /// 全进程共用一个：`AppDelegate`的热压力轮询与设置界面的「当前温度」都读它，
    /// 没必要各开一个`IOHIDEventSystemClient`、各枚举一遍服务。
    static let shared = HIDTemperatureSource()
    private let lock = NSLock()

    // MARK: 私有符号

    private typealias ClientCreateFn = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias SetMatchingFn = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias CopyServicesFn = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFn = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private typealias CopyEventFn = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias EventGetFloatFn = @convention(c) (AnyObject, Int32) -> Double

    private struct Symbols {
        let clientCreate: ClientCreateFn
        let setMatching: SetMatchingFn
        let copyServices: CopyServicesFn
        let copyProperty: CopyPropertyFn
        let copyEvent: CopyEventFn
        let eventGetFloat: EventGetFloatFn
    }

    /// `kIOHIDEventTypeTemperature`。私有枚举，值从 IOKit 的私有头里来，写成常量而不是引用符号。
    private static let eventTypeTemperature: Int64 = 15
    /// `IOHIDEventFieldBase(kIOHIDEventTypeTemperature)`，即`type << 16`。
    private static let eventFieldTemperature = Int32(15 << 16)
    /// 传感器服务的匹配条件：HID 厂商页 0xff00 下的 usage 5 就是温度传感器。
    private static let matchingUsagePage = 0xff00
    private static let matchingUsage = 5

    /// 传感器名里出现这些片段才算「CPU／SoC die」。小写比较。
    ///
    /// 口径：**只取 CPU／SoC 的 die 温度**，不取电池（`gas gauge battery`）、闪存（`NAND CH0 temp`）、
    /// 校准值（`PMU tcal`）与外围（`PMU tdev*`）——降不降速率要看算力单元烫不烫，
    /// 电池 33 °C 与 die 69 °C 混在一起取最大值没有意义，取平均值更会把真正的热点抹平。
    /// 名字覆盖两代命名：较新的机器是`PMU tdie*`/`PMU2 tdie*`，较早的是
    /// `SOC MTR Temp Sensor*`/`eACC MTR Temp Sensor*`（能效核）/`pACC MTR Temp Sensor*`（性能核）
    /// 与`PMGR SOC Die Temp Sensor*`。一个都匹配不上时返回 nil 走回退，不去猜别的传感器算不算数。
    private static let dieSensorNeedles = ["tdie", "soc die", "soc mtr temp", "eacc mtr temp", "pacc mtr temp"]

    /// 读数的合理区间，摄氏度。传感器会吐明显不合理的值（本机`PMU tdev1`常年 -21.9），
    /// 也会吐 NaN，落在区间外一律丢掉——宁可少一个读数，也不能让脏值触发降速。
    private static let plausibleRange: ClosedRange<Double> = 1.0...150.0

    // MARK: 缓存

    /// 三态：nil = 还没试过；`.some(nil)` = 试过且失败（不再重试 dlopen/dlsym）；`.some(.some)` = 可用。
    private var symbols: Symbols??
    /// `IOHIDEventSystemClient`。持到进程结束，不重复创建。
    private var client: AnyObject?
    /// 匹配到的温度传感器服务。枚举一次缓存下来：每次采样都重新枚举会白白多一次跨进程往返，
    /// 而传感器不像外接设备那样会热插拔。真读不出任何有效值时会清空重来（见`currentTemperatureCelsius`）。
    private var services: [AnyObject]?

    private init() {}

    // MARK: 读取

    func currentTemperatureCelsius() -> Double? {
        lock.lock()
        defer { lock.unlock() }
        guard let syms = resolvedSymbols() else { return nil }
        if let value = maxDieTemperature(syms: syms) { return value }
        // 一个有效读数都没有：可能是缓存下来的服务列表失效了（系统重建了 HID 服务）。
        // 清掉重新枚举一次再试。只重试一次，避免"本机就是没有温度传感器"时每次采样都白跑两遍。
        services = nil
        return maxDieTemperature(syms: syms)
    }

    private func maxDieTemperature(syms: Symbols) -> Double? {
        var best: Double?
        for service in resolvedServices(syms: syms) {
            guard let name = productName(of: service, syms: syms), Self.isDieSensor(name) else { continue }
            guard let eventRef = syms.copyEvent(service, Self.eventTypeTemperature, 0, 0) else { continue }
            let event = eventRef.takeRetainedValue()
            let celsius = syms.eventGetFloat(event, Self.eventFieldTemperature)
            guard celsius.isFinite, Self.plausibleRange.contains(celsius) else { continue }
            best = max(best ?? celsius, celsius)
        }
        return best
    }

    private func productName(of service: AnyObject, syms: Symbols) -> String? {
        syms.copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String
    }

    static func isDieSensor(_ name: String) -> Bool {
        let lower = name.lowercased()
        return dieSensorNeedles.contains { lower.contains($0) }
    }

    // MARK: 私有符号与服务的惰性解析

    private func resolvedSymbols() -> Symbols? {
        if let cached = symbols { return cached }
        let resolved = Self.loadSymbols()
        symbols = .some(resolved)
        return resolved
    }

    /// dlopen 到 IOKit 再逐个 dlsym。任何一个符号缺失就整体返回 nil——半套符号没法安全使用。
    /// 句柄故意不`dlclose`：IOKit 本来就已经被进程加载着，留着也不多占什么，
    /// 而关掉之后那些函数指针会变成悬垂指针（真正会崩的写法）。
    private static func loadSymbols() -> Symbols? {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            guard let pointer = dlsym(handle, name) else { return nil }
            return unsafeBitCast(pointer, to: T.self)
        }
        guard let clientCreate = symbol("IOHIDEventSystemClientCreate", ClientCreateFn.self),
              let setMatching = symbol("IOHIDEventSystemClientSetMatching", SetMatchingFn.self),
              let copyServices = symbol("IOHIDEventSystemClientCopyServices", CopyServicesFn.self),
              let copyProperty = symbol("IOHIDServiceClientCopyProperty", CopyPropertyFn.self),
              let copyEvent = symbol("IOHIDServiceClientCopyEvent", CopyEventFn.self),
              let eventGetFloat = symbol("IOHIDEventGetFloatValue", EventGetFloatFn.self) else { return nil }
        return Symbols(clientCreate: clientCreate, setMatching: setMatching, copyServices: copyServices,
                       copyProperty: copyProperty, copyEvent: copyEvent, eventGetFloat: eventGetFloat)
    }

    private func resolvedServices(syms: Symbols) -> [AnyObject] {
        if let cached = services { return cached }
        let found = enumerateServices(syms: syms)
        services = found
        return found
    }

    private func enumerateServices(syms: Symbols) -> [AnyObject] {
        if client == nil {
            // 创建失败（沙箱、权限、接口变动）时返回 nil，这里就此放弃，调用方拿到空数组走回退。
            client = syms.clientCreate(kCFAllocatorDefault)?.takeRetainedValue()
        }
        guard let client else { return [] }
        let matching: CFDictionary = ["PrimaryUsagePage": Self.matchingUsagePage,
                                      "PrimaryUsage": Self.matchingUsage] as CFDictionary
        // 返回值是私有的 IOReturn 风格码，各版本含义不一致，不拿它当判据——
        // 唯一可靠的判据是下面`CopyServices`到底给没给出东西。
        _ = syms.setMatching(client, matching)
        guard let array = syms.copyServices(client)?.takeRetainedValue() else { return [] }
        return array as [AnyObject]
    }
}
