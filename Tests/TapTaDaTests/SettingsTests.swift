import AppKit
import Carbon.HIToolbox
import XCTest
@testable import TapTaDa
@testable import TapTaDaCore

final class SettingsTests: XCTestCase {
    func testExistingLayoutRoundTripWithNarrowerPagesAndFolders() throws {
        var lib = sample(78)
        let folder = try XCTUnwrap(lib.group("a1", with: "a0"))
        for i in 2..<32 { lib.group("a\(i)", with: folder) }
        let before = lib
        let store = try scratch()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try store.save(before, originalSnapshot: true)
        XCTAssertFalse(try String(contentsOf: store.current).contains("customGrid"))
        let small = GridSize(columns: 5, rows: 4)
        lib.resizeGrid(small)
        XCTAssertEqual(lib.pages.map(\.count), [4,20,15,8])
        XCTAssertEqual(lib.folders[folder]?.pages.map(\.count), [20,12])
        XCTAssertEqual(before.visibleApps, lib.visibleApps)
        XCTAssertTrue(lib.valid)
        try store.save(lib)
        let saved = try XCTUnwrap(store.load())
        XCTAssertEqual(saved.grid, small)
        var back = saved
        back.resizeGrid(GridSize(columns: 6, rows: 4))
        back.resizeGrid(.standard)
        XCTAssertEqual(back, before)
        XCTAssertEqual(store.read(store.original), before)
    }

    func testLargerPagesAllowDragAndNewApplicationsBeyond35() {
        var lib = sample(60)
        lib.resizeGrid(GridSize(columns: 10, rows: 7))
        for i in 35..<60 { lib.move("a\(i)", to: Location(), index: .max) }
        XCTAssertTrue(lib.valid)
        lib.reconcile((0..<71).map { app("a\($0)") })
        XCTAssertEqual(lib.pages.map(\.count), [70,1])
        lib.hide("a0")
        lib.hide("a2")
        lib.restoreHidden("a0")
        XCTAssertEqual(lib.hidden, ["a2"])
        XCTAssertEqual(lib.visibleApps.last, "a0")
        lib.resizeGrid(.standard)
        XCTAssertEqual(lib.pages.map(\.count), [35,33,2])
        XCTAssertTrue(lib.valid)
        lib.resizeGrid(GridSize(columns: 0, rows: Int.max))
        XCTAssertEqual(lib.grid, .standard)
    }

    func testCustomGridGeometry() {
        for columns in GridSize.columnRange {
            for rows in GridSize.rowRange {
                let grid = GridSize(columns: columns, rows: rows)
                for (w,h) in [(540,921), (1024,600), (1512,982), (1920,1080), (3440,1440)] {
                    let edge = NSEdgeInsets(top: 25, left: 0, bottom: 62, right: 0)
                    let size = CGSize(width: w, height: h)
                    let m = GridMetrics(size: size, insets: edge, grid: grid)
                    let last = grid.capacity - 1
                    let info = "\(columns)x\(rows), \(w)x\(h)"
                    XCTAssertGreaterThan(m.tile(0).minY, m.search.maxY, info)
                    XCTAssertLessThan(m.tile(last).maxY, m.dotsY, info)
                    XCTAssertGreaterThan(m.center(0).x, 0)
                    XCTAssertEqual(m.center(0).x + m.center(last).x, 2 * m.centerX)
                    for i in 0...last { XCTAssertEqual(m.hit(m.center(i), count: grid.capacity), i, info) }
                    let f = GridMetrics(size: size, insets: edge, grid: grid, folderRows: rows, folderPaged: true)
                    XCTAssertGreaterThan(f.folderBox.minY, 46, info)
                    XCTAssertTrue(f.folderBox.contains(f.tile(0)), info)
                    XCTAssertTrue(f.folderBox.contains(f.tile(last)), info)
                    XCTAssertLessThan(f.tile(last).maxY, f.dotsY, info)
                }
            }
        }
    }

