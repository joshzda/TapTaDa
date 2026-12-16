import AppKit
import ImageIO
import TapTaDaCore

final class Artwork {
    static let shared = Artwork()

    private let archive = IconArchive(in: .standard)
    private let cache = NSCache<NSString, NSImage>()
    private let queue = DispatchQueue(label: "taptada.icons", qos: .userInitiated)
    private var pending: [String: [(NSImage) -> Void]] = [:]
    private init() { cache.totalCostLimit = 32 * 1024 * 1024 }

    // Requests originate on the main thread. Multiple previews share one decode.
    func fetch(_ app: Application, completion: @escaping (NSImage) -> Void) {
        let key = "\(app.id)@\(app.modified)"
        if let ready = cache.object(forKey: key as NSString) {
            completion(ready)
            return
        }
        pending[key, default: []].append(completion)
        guard pending[key]?.count == 1 else { return }
        queue.async { [self] in
            autoreleasepool {
                let image = load(app)
                DispatchQueue.main.async { [self] in
                    cache.setObject(image, forKey: key as NSString, cost: 256 * 256 * 4)
                    pending.removeValue(forKey: key)?.forEach { $0(image) }
                }
            }
        }
    }

    private func load(_ app: Application) -> NSImage {
        let url = archive.file(for: app)
        let side = NSSize(width: 128, height: 128)
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let decoded = CGImageSourceCreateImageAtIndex(source, 0, [
               kCGImageSourceShouldCacheImmediately: true
           ] as CFDictionary) {
            return NSImage(cgImage: decoded, size: side)
        }
        let native = NSWorkspace.shared.icon(forFile: app.path)
        native.size = side
        var rect = NSRect(origin: .zero, size: side)
        guard let cg = native.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return native }
        return NSImage(cgImage: cg, size: side)
    }
}
