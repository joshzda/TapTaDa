import AppKit
import TapTaDaCore

enum AnimationSpeed: Int, CaseIterable {
    case standard, fast, off
    var title: String { ["标准", "快速", "关闭"][rawValue] }
    var factor: Double { [1, 0.55, 0][rawValue] }
}

enum Corner: Int, CaseIterable {
    case off, upperLeft, upperRight, lowerLeft, lowerRight
    var title: String { ["关闭", "左上角", "右上角", "左下角", "右下角"][rawValue] }

    func contains(_ point: CGPoint, in frame: CGRect) -> Bool {
        guard self != .off, frame.contains(point) else { return false }
        let x = self == .upperLeft || self == .lowerLeft ? point.x - frame.minX : frame.maxX - point.x
        let y = self == .upperLeft || self == .upperRight ? frame.maxY - point.y : point.y - frame.minY
        return x <= 4 && y <= 4
    }
}

enum CornerKey: Int, CaseIterable {
    case none, option, control, shift, command
    var title: String { ["无修饰键", "⌥ Option", "⌃ Control", "⇧ Shift", "⌘ Command"][rawValue] }
    var flags: NSEvent.ModifierFlags { [[], .option, .control, .shift, .command][rawValue] }
    func matches(_ flags: NSEvent.ModifierFlags) -> Bool {
        self.flags == flags.intersection([.command, .option, .control, .shift])
    }
}

final class LauncherOptions {
    static let shared = LauncherOptions()

    // Run before the first read of .shared. Prefer the last TapTaDa installation
    // as a whole so a setting deliberately cleared there stays cleared.
    static func migrateSettings(into defaults: UserDefaults,
                                readDomain: (String) -> [String: Any]? = UserDefaults.standard.persistentDomain(forName:)) {
        let marker = "migratedLauncherPreferences"
        guard !defaults.bool(forKey: marker) else { return }
        let previous = readDomain(Catalog.previousID)
        let source = previous?.isEmpty == false ? previous : readDomain(Catalog.legacyID)
        guard let source, !source.isEmpty else { return }

        let position = "NSStatusItem Preferred Position "
        for key in ["pinch", "showMenuBarIcon", "showDockIcon", "mainScreen", "firstPage",
                    "animationSpeed", "corner", "cornerKey"] where defaults.object(forKey: key) == nil {
            if let value = source[key] { defaults.set(value, forKey: key) }
        }
        // Both keys describe the same choice. Never let an old custom shortcut
        // override a preset (including "off") selected in the destination.
        if defaults.object(forKey: "keyBinding") == nil, defaults.object(forKey: "shortcut") == nil {
            for key in ["keyBinding", "shortcut"] {
                if let value = source[key] { defaults.set(value, forKey: key) }
            }
        }
        if defaults.object(forKey: position + "TapTaDa") == nil,
           let value = source[position + "TapTaDa"] ?? source[position + "Plano"] {
            defaults.set(value, forKey: position + "TapTaDa")
        }
        defaults.set(true, forKey: marker)
    }

    private let defaults: UserDefaults
    var showMenuBarIcon: Bool { didSet { defaults.set(showMenuBarIcon, forKey: "showMenuBarIcon") } }
    var showDockIcon: Bool { didSet { defaults.set(showDockIcon, forKey: "showDockIcon") } }
    var mainScreen: Bool { didSet { defaults.set(mainScreen, forKey: "mainScreen") } }
    var firstPage: Bool { didSet { defaults.set(firstPage, forKey: "firstPage") } }
    var animation: AnimationSpeed { didSet { defaults.set(animation.rawValue, forKey: "animationSpeed") } }
    var corner: Corner { didSet { defaults.set(corner.rawValue, forKey: "corner") } }
    var modifier: CornerKey { didSet { defaults.set(modifier.rawValue, forKey: "cornerKey") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showMenuBarIcon = defaults.bool(forKey: "showMenuBarIcon")
        showDockIcon = defaults.object(forKey: "showDockIcon") as? Bool ?? true
        mainScreen = defaults.bool(forKey: "mainScreen")
        firstPage = defaults.bool(forKey: "firstPage")
        animation = AnimationSpeed(rawValue: defaults.integer(forKey: "animationSpeed")) ?? .standard
        corner = Corner(rawValue: defaults.integer(forKey: "corner")) ?? .off
        modifier = CornerKey(rawValue: defaults.integer(forKey: "cornerKey")) ?? .none
    }
}

/// No polling or modifications to the Dock's own hot corners. Only subscribe to
/// pointer movement when the user has selected a corner in TapTaDa.
final class HotCorner {
    private var local: Any?
    private var global: Any?
    private var pending: DispatchWorkItem?
    private var entered: CGRect?
    var trigger: (() -> Void)?

    func configure() {
        stop()
        guard LauncherOptions.shared.corner != .off else { return }
        local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.moved()
            return event
        }
        global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            self?.moved()
        }
    }

    func stop() {
        if let local { NSEvent.removeMonitor(local) }
        if let global { NSEvent.removeMonitor(global) }
        local = nil
        global = nil
        pending?.cancel()
        pending = nil
        entered = nil
    }

    private func currentFrame() -> CGRect? {
        let options = LauncherOptions.shared
        guard NSEvent.pressedMouseButtons == 0, options.modifier.matches(NSEvent.modifierFlags) else { return nil }
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { options.corner.contains(point, in: $0.frame) }?.frame
    }

    private func moved() {
        let next = currentFrame()
        guard entered != next else { return }
        entered = next
        pending?.cancel()
        guard let next else { return }
        let dwell = DispatchWorkItem { [weak self] in
            guard let self, self.entered == next else { return }
            guard self.currentFrame() == next else { self.entered = nil; return }
            self.trigger?()
        }
        pending = dwell
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: dwell)
    }
}
