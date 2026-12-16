import Foundation

public struct LayoutStorage: Sendable {
    private static let supportDirectory = FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask)[0]
    public static let standard = defaultStore(in: supportDirectory)

    /// Called once at app startup, before opening any layout or icon files.
    /// Rename the entire directory together, without merging two installations.
    public static func migrateLegacyArchive() {
        migrateLegacyArchive(in: supportDirectory)
    }

    static func migrateLegacyArchive(in support: URL) {
        let old = defaultStore(in: support)
        let destination = support.appendingPathComponent("TapTaDa", isDirectory: true)
        guard old.directory != destination, !FileManager.default.fileExists(atPath: destination.path),
              old.load() != nil else { return }
        // If a move fails, defaultStore will still open the original layout.
        try? FileManager.default.moveItem(at: old.directory, to: destination)
    }

    static func defaultStore(in support: URL) -> LayoutStorage {
        let legacy = support.appendingPathComponent("Plano", isDirectory: true)
        let current = support.appendingPathComponent("TapTaDa", isDirectory: true)
        let useLegacy = FileManager.default.fileExists(atPath: legacy.path)
            && !FileManager.default.fileExists(atPath: current.appendingPathComponent("Layout.json").path)
        return LayoutStorage(directory: useLegacy ? legacy : current)
    }
    public let directory: URL
    public var current: URL { directory.appendingPathComponent("Layout.json") }
    public var original: URL { directory.appendingPathComponent("Launchpad-import.json") }
    public var previous: URL { directory.appendingPathComponent("Layout-previous.json") }

    public init(directory: URL) { self.directory = directory }

    public func read(_ file: URL) -> Library? {
        guard let data = try? Data(contentsOf: file),
              let library = try? JSONDecoder().decode(Library.self, from: data),
              library.valid else { return nil }
        return library
    }

    public func load() -> Library? { read(current) ?? read(previous) ?? read(original) }

    public func save(_ library: Library, originalSnapshot: Bool = false) throws {
        guard library.valid else { throw CocoaError(.fileWriteInvalidFileName) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(library)
        if originalSnapshot && !FileManager.default.fileExists(atPath: original.path) {
            try data.write(to: original, options: .withoutOverwriting)
        }
        if read(current) != nil {
            try Data(contentsOf: current).write(to: previous, options: .atomic)
        }
        try data.write(to: current, options: .atomic)
    }

    public func initial() throws -> Library {
        if let saved = load() { return saved }
        // An unreadable or incompatible archive is not a first installation.
        // Leave it intact instead of overwriting it with a fresh scan.
        if let file = [current, previous, original].first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: file.path])
        }
        if var imported = LaunchpadImport.read(archive: IconArchive(in: self)) {
            imported.reconcile(Catalog.scan(known: imported.applications), baseline: true)
            try save(imported, originalSnapshot: true)
            return imported
        }
        let library = Catalog.fresh(Catalog.scan(known: [:]))
        try save(library)
        return library
    }
}
