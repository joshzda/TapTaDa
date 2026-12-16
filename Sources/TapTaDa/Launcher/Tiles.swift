import AppKit
import TapTaDaCore

class Canvas: NSView {
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }
    required init?(coder: NSCoder) { fatalError() }
}

enum Motion {
    static var enabled: Bool {
        LauncherOptions.shared.animation != .off && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    static func duration(_ standard: Double) -> Double { standard * LauncherOptions.shared.animation.factor }

    static func preferDisplayRate(_ animation: CAAnimation, on view: NSView) {
        guard let screen = view.window?.screen, screen.maximumFramesPerSecond > 60 else { return }
        let rate = Float(screen.maximumFramesPerSecond)
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: rate, preferred: rate)
    }

    static func fade(_ view: NSView, visible: Bool, duration: Double) {
        guard enabled, let layer = view.layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        let current = layer.animation(forKey: "fade") == nil ? nil : layer.presentation()?.opacity
        fade.fromValue = current ?? (visible ? 0 : layer.opacity)
        fade.toValue = visible ? layer.opacity : 0
        fade.duration = self.duration(duration)
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        fade.isRemovedOnCompletion = visible
        fade.fillMode = .forwards
        preferDisplayRate(fade, on: view)
        layer.add(fade, forKey: "fade")
    }

    /// AppKit owns the backing layer's anchor (often 0,0). Translate the
    /// transform around the icon's centre without changing the view's frame.
    static func centered(_ transform: CATransform3D, on layer: CALayer, pivot: CGPoint? = nil) -> CATransform3D {
        let x = (pivot?.x ?? layer.bounds.midX) - layer.bounds.width * layer.anchorPoint.x
        let y = (pivot?.y ?? layer.bounds.midY) - layer.bounds.height * layer.anchorPoint.y
        var result = transform
        result.m41 += x - x * transform.m11 - y * transform.m21
        result.m42 += y - x * transform.m12 - y * transform.m22
        return result
    }

    static func zoom(_ view: NSView, from: CGFloat, to: CGFloat = 1,
                     offset: CGPoint = .zero, destination: CGPoint = .zero, duration: Double = 0.22,
                     pivot: CGPoint? = nil) {
        guard enabled, let layer = view.layer else { return }
        func transform(_ scale: CGFloat, _ shift: CGPoint) -> CATransform3D {
            var t = CATransform3DMakeScale(scale, scale, 1)
            t.m41 = shift.x
            t.m42 = shift.y
            return centered(t, on: layer, pivot: pivot)
        }
        let anim = CABasicAnimation(keyPath: "transform")
        let current = layer.animation(forKey: "zoom") == nil ? nil : layer.presentation()?.transform
        anim.fromValue = current ?? transform(from, offset)
        anim.toValue = transform(to, destination)
        anim.duration = self.duration(duration)
        anim.isRemovedOnCompletion = to == 1 && destination == .zero
        anim.fillMode = .forwards
        anim.timingFunction = to < 1
            ? CAMediaTimingFunction(controlPoints: 0.28, 0.22, 0.30, 1)
            : CAMediaTimingFunction(controlPoints: 0.24, 0.68, 0.25, 1)
        preferDisplayRate(anim, on: view)
        layer.add(anim, forKey: "zoom")
    }
}

/// Each icon is rasterized once at the current backing scale. Dragging, paging
/// and the edit animation then move composited layers without redrawing text.
final class Tile: Canvas {
    let id: String
    let title: String
    let folder: Bool
    private let iconSize: CGFloat
    private let fontSize: CGFloat
    private var images: [String: NSImage] = [:]
    private lazy var halo: CALayer = {
        let ring = CALayer()
        ring.frame = iconRect.insetBy(dx: -4, dy: -4)
        ring.cornerRadius = iconSize * 0.21
        ring.cornerCurve = .continuous
        ring.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor
        ring.borderColor = NSColor.white.withAlphaComponent(0.34).cgColor
        ring.borderWidth = 1
        ring.opacity = 0
        layer?.addSublayer(ring)
        return ring
    }()
    private(set) var previewIDs: [String] = []
    var highlighted = false { didSet { if oldValue != highlighted { needsDisplay = true } } }
    var pressed = false { didSet { if oldValue != pressed { needsDisplay = true } } }
    var target = false { didSet { if oldValue != target { updateTarget() } } }
    var showRemove = false { didSet { if oldValue != showRemove { needsDisplay = true } } }
    var activate: (() -> Void)?

    init(_ id: String, library: Library, metrics: GridMetrics, index: Int) {
        self.id = id
        title = library.title(id)
        let group = library.folders[id]
        folder = group != nil
        iconSize = metrics.icon
        fontSize = metrics.text
        super.init(frame: metrics.tile(index))
        clipsToBounds = false
        setAccessibilityElement(true)
        setAccessibilityLabel(title)
        setAccessibilityRole(.button)
        setAccessibilityRoleDescription(folder ? "文件夹" : "应用")
        toolTip = title.count > 14 ? title : nil
        updatePreview(library)
    }

