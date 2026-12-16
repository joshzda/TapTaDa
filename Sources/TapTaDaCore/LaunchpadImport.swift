import AppKit
import SQLite3

/// The old Dock database is optional. Read a consistent snapshot, leaving its
/// triggers, bookmarks, WAL and the separate "versions" tree strictly alone.
public enum LaunchpadImport {
    public static var systemURL: URL? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let length = confstr(_CS_DARWIN_USER_DIR, &buffer, buffer.count)
        guard length > 0 && length <= buffer.count else { return nil }
        return URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("com.apple.dock.launchpad/db/db")
    }

    private struct Row {
        var id: Int64
        var type: Int
        var title: String
        var bundle: String
        var bookmark: Data?
    }

    public static func read(_ file: URL? = systemURL, archive: IconArchive? = nil) -> Library? {
        guard let file else { return nil }
        var db: OpaquePointer?
        defer { if let db { sqlite3_close(db) } }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        let sql = """
            SELECT i.rowid, i.parent_id, i.type, COALESCE(a.title, g.title),
                   a.bundleid, a.bookmark, CAST(d.value AS INTEGER)
            FROM items i
            JOIN dbinfo d ON d.key = 'launchpad_root'
            LEFT JOIN apps a ON a.item_id = i.rowid
            LEFT JOIN groups g ON g.item_id = i.rowid
            ORDER BY i.parent_id, i.ordering, i.rowid
            """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        var children = [Int64: [Row]]()
        var root: Int64 = 0
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { return nil }
            root = sqlite3_column_int64(statement, 6)
            let parent = sqlite3_column_int64(statement, 1)
            let row = Row(
                id: sqlite3_column_int64(statement, 0),
                type: Int(sqlite3_column_int(statement, 2)),
                title: sqlite3_column_text(statement, 3).map { String(cString: $0) } ?? "",
                bundle: sqlite3_column_text(statement, 4).map { String(cString: $0) } ?? "",
                bookmark: sqlite3_column_blob(statement, 5).map {
                    Data(bytes: $0, count: Int(sqlite3_column_bytes(statement, 5)))
                }
            )
            children[parent, default: []].append(row)
        }

        var icon: OpaquePointer?
        if archive != nil {
            sqlite3_prepare_v2(db, "SELECT image_data FROM image_cache WHERE item_id = ?", -1, &icon, nil)
        }
        defer { sqlite3_finalize(icon) }
        var result = Library()
        func resolve(_ row: Row) -> String? {
            var stale = false
            let url = row.bookmark.flatMap {
                try? URL(resolvingBookmarkData: $0, options: [.withoutUI, .withoutMounting],
                         relativeTo: nil, bookmarkDataIsStale: &stale)
            } ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: row.bundle)
            guard let url else { return nil }
            let bundle = Bundle(url: url)?.bundleIdentifier ?? row.bundle
            var id = bundle.isEmpty ? url.path : bundle
            guard id != Catalog.selfID, id != Catalog.legacyID else { return nil }
            if let previous = result.applications[id] {
                if previous.path == url.path { return nil }
                id += "|" + url.path
            }
            let app = Application(id: id, name: row.title, path: url.path, modified: Catalog.timestamp(url))
            result.applications[id] = app
            if let icon, let archive {
                sqlite3_reset(icon)
                sqlite3_bind_int64(icon, 1, row.id)
                if sqlite3_step(icon) == SQLITE_ROW, let bytes = sqlite3_column_blob(icon, 0) {
                    let png = Data(bytes: bytes, count: Int(sqlite3_column_bytes(icon, 0)))
                    try? archive.preserve(png, for: app)
                }
            }
            return id
        }

        func pages(of parent: Int64, allowFolders: Bool) -> [[String]] {
            var output = [[String]]()
            for page in children[parent, default: []] where page.type == 3 {
                var cells = [String]()
                for row in children[page.id, default: []] {
                    if row.type == 2 && allowFolders {
                        let contents = pages(of: row.id, allowFolders: false)
                        if contents.isEmpty { continue }
                        let id = "folder-import-\(row.id)"
                        result.folders[id] = Folder(name: row.title, pages: contents)
                        cells.append(id)
                    } else if row.type == 4, let id = resolve(row) {
                        cells.append(id)
                    }
                }
                output += GridSize.standard.paginate(cells)
            }
            return output
        }
        let top = pages(of: root, allowFolders: true)
        result.pages = top
        return !result.pages.isEmpty && result.valid ? result : nil
    }
}