    func testKeyBindingRestrictionsAndCompatibility() throws {
        let name = "local.taptada.test.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(KeyBinding.saved(in: defaults), .optionSpace)
        for (index, preset) in KeyBinding.presets.enumerated() {
            defaults.set(index, forKey: "shortcut")
            XCTAssertEqual(KeyBinding.saved(in: defaults), preset)
        }
        XCTAssertNil(KeyBinding.capture(code: kVK_ANSI_A, flags: .shift, characters: "A"))
        XCTAssertNil(KeyBinding.capture(code: kVK_ANSI_A, flags: [], characters: "a"))
        XCTAssertNil(KeyBinding.capture(code: kVK_Escape, flags: .command, characters: nil))
        XCTAssertEqual(KeyBinding.capture(code: kVK_F4, flags: .function, characters: nil), .f4)
        let binding = try XCTUnwrap(KeyBinding.capture(code: kVK_ANSI_P, flags: [.option, .command], characters: "p"))
        XCTAssertEqual(binding.title, "⌥ ⌘ P")
        defaults.set(try JSONEncoder().encode(binding), forKey: "keyBinding")
        XCTAssertEqual(KeyBinding.saved(in: defaults), binding)
    }

    func testSettingsMigrationKeepsNewChoicesAndSkipsUnrelatedKeys() throws {
        let name = "local.taptada.migration.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(false, forKey: "showDockIcon")
        let old: [String: Any] = [
            "showDockIcon": true, "showMenuBarIcon": true, "keyBinding": try JSONEncoder().encode(KeyBinding.f4),
            "NSStatusItem Preferred Position Plano": 124, "unrelated": true
        ]
        LauncherOptions.migrateSettings(into: defaults) { $0 == Catalog.legacyID ? old : nil }
        let options = LauncherOptions(defaults: defaults)
        XCTAssertFalse(options.showDockIcon)
        XCTAssertTrue(options.showMenuBarIcon)
        XCTAssertEqual(KeyBinding.saved(in: defaults), .f4)
        XCTAssertEqual(defaults.integer(forKey: "NSStatusItem Preferred Position TapTaDa"), 124)
        XCTAssertNil(defaults.object(forKey: "unrelated"))
        defaults.removeObject(forKey: "keyBinding")
        LauncherOptions.migrateSettings(into: defaults) { $0 == Catalog.legacyID ? old : nil }
        XCTAssertNil(defaults.object(forKey: "keyBinding"))
    }

    func testBundleIDUpgradeKeepsCurrentSettingsAcrossRelaunches() throws {
        let name = "taptada.migration.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let position = "NSStatusItem Preferred Position TapTaDa"
        let previous: [String: Any] = [
            "importedLegacySettings": true, "keyBinding": try JSONEncoder().encode(KeyBinding.f4),
            "showDockIcon": false, "showMenuBarIcon": true, "pinch": true, "firstPage": true,
            "mainScreen": true, "animationSpeed": 1, "corner": 2, "cornerKey": 4, position: 81,
            "unknown": "do not copy"
        ]
        LauncherOptions.migrateSettings(into: defaults) { id in
            XCTAssertEqual(id, "local.taptada.launcher")
            return previous
        }
        let saved = LauncherOptions(defaults: defaults)
        XCTAssertTrue(saved.firstPage && saved.mainScreen && saved.showMenuBarIcon)
        XCTAssertFalse(saved.showDockIcon)
        XCTAssertEqual(saved.animation, .fast)
        XCTAssertEqual(saved.corner, .upperRight)
        XCTAssertEqual(saved.modifier, .command)
        XCTAssertTrue(defaults.bool(forKey: "pinch"))
        XCTAssertEqual(defaults.integer(forKey: position), 81)
        XCTAssertEqual(KeyBinding.saved(in: defaults), .f4)
        XCTAssertNil(defaults.object(forKey: "unknown"))
        XCTAssertNil(defaults.object(forKey: "importedLegacySettings"))

        saved.animation = .off
        saved.showMenuBarIcon = false
        defaults.removeObject(forKey: "keyBinding")
        let relaunched = try XCTUnwrap(UserDefaults(suiteName: name))
        LauncherOptions.migrateSettings(into: relaunched) { _ in
            XCTFail("Updates must not reapply the old preferences")
            return previous
        }
        XCTAssertEqual(LauncherOptions(defaults: relaunched).animation, .off)
        XCTAssertFalse(LauncherOptions(defaults: relaunched).showMenuBarIcon)
        XCTAssertEqual(KeyBinding.saved(in: relaunched), .optionSpace)
    }

