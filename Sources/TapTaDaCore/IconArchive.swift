import CryptoKit
import Foundation

/// A local snapshot keeps the original, pre-upgrade artwork even if the system
/// starts returning different icons. No icons or identifiers ship in the app.
public struct IconArchive: Sendable {
    private let directory: URL

    public init(in store: LayoutStorage) {
        directory = store.directory.appendingPathComponent("Icons", isDirectory: true)
    }

    public func file(for app: Application) -> URL {
        let version = app.path.hasPrefix("/System/") || app.id == "com.apple.Safari" ? 0 : app.modified
        let key = Data("\(app.id)-\(version)".utf8)
        let filename = SHA256.hash(data: key).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(filename + ".png")
    }

    public func preserve(_ data: Data, for app: Application) throws {
        let url = file(for: app)
        if FileManager.default.fileExists(atPath: url.path) { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url, options: .withoutOverwriting)
    }
}
