import AppKit
import CoreGraphics

/// The Desktop Picture window is the wallpaper as composited for this display
/// and Space. The Finder desktop, icons, menu bar and app windows are separate.
struct DesktopWallpaper {
    let id: CGWindowID
    let bounds: CGRect

    static let level = Int(CGWindowLevelForKey(.desktopWindow))

    static func matches(layer: Int, owner: String, name: String?, frame: CGRect, display: CGRect) -> Bool {
        guard (level - 1...level).contains(layer),
              owner == "com.apple.wallpaper.agent" || owner == "com.apple.dock",
              name.map({ $0.hasPrefix("Wallpaper") || $0.hasPrefix("Desktop Picture") }) ?? true,
              display.width > 0, display.height > 0 else { return false }
        return frame.insetBy(dx: -1, dy: -1).contains(display)
    }

    static func current(on display: CGRect) -> DesktopWallpaper? {
        guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        for info in windows {
            guard let layer = info[kCGWindowLayer as String] as? Int, (level - 1...level).contains(layer),
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let owner = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
                  let geometry = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: geometry),
                  matches(layer: layer, owner: owner, name: info[kCGWindowName as String] as? String,
                          frame: frame, display: display),
                  let number = info[kCGWindowNumber as String] as? CGWindowID,
                  number != kCGNullWindowID else { continue }
            return .init(id: number, bounds: display)
        }
        return nil
    }

    // This legacy Quartz entry point is optional with the macOS 15 SDK.
    // Request only one verified system wallpaper, never a display or window stack.
    private typealias ReadWindow = @convention(c) (CGRect, CGWindowListOption, CGWindowID,
                                                    CGWindowImageOption) -> Unmanaged<CGImage>?
    private static let readWindow: ReadWindow? = {
        guard let module = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let symbol = dlsym(module, "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(symbol, to: ReadWindow.self)
    }()

    func image() -> CGImage? {
        Self.readWindow?(bounds, .optionIncludingWindow, id, [.nominalResolution, .boundsIgnoreFraming])?
            .takeRetainedValue()
    }
}
