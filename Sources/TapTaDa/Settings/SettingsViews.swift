import AppKit
import TapTaDaCore

/// A compact form built from standard AppKit controls. The system supplies
/// appearance, focus rings, menus, keyboard navigation and accessibility.
final class SettingsPage: NSStackView {
    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 14
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }

    func group(_ rows: [NSView]) {
        let box = NSBox()
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.cornerRadius = 10
        box.fillColor = .controlBackgroundColor.withAlphaComponent(0.57)
        box.borderColor = .separatorColor.withAlphaComponent(0.18)
        box.borderWidth = 1
        box.contentViewMargins = .zero
        addArrangedSubview(box)
        box.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        let content = box.contentView!
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 15),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -15),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        ])
        for row in rows {
            if !stack.arrangedSubviews.isEmpty {
                let separator = NSBox()
                separator.boxType = .separator
                stack.addArrangedSubview(separator)
                separator.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    @discardableResult
    func note(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.textColor = .secondaryLabelColor
        label.font = .systemFont(ofSize: 12)
        label.maximumNumberOfLines = 3
        addArrangedSubview(label)
        label.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        return label
    }

    static func row(_ title: String, _ controls: NSView..., detail: String? = nil) -> NSView {
        let label = NSTextField(labelWithString: title)
        var start: NSView = label
        if let detail {
            let hint = NSTextField(labelWithString: detail)
            hint.textColor = .secondaryLabelColor
            hint.font = .systemFont(ofSize: 11)
            let labels = NSStackView(views: [label, hint])
            labels.orientation = .vertical
            labels.alignment = .leading
            labels.spacing = 2
            start = labels
        }
        let row = NSStackView(views: [start, NSView()] + controls)
        row.alignment = .centerY
        row.spacing = 8
        row.heightAnchor.constraint(equalToConstant: detail == nil ? 44 : 60).isActive = true
        if controls.count == 1 { controls.first?.setAccessibilityLabel(title) }
        return row
    }

    static func popup(_ items: [String], _ width: CGFloat, _ label: String) -> NSPopUpButton {
        let popup = NSPopUpButton()
        popup.addItems(withTitles: items)
        popup.widthAnchor.constraint(equalToConstant: width).isActive = true
        popup.setAccessibilityLabel(label)
        return popup
    }
}

final class GridPreview: NSView {
    var grid: GridSize = .standard { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { .init(width: 132, height: 80) }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8)
        NSGradient(starting: NSColor(srgbRed: 0.21, green: 0.34, blue: 0.67, alpha: 1),
                   ending: NSColor(srgbRed: 0.29, green: 0.66, blue: 0.83, alpha: 1))?.draw(in: path, angle: 35)
        let dx = (bounds.width - 18) / CGFloat(grid.columns)
        let dy = (bounds.height - 14) / CGFloat(grid.rows)
        let size = min(dx, dy) * 0.63
        NSColor.white.withAlphaComponent(0.91).setFill()
        for i in 0..<grid.capacity {
            let x = 9 + dx * (CGFloat(i % grid.columns) + 0.5) - size / 2
            let y = 7 + dy * (CGFloat(i / grid.columns) + 0.5) - size / 2
            let cell = CGRect(x: x, y: y, width: size, height: size)
            NSBezierPath(roundedRect: cell, xRadius: size * 0.24, yRadius: size * 0.24).fill()
        }
    }
}
