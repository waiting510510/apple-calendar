import Foundation

@main
struct UpdateTests {
    static func main() async throws {
        typealias Release = MacUpdates.Release
        typealias Version = MacUpdates.Version
        func item(_ tag: String, _ file: String, draft: Bool = false, beta: Bool = false, state: String = "uploaded") -> Release {
            Release(tag_name: tag, draft: draft, prerelease: beta,
                    assets: [.init(name: "Tocal-\(file)-universal.dmg", state: state)])
        }
        let invalid = [
            item("ios-v9.0.0", "9.0.0"), item("v9.0.0", "9.0.0", draft: true),
            item("v9.0.0", "9.0.0", beta: true), item("v9.0.0", "1.2.0"),
            item("v9.0.0", "9.0.0", state: "open"), item("v9.0.0-beta", "9.0.0-beta")
        ]
        for list in [[], invalid] {
            do { _ = try MacUpdates.latest(in: list); fatalError("invalid release") }
            catch URLError.cannotParseResponse {}
        }
        for bad in ["1.00.0", "1.0", "1..2", "1.2.3/../../", "1.-1.0", "v1.2.0"] {
            precondition(Version(bad) == nil)
        }
        let version = try MacUpdates.latest(in: invalid + [item("v1.10.0","1.10.0"), item("v1.9.9","1.9.9")])
        precondition(version > Version("1.9.9")! && version < Version("2.0.0")!)
        precondition(!(version > Version("1.10.0")!))
        precondition(version.download.absoluteString == "https://github.com/waiting510510/apple-calendar/releases/download/v1.10.0/Tocal-1.10.0-universal.dmg")
        print("Mac update selection PASS")
        if CommandLine.arguments.contains("--live") {
            let release = try await MacUpdates.fetch()
            print("Live Mac release", release, release.download)
        }
    }
}
