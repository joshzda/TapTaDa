import Foundation
import SQLite3
import XCTest
@testable import TapTaDaCore

final class LibraryTests: XCTestCase {
    func testReadOnlyImportPreservesOrderAndIgnoresVersionsRoot() throws {
        let storage = try scratch()
        defer { try? FileManager.default.removeItem(at: storage.directory) }
        let file = storage.directory.appendingPathComponent("db")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &db), SQLITE_OK)
        let sql = """
          CREATE TABLE dbinfo(key TEXT,value TEXT);
          CREATE TABLE items(rowid INTEGER PRIMARY KEY,parent_id INTEGER,type INTEGER,ordering INTEGER);
          CREATE TABLE groups(item_id INTEGER,title TEXT);
          CREATE TABLE apps(item_id INTEGER,title TEXT,bundleid TEXT,bookmark BLOB);
          INSERT INTO dbinfo VALUES ('launchpad_root','7');
          INSERT INTO items VALUES (7,0,1,0),(8,0,1,0),(9,8,3,0),(10,7,3,1),(11,7,3,0),(12,7,3,2),
            (13,11,2,0),(14,13,3,0),(15,14,4,1),(16,14,4,0),(17,9,4,0),(18,12,4,0);
          INSERT INTO groups VALUES (13,'内置');
          INSERT INTO apps VALUES (15,'日历','com.apple.iCal',NULL),(16,'邮件','com.apple.mail',NULL),
            (17,'不应导入','com.apple.TextEdit',NULL),(18,'备忘录','com.apple.Notes',NULL);
          """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
        let before = try Data(contentsOf: file)
        let library = try XCTUnwrap(LaunchpadImport.read(file))
        XCTAssertEqual(library.pages.map(\.count), [1, 1])
        XCTAssertEqual(library.visibleApps, ["com.apple.mail", "com.apple.iCal", "com.apple.Notes"])
        XCTAssertEqual(library.folders.values.first?.name, "内置")
        XCTAssertEqual(try Data(contentsOf: file), before)
        XCTAssertTrue(library.valid)
    }

    func testGroupRenameMoveOutAndNoNestedFolders() throws {
        var library = sample(5)
        let id = try XCTUnwrap(library.group("a0", with: "a1"))
        XCTAssertEqual(library.pages, [[id,"a2","a3","a4"]])
        library.rename(id, "  办公工具  ")
        library.rename(id, "  ")
        XCTAssertEqual(library.title(id), "办公工具")
        XCTAssertEqual(library.group("a2", with: id), id)
        XCTAssertEqual(library.folders[id]?.pages, [["a1","a0","a2"]])
        XCTAssertNil(library.group(id, with: "a4"))
        library.move(id, to: Location(id), index: 0)
        library.move("a0", to: Location(id), index: 0)
        XCTAssertEqual(library.folders[id]?.pages, [["a0","a1","a2"]])
        for item in ["a1","a2","a0"] { library.move(item, to: Location(), index: .max) }
        XCTAssertNil(library.folders[id])
        XCTAssertEqual(library.pages, [["a3","a4","a1","a2","a0"]])
        XCTAssertTrue(library.valid)
    }

    func testSpillForwardAndKeepPageBoundary() {
        var library = sample(72)
        library.move("a71", to: Location(), index: 0)
        XCTAssertEqual(library.pages.map(\.count), [35,35,2])
        XCTAssertEqual(library.pages[1].first, "a34")
        XCTAssertEqual(library.pages[2], ["a69","a70"])
        library.move("a0", to: Location(nil,3), index: 0)
        XCTAssertEqual(library.pages.map(\.count), [34,35,2,1])
        library.move("a0", to: Location(nil,2), index: 1)
        XCTAssertEqual(library.pages[2], ["a69","a0","a70"])
        XCTAssertTrue(library.valid)
    }

    func testBigFolderAndMovingToNewPage() throws {
        var library = sample(71)
        let id = try XCTUnwrap(library.group("a1", with: "a0"))
        for i in 2..<71 { library.group("a\(i)", with: id) }
        XCTAssertEqual(library.pages, [[id]])
        XCTAssertEqual(library.folders[id]?.pages.map(\.count), [35,35,1])
        library.move("a1", to: Location(id, 2), index: 1)
        XCTAssertEqual(library.folders[id]?.pages.last, ["a70","a1"])
        library.move("a1", to: Location(nil,1), index: 0)
        XCTAssertEqual(library.pages, [[id],["a1"]])
        XCTAssertTrue(library.valid)
    }

    func testAppUpdateUninstallAndBaseline() throws {
        var library = sample(6)
        let id = try XCTUnwrap(library.group("a1", with: "a2"))
        var installed = Array(library.applications.values)
        installed.append(app("excluded"))
        library.reconcile(installed, baseline: true)
        library.hide("a3")
        var updated = installed.filter { $0.id != "a1" && $0.id != "a2" }
        updated.append(app("fresh"))
        updated[updated.firstIndex { $0.id == "a0" }!].path = "/Applications/New Name.app"
        library.reconcile(updated)
        XCTAssertFalse(library.pages[0].contains("excluded"))
        XCTAssertEqual(library.pages[0].last, "fresh")
        XCTAssertFalse(library.visibleApps.contains("a3"))
        XCTAssertEqual(library.applications["a0"]?.path, "/Applications/New Name.app")
        XCTAssertNil(library.folders[id])
        library.restoreHidden()
        XCTAssertTrue(library.visibleApps.contains("a3"))
        XCTAssertTrue(library.valid)
    }

    func testUpgradeWithoutOldDatabaseAndRecoverDamagedFile() throws {
        let storage = try scratch()
        defer { try? FileManager.default.removeItem(at: storage.directory) }
        let original = sample(38)
        try storage.save(original, originalSnapshot: true)
        var next = original
        next.hide("a0")
        try storage.save(next, originalSnapshot: true)
        XCTAssertEqual(try storage.initial(), next)
        XCTAssertEqual(storage.read(storage.original), original)
        XCTAssertEqual(storage.read(storage.previous), original)
        try Data("broken".utf8).write(to: storage.current)
        XCTAssertEqual(storage.load(), original)
        XCTAssertNil(LaunchpadImport.read(storage.current))
        var invalid = next
        invalid.pages.append(["a1"])
        XCTAssertThrowsError(try storage.save(invalid))
        XCTAssertEqual(storage.load(), original)
    }

    func testExistingUnreadableArchiveNeverBecomesAFreshLayout() throws {
        let storage = try scratch()
        defer { try? FileManager.default.removeItem(at: storage.directory) }
        let unknown = Data("unsupported layout".utf8)
        for file in [storage.original, storage.previous, storage.current] {
            try unknown.write(to: file)
            XCTAssertThrowsError(try storage.initial())
            XCTAssertEqual(try Data(contentsOf: file), unknown)
            try FileManager.default.removeItem(at: file)
        }
    }

    func testUpgradeReusesExistingLayoutIncludingFoldersGridAndHiddenApplications() throws {
        let root = try scratch().directory
        defer { try? FileManager.default.removeItem(at: root) }
        let old = LayoutStorage(directory: root.appendingPathComponent("TapTaDa", isDirectory: true))
        var library = sample(85)
        try old.save(library, originalSnapshot: true)
        _ = try XCTUnwrap(library.group("a0", with: "a2", name: "开发"))
        library.hide("a3")
        library.resizeGrid(GridSize(columns: 6, rows: 4))
        try old.save(library)
        let files = [old.current, old.previous, old.original]
        let before = try files.map { try Data(contentsOf: $0) }
        for _ in 0..<2 {
            LayoutStorage.migrateLegacyArchive(in: root)
            let store = LayoutStorage.defaultStore(in: root)
            XCTAssertEqual(try store.initial(), library)
            XCTAssertEqual(try files.map { try Data(contentsOf: $0) }, before)
        }
    }

    func testLauncherAndBothPredecessorsAreExcludedFromScan() throws {
        let directory = try scratch().directory
        defer { try? FileManager.default.removeItem(at: directory) }
        let identifiers = ["com.joshzda.taptada", "local.taptada.launcher", "local.plano.launcher"]
        let known = Dictionary(uniqueKeysWithValues: (identifiers + ["other"]).map {
            ($0, Application(id: $0, name: $0, path: directory.path))
        })
        XCTAssertEqual(Catalog.scan(known: known, roots: []).map(\.id), ["other"])
    }

    func testNoDatabaseCatalogUsesUtilitiesFolderAndNoHelpers() {
        let apps = [app("com.apple.Safari"), app("third"),
                    Application(id: "com.apple.Terminal", name: "终端", path: "/System/Applications/Utilities/Terminal.app")]
        let catalog = Catalog.fresh(apps)
        XCTAssertTrue(catalog.valid)
        XCTAssertEqual(catalog.pages, [["com.apple.Safari","folder-utilities"],["third"]])
        XCTAssertEqual(catalog.folders.values.first?.pages, [["com.apple.Terminal"]])
    }

    func testRearrangingKeepsExactlyOneCopyOfEveryApplication() {
        var layout = sample(148)
        let originals = Set(layout.visibleApps)
        var seed: UInt64 = 17
        func pick(_ limit: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 16) % UInt64(max(1, limit)))
        }
        for _ in 0..<800 {
            let ids = layout.visibleApps
            let top = Array(layout.pages.joined())
            let source = ids[pick(ids.count)]
            switch pick(5) {
            case 0: layout.group(source, with: top[pick(top.count)])
            case 1: layout.move(top[pick(top.count)], to: Location(nil, pick(layout.pages.count + 1)), index: pick(36))
            case 2 where !layout.folders.isEmpty:
                let folder = layout.folders.keys.sorted()[pick(layout.folders.count)]
                layout.move(source, to: Location(folder, pick(3)), index: pick(36))
            default: layout.move(source, to: Location(nil, pick(layout.pages.count)), index: pick(36))
            }
            XCTAssertTrue(layout.valid)
            XCTAssertEqual(originals, Set(layout.visibleApps))
        }
    }
}
