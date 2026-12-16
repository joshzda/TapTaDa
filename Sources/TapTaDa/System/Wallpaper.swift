import AppKit
import CoreImage
import ImageIO

/// Cache only the small, already blurred result in memory. Refresh on demand
/// since dynamic wallpapers can change without the file URL ever changing.
final class Wallpaper {
    static let shared = Wallpaper()
    private let queue = DispatchQueue(label: "taptada.wallpaper", qos: .userInitiated)
    private struct Entry {
        let image: NSImage
        let time: TimeInterval
    }
    private var images: [CGDirectDisplayID: Entry] = [:]
    private var waiting: [CGDirectDisplayID: [(NSImage?) -> Void]] = [:]
    private var generation = 0

    func invalidate() {
        generation += 1
        images.removeAll()
        waiting.removeAll()
    }

    func image(for screen: NSScreen, completion: @escaping (NSImage?) -> Void) {
        guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID else {
            completion(nil)
            return
        }
        let size = screen.frame.size
        if let cached = images[id], cached.image.size == size {
            let age = CACurrentMediaTime() - cached.time
            if age < 3 { completion(cached.image) }
            if age < 0.4 { return }
        }
        waiting[id, default: []].append(completion)
        guard waiting[id]?.count == 1 else { return }
        let request = generation
        let bounds = CGDisplayBounds(id)
        let finish: (CGImage?) -> Void = { [self] result in
            guard request == generation else { return }
            if let result {
                let image = NSImage(cgImage: result, size: size)
                images[id] = Entry(image: image, time: CACurrentMediaTime())
            }
            let image = images[id]?.image
            waiting.removeValue(forKey: id)?.forEach { $0(image) }
        }
        queue.async { [self] in
            let result = autoreleasepool {
                DesktopWallpaper.current(on: bounds)?.image().flatMap { Self.render($0, size: size) }
            }
            DispatchQueue.main.async { [self] in
                guard request == generation else { return }
                if let result { finish(result); return }
                guard let current = NSScreen.screens.first(where: {
                    ($0.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID) == id
                }), let url = NSWorkspace.shared.desktopImageURL(for: current) else { finish(nil); return }
                queue.async {
                    let fallback = autoreleasepool {
                        Self.thumbnail(at: url).flatMap { Self.render($0, size: size) }
                    }
                    DispatchQueue.main.async { finish(fallback) }
                }
            }
        }
    }

    static func thumbnail(at url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src, CGImageSourceGetPrimaryImageIndex(src), [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024
        ] as CFDictionary)
    }

    private static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let context = CIContext(options: [
        .useSoftwareRenderer: true, .cacheIntermediates: false, .workingColorSpace: srgb
    ])

    /// Match Launchpad's blur in logical points. The sRGB matrix scales
    /// luminance by 0.55 and retains chroma to keep the wallpaper's hues.
    static func render(_ source: CGImage, size: CGSize) -> CGImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let ratio = min(1, 640 / max(size.width, size.height))
        let bounds = CGRect(x: 0, y: 0, width: (size.width * ratio).rounded(),
                            height: (size.height * ratio).rounded())
        let scale = max(bounds.width / CGFloat(source.width), bounds.height / CGFloat(source.height))
        let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
            tx: (bounds.width - CGFloat(source.width) * scale) / 2,
            ty: (bounds.height - CGFloat(source.height) * scale) / 2)
        let scaled = CIImage(cgImage: source).transformed(by: transform).cropped(to: bounds)
        let filtered = scaled.clampedToExtent()
            .applyingGaussianBlur(sigma: 28 * ratio)
            .cropped(to: bounds)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.8965, y: -0.3147, z: -0.0318, w: 0),
                "inputGVector": CIVector(x: -0.0935, y: 0.6753, z: -0.0318, w: 0),
                "inputBVector": CIVector(x: -0.0935, y: -0.3147, z: 0.9582, w: 0),
                "inputBiasVector": CIVector(x: 0.055, y: 0.055, z: 0.055, w: 0)
            ])
        guard let result = context.createCGImage(filtered, from: bounds, format: .RGBA8, colorSpace: srgb)
        else { return nil }
        // Quartz may return transparent black when a wallpaper disappears
        // during a Space transition. Do not replace a valid image with it.
        var pixel: UInt32 = 0
        guard let probe = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8,
            bytesPerRow: 4, space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                CGBitmapInfo.byteOrder32Big.rawValue) else { return nil }
        probe.draw(result, in: CGRect(x: -bounds.midX, y: -bounds.midY, width: bounds.width, height: bounds.height))
        return pixel.bigEndian & 0xff > 0 ? result : nil
    }
}