    func testMigrationRespectsDisabledShortcutAndDoesNotResurrectPlanoValues() throws {
        let name = "taptada.migration.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(4, forKey: "shortcut")
        let binding = try JSONEncoder().encode(KeyBinding.f4)
        LauncherOptions.migrateSettings(into: defaults) { id in
            id == Catalog.previousID ? ["keyBinding": binding] : ["pinch": true]
        }
        XCTAssertEqual(KeyBinding.saved(in: defaults), .disabled)
        XCTAssertNil(defaults.object(forKey: "pinch"))
    }

    func testOptionsAndCornersOnSecondaryScreen() {
        let name = "local.taptada.options.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let options = LauncherOptions(defaults: defaults)
        XCTAssertFalse(options.firstPage)
        XCTAssertFalse(options.mainScreen)
        XCTAssertEqual(options.animation, .standard)
        XCTAssertEqual(options.corner, .off)
        options.firstPage = true
        options.mainScreen = true
        options.animation = .fast
        options.corner = .upperLeft
        options.modifier = .control
        let saved = LauncherOptions(defaults: defaults)
        XCTAssertTrue(saved.firstPage && saved.mainScreen)
        XCTAssertEqual(saved.animation, .fast)
        let frame = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        XCTAssertTrue(saved.corner.contains(.init(x: -1919, y: 1079), in: frame))
        XCTAssertFalse(saved.corner.contains(.init(x: -1919, y: 0), in: frame))
        XCTAssertFalse(Corner.off.contains(.init(x: -1919, y: 1079), in: frame))
        XCTAssertTrue(saved.modifier.matches([.capsLock, .control]))
        XCTAssertFalse(saved.modifier.matches([.control, .option]))
    }

    func testLauncherIconsPersistIndependentlyWithoutChangingShortcut() throws {
        let name = "local.taptada.icons.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(try JSONEncoder().encode(KeyBinding.f4), forKey: "keyBinding")
        let options = LauncherOptions(defaults: defaults)
        XCTAssertTrue(options.showDockIcon)
        XCTAssertFalse(options.showMenuBarIcon)
        for (dock, menu) in [(true, true), (false, true), (false, false), (true, false)] {
            options.showDockIcon = dock
            options.showMenuBarIcon = menu
            let saved = LauncherOptions(defaults: defaults)
            XCTAssertEqual(saved.showDockIcon, dock)
            XCTAssertEqual(saved.showMenuBarIcon, menu)
            XCTAssertEqual(KeyBinding.saved(in: defaults), .f4)
        }
    }

    @MainActor func testMenuBarButtonLifecycleAndMouseActions() throws {
        _ = NSApplication.shared
        let icon = MenuBarIcon()
        XCTAssertNil(icon.item)
        icon.setVisible(true)
        defer { icon.setVisible(false) }
        let item = try XCTUnwrap(icon.item)
        XCTAssertEqual(item.autosaveName, "TapTaDa")
        let button = try XCTUnwrap(item.button)
        XCTAssertTrue(item.isVisible)
        XCTAssertTrue(button.target === icon)
        XCTAssertNotNil(button.action)
        XCTAssertEqual(button.image?.isTemplate, true)
        XCTAssertFalse(MenuBarIcon.opensMenu(on: .leftMouseUp, modifiers: []))
        XCTAssertTrue(MenuBarIcon.opensMenu(on: .leftMouseUp, modifiers: [.control]))
        XCTAssertTrue(MenuBarIcon.opensMenu(on: .rightMouseUp, modifiers: []))
        icon.setVisible(true)
        XCTAssertTrue(item === icon.item)
        icon.setVisible(false)
        XCTAssertNil(icon.item)
        icon.setVisible(true)
        XCTAssertTrue(icon.item?.isVisible == true)
        XCTAssertFalse(item === icon.item)
    }

