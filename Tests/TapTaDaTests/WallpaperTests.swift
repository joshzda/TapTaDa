import AppKit
import XCTest
@testable import TapTaDa
@testable import TapTaDaCore

final class WallpaperTests: XCTestCase {
    func testOnlySystemWallpaperOnTheTargetDisplayIsEligible() {
        let screen = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let adjacent = screen.offsetBy(dx: 1920, dy: 0)
        let layer = DesktopWallpaper.level
        func accepts(_ pid: String, _ name: String?, _ level: Int, frame: CGRect? = nil) -> Bool {
            DesktopWallpaper.matches(layer: level, owner: pid, name: name,
                                     frame: frame ?? screen, display: screen)
        }
        XCTAssertTrue(accepts("com.apple.dock", "Wallpaper-B55CF", layer - 1))
        XCTAssertTrue(accepts("com.apple.wallpaper.agent", "Desktop Picture", layer))
        XCTAssertFalse(accepts("com.apple.dock", "Wallpaper-", layer - 1, frame: adjacent))
        XCTAssertFalse(accepts("com.apple.dock", "Launchpad", layer))
        XCTAssertFalse(accepts("com.apple.dock", "Wallpaper-", 0))
        XCTAssertFalse(accepts("com.apple.finder", nil, Int(CGWindowLevelForKey(.desktopIconWindow))))
        XCTAssertFalse(accepts("other.application", "Wallpaper-", layer))
        XCTAssertFalse(accepts("com.apple.dock", "Wallpaper-", layer, frame: .zero))
    }

    func testWallpaperRejectsTransparentFramesAndPreservesSolidBlack() throws {
        let canvas = try XCTUnwrap(CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let display = CGSize(width: 1920, height: 1080)
        let blank = try XCTUnwrap(canvas.makeImage())
        XCTAssertNil(Wallpaper.render(blank, size: display))
        canvas.setFillColor(gray: 0, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        let black = try XCTUnwrap(canvas.makeImage())
        let image = try XCTUnwrap(Wallpaper.render(black, size: display))
        XCTAssertEqual(image.width, 640)
        XCTAssertEqual(image.height, 360)
        XCTAssertNil(Wallpaper.render(black, size: .zero))
    }

    func testOriginalStoreSurvivesRenameWithoutCopyingOrResetting() throws {
        let support = try scratch().directory
        defer { try? FileManager.default.removeItem(at: support) }
        let fresh = LayoutStorage.defaultStore(in: support)
        XCTAssertEqual(fresh.directory.lastPathComponent, "TapTaDa")
        let old = LayoutStorage(directory: support.appendingPathComponent("Plano"))
        let original = sample(42)
        try old.save(original, originalSnapshot: true)
        var edited = original
        edited.hide("a7")
        try old.save(edited)
        let adopted = LayoutStorage.defaultStore(in: support)
        XCTAssertEqual(adopted.load(), edited)
        XCTAssertEqual(adopted.read(adopted.original), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fresh.current.path))

        let archive = IconArchive(in: old)
        let pinned = try XCTUnwrap(edited.applications["a2"])
        let icon = Data([1, 2, 3])
        try archive.preserve(icon, for: pinned)
        LayoutStorage.migrateLegacyArchive(in: support)
        let migrated = LayoutStorage.defaultStore(in: support)
        XCTAssertEqual(migrated.directory, fresh.directory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.directory.path))
        XCTAssertEqual(migrated.load(), edited)
        XCTAssertEqual(migrated.read(migrated.previous), original)
        XCTAssertEqual(migrated.read(migrated.original), original)
        XCTAssertEqual(try Data(contentsOf: IconArchive(in: migrated).file(for: pinned)), icon)

        // A second installation with its own archive must not replace either copy.
        try old.save(original)
        LayoutStorage.migrateLegacyArchive(in: support)
        XCTAssertEqual(old.load(), original)
        XCTAssertEqual(LayoutStorage.defaultStore(in: support).load(), edited)
    }

    func testStandardGridWithRightDockMatchesNativePositions() {
        let grid = GridMetrics(size: CGSize(width: 1920, height: 1080),
                               insets: NSEdgeInsets(top: 25, left: 0, bottom: 0, right: 60))
        XCTAssertEqual(grid.center(0), CGPoint(x: 275, y: 143))
        XCTAssertEqual(grid.center(7).y, 328)
        XCTAssertEqual(grid.icon, 128)
        XCTAssertEqual(grid.search.midX, 960)
        XCTAssertEqual(grid.search.midY, 37.5)
        XCTAssertEqual(grid.dotsY, 1022)
    }

    @MainActor func testEachLocalDisplayUsesItsOwnWallpaper() throws {
        let env = ProcessInfo.processInfo.environment
        guard let folder = env["TAPTADA_PREVIEWS"] else { throw XCTSkip("Opt-in local wallpaper checks") }
        _ = NSApplication.shared
        let output = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let loader = Wallpaper()
        let screens = NSScreen.screens
        var images: [NSImage] = []
        for (number, screen) in screens.enumerated() {
            let id = try XCTUnwrap(screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID)
            let source = DesktopWallpaper.current(on: CGDisplayBounds(id))
            let started = CACurrentMediaTime()
            var frame: NSImage?
            loader.image(for: screen) { frame = $0 }
            while frame == nil && CACurrentMediaTime() - started < 2 {
                RunLoop.main.run(until: Date().addingTimeInterval(0.005))
            }
            let image = try XCTUnwrap(frame)
            XCTAssertEqual(image.size, screen.frame.size)
            XCTAssertFalse(images.contains { $0 === image })
            images.append(image)
            print("Wallpaper \(id) system layer \(source != nil), ready in \(Int(1000*(CACurrentMediaTime()-started))) ms")
            let cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let png = try XCTUnwrap(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
            try png.write(to: output.appendingPathComponent("wallpaper-\(number).png"))
        }
    }
}
