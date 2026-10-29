import Foundation
import Dispatch

/// Observation only. Disabled by default; the explicit offscreen probe opts in.
/// Intervals may nest. Consumers must not sum nested durations as elapsed time.
public enum NC7PerformanceObservation {
    public struct Token {
        fileprivate let name: String
        fileprivate let start: UInt64
        fileprivate let thread: String
    }
    public struct Span: Codable {
        public let name: String
        public let startNanoseconds: UInt64
        public let endNanoseconds: UInt64
        public let thread: String
        public let gpuSeconds: Double?
        public let value: Double?
    }
    private static let lock = NSLock()
    private static var active = false
    private static var spans: [Span] = []
    private static var overflow = false
    private static let maximumRecords = 100000
    public static var enabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return active }
        set { lock.lock(); active = newValue; lock.unlock() }
    }
    public static func begin(_ name: String) -> Token? {
        guard enabled else { return nil }
        return Token(name: name, start: DispatchTime.now().uptimeNanoseconds,
                     thread: Thread.isMainThread ? "main" : String(describing: ObjectIdentifier(Thread.current)))
    }
    public static func end(_ token: Token?) {
        guard let token else { return }
        append(Span(name: token.name, startNanoseconds: token.start,
                    endNanoseconds: DispatchTime.now().uptimeNanoseconds,
                    thread: token.thread, gpuSeconds: nil, value: nil))
    }
    /// Existing completed command timestamps only; never adds a wait.
    public static func gpu(_ name: String, start: Double, end: Double) {
        guard enabled else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        append(Span(name: name, startNanoseconds: now, endNanoseconds: now, thread: "gpu",
                    gpuSeconds: start > 0 && end >= start ? end - start : nil, value: nil))
    }
    public static func counter(_ name: String, _ value: Double) {
        guard enabled else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        append(Span(name: name, startNanoseconds: now, endNanoseconds: now,
                    thread: Thread.isMainThread ? "main" : "worker", gpuSeconds: nil, value: value))
    }
    private static func append(_ span: Span) {
        lock.lock(); defer { lock.unlock() }
        if spans.count < maximumRecords { spans.append(span) } else { overflow = true }
    }
    public static func drain() -> [Span] {
        lock.lock(); defer { lock.unlock() }
        let result = spans; spans.removeAll(keepingCapacity: true); return result
    }
    public static var didOverflow: Bool { lock.lock(); defer { lock.unlock() }; return overflow }
}
