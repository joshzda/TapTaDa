import AppKit
import Carbon.HIToolbox

struct KeyBinding: Codable, Equatable {
    let code: UInt32
    let modifiers: UInt32
    let label: String

    static let optionSpace = KeyBinding(code: UInt32(kVK_Space), modifiers: UInt32(optionKey), label: "空格")
    static let controlOptionSpace = KeyBinding(code: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey), label: "空格")
    static let shiftCommandSpace = KeyBinding(code: UInt32(kVK_Space), modifiers: UInt32(shiftKey | cmdKey), label: "空格")
    static let f4 = KeyBinding(code: UInt32(kVK_F4), modifiers: 0, label: "F4")
    static let disabled = KeyBinding(code: .max, modifiers: 0, label: "关闭")
    static let presets: [KeyBinding] = [.optionSpace, .controlOptionSpace, .shiftCommandSpace, .f4, .disabled]
    private static let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9,
        kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
    private static let symbols = [kVK_Space: "空格", kVK_Return: "↩", kVK_Tab: "⇥", kVK_LeftArrow: "←",
        kVK_RightArrow: "→", kVK_DownArrow: "↓", kVK_UpArrow: "↑", kVK_Delete: "⌫"]
    private static let flags: [(NSEvent.ModifierFlags, Int, String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")
    ]

    var title: String {
        (Self.flags.compactMap { modifiers & UInt32($0.1) != 0 ? $0.2 : nil } + [label]).joined(separator: " ")
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.code == rhs.code && lhs.modifiers == rhs.modifiers }

    static func carbonFlags(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        Self.flags.reduce(0) { $0 | (flags.contains($1.0) ? UInt32($1.1) : 0) }
    }

    static func capture(code: Int, flags: NSEvent.ModifierFlags, characters: String?) -> Self? {
        guard (0...127).contains(code), code != kVK_Escape else { return nil }
        let name: String
        if let number = functionKeys.firstIndex(of: code) {
            name = "F\(number + 1)"
        } else {
            guard !flags.intersection([.command, .control, .option]).isEmpty else { return nil }
            if let special = symbols[code] { name = special }
            else if let characters, characters.count == 1,
                    characters.rangeOfCharacter(from: .controlCharacters) == nil {
                name = characters.uppercased()
            } else { return nil }
        }
        return Self(code: UInt32(code), modifiers: carbonFlags(flags), label: name)
    }

    static func saved(in defaults: UserDefaults) -> Self {
        if let data = defaults.data(forKey: "keyBinding"),
           let binding = try? JSONDecoder().decode(Self.self, from: data),
           binding == .disabled || (binding.code <= 127 &&
            (functionKeys.contains(Int(binding.code)) || binding.modifiers & UInt32(optionKey | controlKey | cmdKey) != 0)) {
            return binding
        }
        // Read the original four presets and the old "off" setting.
        let index = defaults.integer(forKey: "shortcut")
        return presets.indices.contains(index) ? presets[index] : .optionSpace
    }
}

final class Shortcut {
    private static let signature: OSType = 0x54544441 // TTDA
    var action: (() -> Void)?
    private var handler: EventHandlerRef?
    private var reference: EventHotKeyRef?
    private(set) var current: KeyBinding = .disabled
    private(set) var unavailable: KeyBinding?

    func start() {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                id.signature == Shortcut.signature else { return OSStatus(eventNotHandledErr) }
            Unmanaged<Shortcut>.fromOpaque(context).takeUnretainedValue().action?()
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let saved = KeyBinding.saved(in: .standard)
        if !use(saved) {
            unavailable = saved
            _ = use(.controlOptionSpace)
        }
    }

    func matches(_ event: NSEvent) -> Bool {
        current.code == event.keyCode && current.modifiers == KeyBinding.carbonFlags(event.modifierFlags)
    }

    func select(_ key: KeyBinding) -> Bool {
        guard use(key) else { return false }
        unavailable = nil
        UserDefaults.standard.set(try? JSONEncoder().encode(key), forKey: "keyBinding")
        return true
    }

    /// The existing registration only goes away once the replacement succeeds.
    private func use(_ key: KeyBinding) -> Bool {
        if key == current { return true }
        var next: EventHotKeyRef?
        if key != .disabled {
            guard handler != nil else { return false }
            let id = EventHotKeyID(signature: Shortcut.signature, id: key.code)
            let status = RegisterEventHotKey(key.code, key.modifiers, id, GetApplicationEventTarget(), 0, &next)
            guard status == noErr else { return false }
        }
        if let reference { UnregisterEventHotKey(reference) }
        reference = next
        current = key
        return true
    }

    deinit {
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
    }
}
