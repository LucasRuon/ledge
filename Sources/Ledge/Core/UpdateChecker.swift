import AppKit
import Combine

/// Optional, off by default: once a day, asks GitHub which Ledge release is the latest.
/// Nothing about the user or the shelf is sent; no cookies, no cache. Ledge never downloads or installs anything:
/// it only offers to open the release page.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    static let latestReleaseAPI = URL(string: "https://api.github.com/repos/LucasRuon/ledge/releases/latest")!
    nonisolated static let releasesPage = "https://github.com/LucasRuon/ledge/releases/"
    static let interval: TimeInterval = 24 * 60 * 60
    static let retryAfterFailure: TimeInterval = 60 * 60

    struct Release: Equatable {
        let version: String
        let page: URL
    }

    enum Status: Equatable {
        case idle, checking, upToDate, available(Release), failed
    }

    @Published private(set) var status: Status = .idle
    /// A newer release, once found (also shown in the menus).
    var available: Release? { if case .available(let release) = status { release } else { nil } }

    private let prefs = Preferences.shared
    private var timer: Timer?
    private var bag: Set<AnyCancellable> = []

    private init() {}

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// Checks now if it's been a day, then keeps checking daily while the option stays on.
    func start() {
        prefs.changed.sink { [weak self] in self?.reschedule() }.store(in: &bag)
        reschedule()
    }

    private func reschedule() {
        timer?.invalidate()
        timer = nil
        guard prefs.checkForUpdates else { return } // a manual check's result stays on screen
        let last = prefs.defaults.object(forKey: Preferences.Key.lastUpdateCheck) as? Date ?? .distantPast
        let due = max(10, Self.interval - Date().timeIntervalSince(last))
        timer = Timer.scheduledTimer(withTimeInterval: due, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                Task { await self?.check() }
            }
        }
    }

    func check() async {
        guard status != .checking else { return }
        status = .checking
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 20
        var request = URLRequest(url: Self.latestReleaseAPI)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Ledge/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let release = Self.parse(data) else { throw URLError(.badServerResponse) }
            prefs.defaults.set(Date(), forKey: Preferences.Key.lastUpdateCheck)
            status = Self.isNewer(release.version, than: currentVersion) ? .available(release) : .upToDate
        } catch {
            // Try again in an hour, not right away: offline or GitHub down should not mean a request every few seconds.
            prefs.defaults.set(Date().addingTimeInterval(Self.retryAfterFailure - Self.interval),
                               forKey: Preferences.Key.lastUpdateCheck)
            status = .failed
        }
        reschedule()
    }

    /// Reads tag_name ("v1.2.3") and html_url from GitHub's answer. The page must be one of Ledge's releases.
    nonisolated static func parse(_ data: Data) -> Release? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let link = json["html_url"] as? String, link.hasPrefix(releasesPage),
              let page = URL(string: link), page.scheme == "https", page.host == "github.com",
              !page.pathComponents.contains(".."), page.standardized.absoluteString.hasPrefix(releasesPage),
              json["draft"] as? Bool != true, json["prerelease"] as? Bool != true else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        // Dotted numbers only: "0.6.0" yes; "0..6.0", ".6", "6." or "0.6.0-beta" no.
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy({ ("0"..."9").contains($0) }) && Int($0) != nil }) else {
            return nil
        }
        return Release(version: version, page: page)
    }

    /// Compares dotted numbers: 0.10.0 is newer than 0.9.1; 1.0 equals 1.0.0.
    nonisolated static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Menu item that opens the release page, when a newer release is known.
    func menuItem() -> NSMenuItem? {
        guard let release = available else { return nil }
        let title = String(format: String(localized: "Ledge %@ Is Available…"), release.version)
        return ActionItem(title, symbol: "arrow.down.circle") { NSWorkspace.shared.open(release.page) }
    }
}