    func updatePreview(_ library: Library, excluding dragged: String? = nil) {
        let items = library.folders[id].map { Array($0.pages.joined().lazy.filter { $0 != dragged }.prefix(9)) } ?? [id]
        guard items != previewIDs else { return }
        previewIDs = items
        images = images.filter { items.contains($0.key) }
        needsDisplay = true
        for key in items where images[key] == nil {
            if let app = library.applications[key] {
                Artwork.shared.fetch(app) { [weak self] image in
                    guard let self, self.previewIDs.contains(key) else { return }
                    self.images[key] = image
                    self.needsDisplay = true
                }
            }
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityPerformPress() -> Bool { activate?(); return true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var iconRect: CGRect {
        CGRect(x: ((bounds.width - iconSize) / 2).rounded(), y: 5, width: iconSize, height: iconSize)
    }

    var iconCenter: CGPoint { CGPoint(x: iconRect.midX, y: iconRect.midY) }

    func miniRect(_ index: Int) -> CGRect {
        let visible = iconRect.insetBy(dx: iconSize * 0.104, dy: iconSize * 0.104)
        let mini = visible.width * 0.211
        let step = visible.width * 0.268
        return CGRect(x: visible.midX + CGFloat(index % 3 - 1) * step - mini / 2,
                      y: visible.midY + CGFloat(index / 3 - 1) * step - mini / 2,
                      width: mini, height: mini)
    }

    private func updateTarget() {
        // The highlight can reverse repeatedly without redrawing the icon
        // or crossfading the incoming tile with the folder contents.
        let start = halo.presentation()?.opacity ?? halo.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        halo.opacity = target ? 1 : 0
        CATransaction.commit()
        halo.removeAnimation(forKey: "target")
        guard Motion.enabled, start != halo.opacity else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = start
        fade.toValue = halo.opacity
        fade.duration = Motion.duration(target ? 0.12 : 0.09)
        Motion.preferDisplayRate(fade, on: self)
        halo.add(fade, forKey: "target")
    }

    var badge: CGRect {
        CGRect(x: iconRect.minX + iconSize * 0.10 - 9, y: iconRect.minY + iconSize * 0.10 - 9,
               width: 19, height: 19)
    }

    static let insertionKey = "tileInsertion"

    func makeRoom(in destination: CGRect, pitch: CGFloat, at time: CFTimeInterval, delay: TimeInterval) {
        guard let layer, Motion.enabled else { frame = destination; return }
        let previous = layer.animation(forKey: Self.insertionKey)
        let visible = layer.presentation()
        let start = visible?.position ?? (previous as? CABasicAnimation)?.fromValue as? CGPoint ?? layer.position
        let opacity = visible?.opacity ?? layer.opacity
        // Use the actual on-screen position if the drag changes direction.
        // Layout and hit testing can move to the new slot immediately.
        frame = destination
        layer.removeAnimation(forKey: Self.insertionKey)
        let end = layer.position
        guard start != end || opacity < 1 else { return }
        let distance = hypot(start.x - end.x, start.y - end.y)
        let duration = Motion.duration(0.10 + 0.11 * sqrt(min(1, distance / pitch)))
        let animation: CAAnimation
        if abs(start.x - end.x) > pitch * 1.5 {
            animation = wrapRow(from: start, to: end, pitch: pitch, opacity: opacity, duration: duration)
        } else {
            let move = CABasicAnimation(keyPath: "position")
            move.fromValue = start
            move.toValue = end
            move.timingFunction = CAMediaTimingFunction(controlPoints: 0.30, 0.10, 0.43, 1)
            if opacity < 1 {
                // A reversal may catch an icon part way through a row wrap.
                let restore = CABasicAnimation(keyPath: "opacity")
                restore.fromValue = opacity
                restore.toValue = 1
                restore.duration = duration * 0.5
                move.duration = duration
                let group = CAAnimationGroup()
                group.animations = [move, restore]
                animation = group
            } else {
                animation = move
            }
        }
        animation.duration = duration
        animation.beginTime = layer.convertTime(time, from: nil) + (previous == nil ? delay : 0)
        animation.fillMode = .backwards
        Motion.preferDisplayRate(animation, on: self)
        layer.add(animation, forKey: Self.insertionKey)
    }

    // Wrap at the row ends, never fly diagonally over the intervening icons.
    private func wrapRow(from start: CGPoint, to end: CGPoint, pitch: CGFloat,
                         opacity: Float, duration: TimeInterval) -> CAAnimationGroup {
        let shift = (start.x > end.x ? 1 : -1) * pitch * 0.32
        let move = CAKeyframeAnimation(keyPath: "position")
        move.values = [start, CGPoint(x: start.x + shift, y: start.y),
                       CGPoint(x: end.x - shift, y: end.y), end]
        move.keyTimes = [0, 0.48, 0.52, 1]
        move.timingFunctions = [.init(name: .easeIn), .init(name: .linear), .init(name: .easeOut)]
        move.duration = duration
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [opacity, 0, 0, 1]
        fade.keyTimes = move.keyTimes
        fade.duration = duration
        let group = CAAnimationGroup()
        group.animations = [move, fade]
        return group
    }

    func jiggle(_ active: Bool) {
        if !active || !Motion.enabled {
            layer?.removeAnimation(forKey: "jiggle")
        } else if let layer, layer.animation(forKey: "jiggle") == nil {
            let animation = CABasicAnimation(keyPath: "transform")
            animation.fromValue = Motion.centered(CATransform3DMakeRotation(-0.025, 0, 0, 1), on: layer)
            animation.toValue = Motion.centered(CATransform3DMakeRotation(0.025, 0, 0, 1), on: layer)
            animation.autoreverses = true
            animation.duration = Double.random(in: 0.096...0.125)
            animation.timeOffset = Double.random(in: 0...0.18)
            animation.repeatCount = .infinity
            layer.add(animation, forKey: "jiggle")
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = iconRect
        let visible = rect.insetBy(dx: iconSize * 0.104, dy: iconSize * 0.104)
        NSGraphicsContext.current?.imageInterpolation = .high
        if highlighted {
            NSColor.white.withAlphaComponent(0.23).setFill()
            NSBezierPath(roundedRect: rect, xRadius: iconSize * 0.2, yRadius: iconSize * 0.2).fill()
        }
        if folder {
            let radius = visible.width * 0.185
            let box = NSBezierPath(roundedRect: visible, xRadius: radius, yRadius: radius)
            NSColor.white.withAlphaComponent(pressed ? 0.33 : 0.52).setFill()
            box.fill()
            for (i, key) in previewIDs.enumerated() {
                images[key]?.draw(in: miniRect(i), from: .zero, operation: .sourceOver,
                                  fraction: pressed ? 0.68 : 1, respectFlipped: true, hints: nil)
            }
        } else if let image = images[id] {
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            if id == "com.apple.iCal" { drawDate(in: visible) }
            if pressed {
                NSColor.black.withAlphaComponent(0.27).setFill()
                NSBezierPath(roundedRect: visible, xRadius: visible.width * 0.22,
                             yRadius: visible.width * 0.22).fill()
            }
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingMiddle
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.62)
        shadow.shadowBlurRadius = 2.7
        shadow.shadowOffset = NSSize(width: 0, height: -0.7)
        let label = CGRect(x: 1, y: rect.maxY + 1, width: bounds.width - 2, height: fontSize + 7)
        (title as NSString).draw(in: label, withAttributes: [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .regular),
            .foregroundColor: NSColor.white, .paragraphStyle: paragraph, .shadow: shadow
        ])
        if showRemove {
            NSColor(white: 0.95, alpha: 1).setFill()
            NSBezierPath(ovalIn: badge).fill()
            let cross = NSBezierPath()
            cross.lineWidth = 1.45
            cross.lineCapStyle = .round
            for y in [-3.3, 3.3] {
                cross.move(to: NSPoint(x: badge.midX - 3.3, y: badge.midY - y))
                cross.line(to: NSPoint(x: badge.midX + 3.3, y: badge.midY + y))
            }
            NSColor.darkGray.setStroke()
            cross.stroke()
        }
    }
}

private extension Tile {
    func drawDate(in rect: CGRect) {
        let now = Calendar(identifier: .gregorian).dateComponents([.day, .month], from: Date())
        guard let day = now.day, let month = now.month else { return }
        let w = rect.width
        let radius = w * 0.218
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let clip = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        clip.addClip()
        NSGradient(starting: NSColor(white: 1, alpha: 1), ending: NSColor(white: 0.965, alpha: 1))?
            .draw(in: rect, angle: 90)
        let bar = CGRect(x: rect.minX, y: rect.minY, width: w, height: w * 0.31)
        NSGradient(starting: NSColor(srgbRed: 1, green: 0.42, blue: 0.38, alpha: 1),
                   ending: NSColor(srgbRed: 0.94, green: 0.25, blue: 0.22, alpha: 1))?.draw(in: bar, angle: 90)
        func draw(_ value: String, font: NSFont, color: NSColor, mid: CGFloat) {
            let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let size = (value as NSString).size(withAttributes: style)
            (value as NSString).draw(at: CGPoint(x: rect.midX - size.width / 2, y: mid - size.height / 2),
                                     withAttributes: style)
        }
        draw("\(month)月", font: .systemFont(ofSize: w * 0.182, weight: .bold), color: .white, mid: bar.midY)
        draw("\(day)", font: .systemFont(ofSize: w * 0.60, weight: .light),
             color: NSColor(white: 0.12, alpha: 1), mid: rect.minY + w * 0.637)
    }
}
