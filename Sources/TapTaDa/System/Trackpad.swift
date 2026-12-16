import AppKit
import TapTaDaCore

/// Optional, disabled by default. No dependency on private libraries at link
/// time. The launcher, its shortcut and normal scrolling work without this.
final class Trackpad {
    static let shared = Trackpad()
    var action: ((Pinch.Direction) -> Void)?
    private let lock = NSLock()
    private var gestures: [UInt: Pinch] = [:]
    private var list: CFArray?
    private var api: Interface?
    var enabled: Bool { list != nil }

    private typealias Device = UnsafeRawPointer
    private typealias ContactHandler = @convention(c) (Device, UnsafeRawPointer?, Int32, Double, Int32) -> Int32
    private typealias Registration = @convention(c) (Device, ContactHandler) -> Void
    private typealias ListQuery = @convention(c) () -> Unmanaged<CFArray>?
    private typealias Start = @convention(c) (Device, Int32) -> Void
    private typealias Stop = @convention(c) (Device) -> Void
    private typealias IsRunning = @convention(c) (Device) -> Bool

    private struct Interface {
        let devices: ListQuery
        let attach: Registration
        let detach: Registration
        let start: Start
        let stop: Stop
        let running: IsRunning

        init?() {
            let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
            guard let library = dlopen(path, RTLD_LAZY | RTLD_LOCAL),
                  let create = dlsym(library, "MTDeviceCreateList"),
                  let register = dlsym(library, "MTRegisterContactFrameCallback"),
                  let unregister = dlsym(library, "MTUnregisterContactFrameCallback"),
                  let begin = dlsym(library, "MTDeviceStart"),
                  let end = dlsym(library, "MTDeviceStop"),
                  let active = dlsym(library, "MTDeviceIsRunning") else { return nil }
            devices = unsafeBitCast(create, to: ListQuery.self)
            attach = unsafeBitCast(register, to: Registration.self)
            detach = unsafeBitCast(unregister, to: Registration.self)
            start = unsafeBitCast(begin, to: Start.self)
            stop = unsafeBitCast(end, to: Stop.self)
            running = unsafeBitCast(active, to: IsRunning.self)
        }
    }

    func start() -> Bool {
        if enabled { return true }
        if api == nil { api = Interface() }
        guard let api, let devices = api.devices()?.takeRetainedValue() else { return false }
        list = devices
        var any = false
        for i in 0..<CFArrayGetCount(devices) {
            guard let device = CFArrayGetValueAtIndex(devices, i) else { continue }
            api.attach(device, Self.callback)
            api.start(device, 0)
            if api.running(device) { any = true }
        }
        if !any { stop() }
        return any
    }

    func stop() {
        guard let list, let api else { return }
        self.list = nil
        for i in 0..<CFArrayGetCount(list) {
            guard let device = CFArrayGetValueAtIndex(list, i) else { continue }
            api.detach(device, Self.callback)
            api.stop(device)
        }
        lock.lock()
        gestures.removeAll()
        lock.unlock()
    }

    private static let callback: ContactHandler = { device, data, count, time, _ in
        shared.receive(UInt(bitPattern: device), data: data, count: Int(count), time: time)
        return 0
    }

    private func receive(_ key: UInt, data: UnsafeRawPointer?, count: Int, time: Double) {
        lock.lock()
        defer { lock.unlock() }
        guard count == 4 || count == 5, let data else {
            if count < 3 { gestures[key] = nil }
            return
        }
        // 64-bit MTContact ABI. Read only the normalized position and contact
        // phase of a 4/5-finger frame. Reject hover, lift, or unknown values.
        var x = 0.0, y = 0.0, sumSquares = 0.0
        for i in 0..<count {
            let record = data.advanced(by: i * 96)
            let phase = record.loadUnaligned(fromByteOffset: 20, as: Int32.self)
            let u = Double(record.loadUnaligned(fromByteOffset: 32, as: Float.self))
            let v = Double(record.loadUnaligned(fromByteOffset: 36, as: Float.self))
            guard (3...4).contains(phase), (0...1).contains(u), (0...1).contains(v) else { return }
            x += u
            y += v
            sumSquares += u * u + v * v
        }
        x /= Double(count)
        y /= Double(count)
        let radius = sqrt(max(0, sumSquares / Double(count) - x * x - y * y))
        let direction = gestures[key, default: Pinch()].update(time: time, fingers: count,
                                        radius: radius, center: .init(x: x, y: y))
        if let direction {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.enabled else { return }
                self.action?(direction)
            }
        }
    }
}
