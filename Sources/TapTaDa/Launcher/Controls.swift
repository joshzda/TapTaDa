import AppKit

/// Keep AppKit's editor, search glyph and cancel button. Only the idle hint
/// is centered. Its drawing offset must never affect the field editor's rect.
private final class SearchCell: NSSearchFieldCell {
    override var wantsNotificationForMarkedText: Bool { true }

    override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let editor = super.setUpFieldEditorAttributes(textObj)
        (editor as? NSTextView)?.insertionPointColor = .white
        return editor
    }

    override func draw(withFrame frame: NSRect, in view: NSView) {
        guard let field = view as? NSSearchField, field.currentEditor() == nil,
              stringValue.isEmpty, let placeholder = placeholderAttributedString else {
            drawInterior(withFrame: frame, in: view)
            return
        }
        let left = field.searchButtonBounds.midX - 6
        let right = field.searchTextBounds.minX + placeholder.size().width
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform()
        transform.translateX(by: (frame.midX - (left + right) / 2).rounded(), yBy: 0)
        transform.concat()
        drawInterior(withFrame: frame, in: view)
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class SearchBar: Canvas {
    let field = NSSearchField()
    var editing: Bool { field.currentEditor() != nil }
    var hasMarkedText: Bool { (field.currentEditor() as? NSTextView)?.hasMarkedText() == true }
    var query: String { field.currentEditor()?.string ?? field.stringValue }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.075).cgColor
        layer?.cornerRadius = 4
        layer?.cornerCurve = .continuous
        layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        layer?.borderWidth = 1
        field.cell = SearchCell(textCell: "")
        field.isEditable = true
        field.isBezeled = true // Retain native text insets while the cell skips the bezel.
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = .white
        field.font = .systemFont(ofSize: 15)
        field.placeholderAttributedString = NSAttributedString(string: "搜索", attributes: [
            .font: NSFont.systemFont(ofSize: 15, weight: .light),
            .foregroundColor: NSColor.white.withAlphaComponent(0.42)
        ])
        field.maximumRecents = 0
        field.usesSingleLineMode = true
        field.setAccessibilityLabel("搜索")
        addSubview(field)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        field.frame = bounds
    }
}

final class PageDots: Canvas {
    private var count = 0
    private var active = 0
    var jump: ((Int) -> Void)?

    func show(_ count: Int, page: Int, at center: CGPoint) {
        self.count = count
        active = page
        isHidden = count < 2
        let width = CGFloat(count) * 20
        frame = CGRect(x: center.x - width / 2, y: center.y - 14, width: width, height: 28)
        needsDisplay = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("第 \(page + 1) 页，共 \(count) 页")
    }

    override func draw(_ dirtyRect: NSRect) {
        for i in 0..<count {
            NSColor.white.withAlphaComponent(i == active ? 1 : 0.28).setFill()
            NSBezierPath(ovalIn: CGRect(x: i * 20 + 6, y: 10, width: 8, height: 8)).fill()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let i = Int(convert(event.locationInWindow, from: nil).x / 20)
        if i >= 0 && i < count { jump?(i) }
    }
}
