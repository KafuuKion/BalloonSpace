import AppKit
import Foundation

/// Lightweight, dependency-free auto-updater querying GitHub Releases for `KafuuKion/BalloonSpace`.
/// Supports silent startup checks and explicit user-triggered "Check for Updates…" alerts.
@MainActor
final class UpdateChecker {
    struct ReleaseInfo: Equatable, Sendable {
        let tagName: String
        let version: String
        let htmlURL: URL
        let notes: String
    }

    nonisolated static let defaultReleasesEndpoint = URL(string: "https://api.github.com/repos/KafuuKion/BalloonSpace/releases/latest")!
    private static let lastCheckDefaultsKey = "BalloonSpace.lastUpdateCheckTimestamp"

    private let endpoint: URL
    private let session: URLSession
    private var inFlightTask: Task<Void, Never>?

    init(endpoint: URL = UpdateChecker.defaultReleasesEndpoint, session: URLSession = .shared) {
        self.endpoint = endpoint
        self.session = session
    }

    static var currentAppVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.0.0"
    }

    /// Parses semantic version strings like `"v2.1.0"`, `"2.0.1"`, `"2.0.0-beta.1"` into comparable integer tuples.
    nonisolated static func parsedVersionComponents(_ raw: String) -> [Int] {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        if let dash = s.firstIndex(of: "-") { s = String(s[..<dash]) }
        return s.split(separator: ".").map { Int($0) ?? 0 }
    }

    nonisolated static func isVersionNewer(_ candidate: String, than current: String) -> Bool {
        let a = parsedVersionComponents(candidate)
        let b = parsedVersionComponents(current)
        let n = max(a.count, b.count)
        guard n > 0 else { return false }
        for i in 0..<n {
            let va = i < a.count ? a[i] : 0
            let vb = i < b.count ? b[i] : 0
            if va != vb { return va > vb }
        }
        return false
    }

    nonisolated static func parseLatestReleaseJSON(_ data: Data) -> ReleaseInfo? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String,
              let urlStr = obj["html_url"] as? String,
              let url = URL(string: urlStr),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              host == "github.com" || host.hasSuffix(".github.com") else {
            return nil
        }
        let cleanVer = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        let body = (obj["body"] as? String) ?? ""
        return ReleaseInfo(tagName: tag, version: cleanVer, htmlURL: url, notes: body)
    }

    /// Silently checks for updates on launch at most once every 24 hours unless forced.
    func checkIfDue(enabled: Bool) {
        guard enabled else { return }
        let now = Date().timeIntervalSince1970
        let last = UserDefaults.standard.double(forKey: Self.lastCheckDefaultsKey)
        guard now - last >= 24 * 3600 else { return }
        check(interactive: false)
    }

    func check(interactive: Bool) {
        inFlightTask?.cancel()
        let endpoint = self.endpoint
        let session = self.session
        let current = Self.currentAppVersion
        inFlightTask = Task { [weak self] in
            var req = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10.0)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("BalloonSpace/\(current)", forHTTPHeaderField: "User-Agent")
            do {
                let (data, response) = try await session.data(for: req)
                try Task.checkCancellation()
                guard let http = response as? HTTPURLResponse else {
                    if interactive {
                        self?.presentErrorAlert(URLError(.badServerResponse))
                    }
                    return
                }
                if http.statusCode == 404 {
                    if interactive {
                        self?.presentUpToDateAlert(current: current, message: L("当前未找到更新版本（或尚未发布新版本）。"))
                    }
                    return
                }
                guard (200..<300).contains(http.statusCode) else {
                    if interactive {
                        let reason = (http.statusCode == 403 || http.statusCode == 429)
                            ? String(format: L("更新服务暂时限流（HTTP %d），请稍后再试。"), http.statusCode)
                            : String(format: L("更新服务器返回异常状态（HTTP %d）。"), http.statusCode)
                        self?.presentErrorAlert(NSError(domain: "UpdateChecker", code: http.statusCode,
                                                        userInfo: [NSLocalizedDescriptionKey: reason]))
                    }
                    return
                }
                guard let release = Self.parseLatestReleaseJSON(data) else {
                    if interactive {
                        self?.presentUpToDateAlert(current: current, message: L("当前未找到更新版本（或尚未发布新版本）。"))
                    }
                    return
                }
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckDefaultsKey)
                if Self.isVersionNewer(release.version, than: current) {
                    self?.presentUpdateAvailableAlert(release: release, current: current)
                } else if interactive {
                    self?.presentUpToDateAlert(current: current, message: String(format: L("当前版本 %@ 已是最新。"), current))
                }
            } catch is CancellationError {
                return
            } catch {
                if interactive {
                    self?.presentErrorAlert(error)
                }
            }
        }
    }

    private func presentUpdateAvailableAlert(release: ReleaseInfo, current: String) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = String(format: L("发现新版本 %@"), release.version)
        let previewNotes = release.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let clipped = previewNotes.count > 400 ? String(previewNotes.prefix(400)) + "…" : previewNotes
        alert.informativeText = String(format: L("当前版本：%@\n最新版本：%@"), current, release.version)
            + (clipped.isEmpty ? "" : "\n\n" + clipped)
        alert.addButton(withTitle: L("前往下载"))
        alert.addButton(withTitle: L("稍后"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(release.htmlURL)
        }
    }

    private func presentUpToDateAlert(current: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L("检查更新")
        alert.informativeText = message
        alert.addButton(withTitle: L("好"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func presentErrorAlert(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("检查更新失败")
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: L("好"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
