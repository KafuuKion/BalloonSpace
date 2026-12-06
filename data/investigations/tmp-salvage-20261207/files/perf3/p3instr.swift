
enum P3 {
    static let on = ProcessInfo.processInfo.environment["BS_P3_TIMERS"] == "1"
    static let lock = NSLock()
    static var acc: [String: (n: Int, ns: UInt64, extra: Double, extra2: Double, mx: UInt64)] = [:]
    static var registered = false
    @inline(__always) static func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
    static func add(_ key: String, _ ns: UInt64, extra: Double = 0, extra2: Double = 0, mx: UInt64 = 0) {
        lock.lock(); defer { lock.unlock() }
        if !registered {
            registered = true
            atexit { P3.dump() }
        }
        var e = acc[key] ?? (0, 0, 0, 0, 0)
        e.n += 1; e.ns += ns; e.extra += extra; e.extra2 += extra2; e.mx = Swift.max(e.mx, mx)
        acc[key] = e
    }
    static func dump() {
        for (k, e) in acc.sorted(by: { $0.key < $1.key }) {
            FileHandle.standardError.write(String(format: "P3 %@ n=%d total_ms=%.2f mean_us=%.2f extra=%.1f extra2=%.1f maxitem_us=%.1f\n",
                k, e.n, Double(e.ns) / 1e6, Double(e.ns) / 1e3 / Double(max(e.n, 1)), e.extra, e.extra2, Double(e.mx) / 1e3).data(using: .utf8)!)
        }
    }
}
