import AppKit
import Combine

enum MacUpdates {
    static let repository = "waiting510510/apple-calendar"
    static let releases = URL(string: "https://github.com/\(repository)/releases")!
    struct Release: Decodable {
        let tag_name: String
        let draft, prerelease: Bool
        let assets: [Asset]
        struct Asset: Decodable { let name: String, state: String }
    }

    struct Version: Comparable, CustomStringConvertible {
        let parts: [Int]
        init?(_ string: String) {
            let pieces = string.split(separator: ".", omittingEmptySubsequences: false)
            let numbers = pieces.compactMap { Int($0) }
            guard pieces.count == 3, numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }),
                  numbers.map(String.init).joined(separator: ".") == string else { return nil }
            parts = numbers
        }
        var description: String { parts.map(String.init).joined(separator: ".") }
        var filename: String { "Tocal-\(self)-universal.dmg" }
        var download: URL { releases.appendingPathComponent("download/v\(self)/\(filename)") }
        static func < (lhs: Self, rhs: Self) -> Bool { lhs.parts.lexicographicallyPrecedes(rhs.parts) }
    }

    static func latest(in items: [Release]) throws -> Version {
        let versions: [Version] = items.compactMap { release in
            guard !release.draft, !release.prerelease, release.tag_name.hasPrefix("v"),
                  let version = Version(String(release.tag_name.dropFirst())),
                  release.assets.contains(where: { $0.name == version.filename && $0.state == "uploaded" })
            else { return nil }
            return version
        }
        guard let latest = versions.max() else { throw URLError(.cannotParseResponse) }
        return latest
    }

    static func fetch() async throws -> Version {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        var releases: [Release] = []
        for page in 1...10 {
            let url = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=100&page=\(page)")!
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            request.setValue("Tocal-Mac", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let items = try JSONDecoder().decode([Release].self, from: data)
            releases += items
            if items.count < 100 { return try latest(in: releases) }
        }
        throw URLError(.dataLengthExceedsMaximum)
    }
}

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()
    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    @Published private(set) var busy = false

    func check() {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            let alert = NSAlert()
            var target: URL?
            do {
                guard let local = MacUpdates.Version(Self.current) else { throw URLError(.cannotParseResponse) }
                let latest = try await MacUpdates.fetch()
                if latest > local {
                    alert.messageText = "发现新版 Tocal \(latest)"
                    alert.informativeText = "当前版本 \(local)。下载后请退出 Tocal，将新版拖入「应用程序」并替换旧版。"
                    target = latest.download
                    alert.addButton(withTitle: "下载新版")
                    alert.addButton(withTitle: "稍后")
                } else {
                    alert.messageText = "无需更新"
                    alert.informativeText = "当前版本为 \(local)。暂无更新的 Mac 正式版。"
                    alert.addButton(withTitle: "好")
                }
            } catch {
                alert.messageText = "暂时无法检查更新"
                alert.informativeText = "未能读取 GitHub 上的 Mac 发布信息。请稍后再试，或前往发布页查看。"
                target = MacUpdates.releases
                alert.addButton(withTitle: "查看发布页")
                alert.addButton(withTitle: "取消")
            }
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn, let target, !NSWorkspace.shared.open(target) {
                let fallback = NSAlert()
                fallback.messageText = "无法打开浏览器"
                fallback.informativeText = target.absoluteString
                fallback.runModal()
            }
        }
    }
}
