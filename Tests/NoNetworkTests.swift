import XCTest

/// Principle 1: nothing leaves the Mac. Fails if networking APIs or web URLs appear in app sources.
final class NoNetworkTests: XCTestCase {
    private static let forbidden = [
        "URLSession", "NWConnection", "NWPathMonitor", "CFNetwork", "CFStream",
        "URLRequest", "WKWebView", "http://", "https://", "import Network",
        "CloudKit", "CKContainer", "assetInstallationRequest", "downloadAndInstall",
    ]
    /// Allowed: System Settings deep links.
    private static let allowedSubstrings = ["x-apple.systempreferences:"]

    func testSourcesContainNoNetworking() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty, "found no sources at \(sources.path)")

        var hits: [String] = []
        for file in files {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: .newlines)
            for (n, line) in lines.enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                if code.hasPrefix("//") { continue }
                if Self.allowedSubstrings.contains(where: line.contains) { continue }
                // `cloudKitDatabase: .none` is the explicit opt-out and is allowed.
                if line.contains("cloudKitDatabase: .none") { continue }
                for word in Self.forbidden where line.contains(word) {
                    hits.append("\(file.lastPathComponent):\(n + 1): \(word)")
                }
            }
        }
        XCTAssert(hits.isEmpty, "Networking found:\n" + hits.joined(separator: "\n"))
    }
}