    @MainActor func testMenuBarCommandsAndCurrentState() throws {
        _ = NSApplication.shared
        let icon = MenuBarIcon()
        var actions: [MenuBarIcon.Action] = []
        icon.action = { actions.append($0) }
        let menu = icon.menu(showing: false, shortcut: .optionSpace, canScan: true, login: .enabled)
        let commands = menu.items.compactMap { $0 as? ActionItem }
        XCTAssertEqual(commands.map(\.title), ["显示启动台  ⌥ 空格", "重新扫描应用", "登录时启动", "设置…", "关于 TapTaDa", "退出 TapTaDa"])
        XCTAssertEqual(menu.item(withTitle: "设置…")?.keyEquivalent, ",")
        XCTAssertEqual(menu.item(withTitle: "退出 TapTaDa")?.keyEquivalent, "q")
        XCTAssertEqual(menu.item(withTitle: "登录时启动")?.state, .on)
        for item in commands {
            XCTAssertTrue(item.isEnabled)
            item.performAction()
        }
        XCTAssertEqual(actions, [.toggle, .scan, .login, .settings, .about, .quit])
        let shown = icon.menu(showing: true, shortcut: .disabled, canScan: false, login: .requiresApproval)
        XCTAssertNotNil(shown.item(withTitle: "隐藏启动台"))
        XCTAssertEqual(shown.item(withTitle: "重新扫描应用")?.isEnabled, false)
        XCTAssertEqual(shown.item(withTitle: "登录时启动（需批准）…")?.state, .mixed)
        let custom = icon.menu(showing: true, shortcut: .f4, canScan: true, login: .notRegistered)
        XCTAssertNotNil(custom.item(withTitle: "隐藏启动台  F4"))
        XCTAssertEqual(custom.item(withTitle: "登录时启动")?.state, .off)
    }

    func testBetaNumberIsIndependentOfReleaseAndBuildVersions() {
        var info: [String: Any] = ["CFBundleShortVersionString": "1.0.0", "CFBundleVersion": "42"]
        XCTAssertEqual(AppVersion.displayName(from: info), "1.0.0")
        info["TapTaDaBeta"] = 1
        XCTAssertEqual(AppVersion.displayName(from: info), "1.0.0 beta 1")
        info["TapTaDaBeta"] = 2
        XCTAssertEqual(AppVersion.displayName(from: info), "1.0.0 beta 2")
        info["TapTaDaBeta"] = nil
        XCTAssertEqual(AppVersion.displayName(from: info), "1.0.0")
        XCTAssertEqual(AppVersion.displayName(from: nil), "开发版")
    }

    @MainActor func testSettingsSections() throws {
        _ = NSApplication.shared
        let model = LibraryController()
        var lib = sample(140)
        lib.hide("a0")
        lib.hide("a1")
        model.apply(lib, save: false)
        // The test runner has its own bundle. Use the same metadata as the packaged app.
        let plist = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Info.plist")
        let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil) as? [String: Any]
        XCTAssertEqual(info?["CFBundleIdentifier"] as? String, Catalog.selfID)
        XCTAssertEqual(Catalog.selfID, "com.joshzda.taptada")
        let release = try XCTUnwrap(info?["CFBundleShortVersionString"] as? String)
        let version = AppVersion.displayName(from: info)
        if let beta = info?["TapTaDaBeta"] {
            let number = try XCTUnwrap(beta as? Int)
            XCTAssertGreaterThan(number, 0)
            XCTAssertEqual(version, "\(release) beta \(number)")
        } else {
            XCTAssertEqual(version, release)
        }
        let settings = Preferences(model: model, shortcut: Shortcut(), corner: HotCorner(), version: version)
        settings.update()
        let body = try XCTUnwrap(settings.window.contentView)
        for i in 0..<3 {
            settings.selectSection(i)
            body.layoutSubtreeIfNeeded()
            let visible = body.subviews.compactMap { $0 as? SettingsPage }.filter { !$0.isHidden }
            XCTAssertEqual(visible.count, 1)
            let page = try XCTUnwrap(visible.first)
            XCTAssertTrue(body.bounds.contains(page.frame), "Section \(i) \(page.frame) \(body.bounds)")
            XCTAssertGreaterThan(page.frame.height, 220)
            let footer = try XCTUnwrap(body.subviews.compactMap { $0 as? NSTextField }.first)
            XCTAssertEqual(footer.stringValue, "TapTaDa \(version)")
            XCTAssertFalse(footer.isHidden)
            XCTAssertTrue(body.bounds.contains(footer.frame))
            XCTAssertEqual(footer.frame.midX, body.bounds.midX, accuracy: 1)
            XCTAssertGreaterThanOrEqual(page.frame.minY - footer.frame.maxY, 8)
            if let out = ProcessInfo.processInfo.environment["TAPTADA_PREVIEWS"] {
                let path = URL(fileURLWithPath: out, isDirectory: true)
                try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
                let rep = try XCTUnwrap(body.bitmapImageRepForCachingDisplay(in: body.bounds))
                body.cacheDisplay(in: body.bounds, to: rep)
                try rep.representation(using: .png, properties: [:])!.write(to: path.appendingPathComponent("settings\(i).png"))
            }
        }
    }
}
