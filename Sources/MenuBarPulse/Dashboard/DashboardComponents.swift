import AppKit

/// Frosted-glass dashboard card background (dynamically adapts to Light/Dark appearance).
@MainActor
final class DashboardCardView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
        NSColor.controlBackgroundColor.withAlphaComponent(0.46).setFill()
        path.fill()
        NSColor.labelColor.withAlphaComponent(0.08).setStroke()
        path.lineWidth = 0.75
        path.stroke()
    }
}

/// Dynamic appearance-aware hairline separator (avoids stale static CGColor layers).
@MainActor
final class HairlineView: NSView {
    enum Axis { case horizontal, vertical }
    private let axis: Axis

    init(axis: Axis = .horizontal) {
        self.axis = axis
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        switch axis {
        case .horizontal:
            heightAnchor.constraint(equalToConstant: 0.75).isActive = true
        case .vertical:
            widthAnchor.constraint(equalToConstant: 0.75).isActive = true
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.withAlphaComponent(0.38).setFill()
        bounds.fill()
    }
}

/// Dynamic rounded status badge (used for Memory Pressure).
@MainActor
final class PillBadgeView: NSView {
    private var text: String = ""
    private var tint: NSColor = .systemGreen

    override var intrinsicContentSize: NSSize {
        let fontSize: CGFloat = L10n.isCJKActive ? 8.5 : 9.0
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold)]
        let size = (text as NSString).size(withAttributes: attrs)
        return NSSize(width: ceil(size.width) + 10, height: 13.5)
    }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(text: String, tint: NSColor) {
        guard self.text != text || self.tint != tint else { return }
        self.text = text
        self.tint = tint
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4)
        tint.withAlphaComponent(0.16).setFill()
        path.fill()

        let fontSize: CGFloat = L10n.isCJKActive ? 8.5 : 9.0
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: tint
        ]
        let str = text as NSString
        let sz = str.size(withAttributes: attrs)
        str.draw(at: NSPoint(x: bounds.midX - sz.width / 2, y: bounds.midY - sz.height / 2 + 0.25), withAttributes: attrs)
    }
}

/// Top-aligned document container for the Settings scroll view.
@MainActor
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Interactive row in the Top 3 CPU/Memory process list.
@MainActor
final class ClickableProcessRow: NSControl {
    private let nameLabel = NSTextField(labelWithString: "")
    private let valueLabel = NSTextField(labelWithString: "")
    private var trackingArea: NSTrackingArea?
    private var isHovered = false
    private var processName: String?

    var onClick: ((String) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        nameLabel.font = .systemFont(ofSize: L10n.isCJKActive ? 9.8 : 10.2, weight: .regular)
        nameLabel.textColor = .labelColor
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        valueLabel.font = .monospacedDigitSystemFont(ofSize: 9.5, weight: .medium)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        valueLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        valueLabel.setContentHuggingPriority(.required, for: .horizontal)

        addSubview(nameLabel)
        addSubview(valueLabel)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 18),
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: valueLabel.leadingAnchor, constant: -4),
            valueLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            valueLabel.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    func configure(rank: Int, name: String?, value: String?, isAccent: Bool = false) {
        processName = name
        isEnabled = name != nil
        if let name, let value {
            nameLabel.stringValue = "\(rank). \(name)"
            nameLabel.textColor = .labelColor
            valueLabel.stringValue = value
            valueLabel.textColor = isAccent ? .controlAccentColor : .secondaryLabelColor
            toolTip = L10n.fmt("proc.activate_tooltip", name)
        } else {
            nameLabel.stringValue = "\(rank). —"
            nameLabel.textColor = .tertiaryLabelColor
            valueLabel.stringValue = ""
            toolTip = nil
        }
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled, let processName else { return }
        let pt = convert(event.locationInWindow, from: nil)
        if bounds.contains(pt) {
            onClick?(processName)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered && isEnabled {
            let path = NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4)
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            path.fill()
        }
    }
}
