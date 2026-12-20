import AppKit

/// 状态栏图标折叠控制器（零权限方案：未启用时不创建任何状态栏占位项，避免无用系统场景开销）
@MainActor
final class BarCollapseManager {
    private static let expandedSeparatorLength: CGFloat = 16.0
    private static let toggleLength: CGFloat = 20.0

    @MainActor
    private final class HoverObserver: NSResponder {
        var onEnter: (() -> Void)?
        var onExit: (() -> Void)?

        override func mouseEntered(with event: NSEvent) {
            onEnter?()
        }

        override func mouseExited(with event: NSEvent) {
            onExit?()
        }
    }

    private(set) var toggleItem: NSStatusItem?
    private(set) var separatorItem: NSStatusItem?

    private(set) var isEnabled: Bool
    private(set) var isCollapsed: Bool = false

    private var iconStyle: CollapseIconStyle
    private var autoCollapseDelay: Int
    private var hoverToExpand: Bool
    private var autoCollapseWorkItem: DispatchWorkItem?
    private var hoverExpandWorkItem: DispatchWorkItem?

    private let hoverObserver = HoverObserver()
    private var hoverTrackingArea: NSTrackingArea?
    private lazy var cachedSeparatorImage: NSImage = makeSeparatorImage()

    var onRequestMenu: ((NSStatusItem) -> Void)?
    var onStateChanged: ((Bool) -> Void)?

    init(
        isEnabled: Bool,
        iconStyle: CollapseIconStyle,
        autoCollapseDelay: Int,
        hoverToExpand: Bool,
        startCollapsed: Bool
    ) {
        self.isEnabled = isEnabled
        self.iconStyle = iconStyle
        self.autoCollapseDelay = autoCollapseDelay
        self.hoverToExpand = hoverToExpand
        self.isCollapsed = startCollapsed

        configureHoverObserver()

        if isEnabled {
            createItems()
            if startCollapsed {
                DispatchQueue.main.async { [weak self] in
                    self?.collapse(notify: false)
                }
            } else {
                expand(scheduleAutoCollapse: false, notify: false)
            }
        }
    }

    func invalidate() {
        cancelAutoCollapse()
        cancelHoverExpand()
        removeItems()
    }

    func setEnabled(_ enabled: Bool) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled

        if enabled {
            createItems()
            if isCollapsed {
                collapse(notify: false)
            } else {
                expand(scheduleAutoCollapse: false, notify: false)
            }
        } else {
            cancelAutoCollapse()
            cancelHoverExpand()
            removeItems()
        }
    }

    func updateConfiguration(iconStyle: CollapseIconStyle, autoCollapseDelay: Int, hoverToExpand: Bool) {
        self.iconStyle = iconStyle
        self.autoCollapseDelay = autoCollapseDelay
        self.hoverToExpand = hoverToExpand
        guard isEnabled else { return }

        updateToggleIcon()
        updateHoverTracking()

        if !isCollapsed {
            rescheduleAutoCollapse()
        } else if autoCollapseDelay == 0 {
            cancelAutoCollapse()
        }
    }

    func handleScreenParametersChanged() {
        guard isEnabled, isCollapsed else { return }
        separatorItem?.length = collapsedSeparatorLength()
    }

    func refreshLocalization() {
        guard isEnabled else { return }
        toggleItem?.button?.toolTip = L10n.tr("collapse.tooltip.toggle")
        separatorItem?.button?.toolTip = L10n.tr("collapse.tooltip.separator")
        updateToggleIcon()
    }

    func toggle() {
        guard isEnabled else { return }
        cancelHoverExpand()
        if isCollapsed {
            expand(scheduleAutoCollapse: true, notify: true)
        } else {
            collapse()
        }
    }

    func expand(scheduleAutoCollapse: Bool = true, notify: Bool = true) {
        guard isEnabled else { return }
        cancelAutoCollapse()
        cancelHoverExpand()
        isCollapsed = false

        separatorItem?.length = Self.expandedSeparatorLength
        separatorItem?.button?.image = cachedSeparatorImage
        updateToggleIcon()

        if scheduleAutoCollapse {
            rescheduleAutoCollapse()
        }
        if notify {
            onStateChanged?(isCollapsed)
        }
    }

    func collapse(notify: Bool = true) {
        guard isEnabled else { return }
        cancelAutoCollapse()
        cancelHoverExpand()
        isCollapsed = true

        separatorItem?.button?.image = nil
        separatorItem?.length = collapsedSeparatorLength()
        updateToggleIcon()
        if notify {
            onStateChanged?(isCollapsed)
        }
    }

    func cancelAutoCollapse() {
        autoCollapseWorkItem?.cancel()
        autoCollapseWorkItem = nil
    }

    func rescheduleAutoCollapse() {
        cancelAutoCollapse()
        guard isEnabled, !isCollapsed, autoCollapseDelay > 0 else { return }

        let workItem = DispatchWorkItem { [weak self] in
            self?.collapse()
        }
        autoCollapseWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(autoCollapseDelay), execute: workItem)
    }

    // MARK: - 生命周期管理

    private func createItems() {
        guard toggleItem == nil, separatorItem == nil else { return }

        // 先创建折叠按钮，再创建分隔符，确保初始顺序为 [分隔符 |] [折叠按钮 ‹] [右侧监控模块...]
        let toggle = NSStatusBar.system.statusItem(withLength: Self.toggleLength)
        toggle.autosaveName = "io.github.ht7850142.menubar-pulse.toggle"
        self.toggleItem = toggle

        let separator = NSStatusBar.system.statusItem(withLength: Self.expandedSeparatorLength)
        separator.autosaveName = "io.github.ht7850142.menubar-pulse.separator"
        self.separatorItem = separator

        configureToggleButton()
        configureSeparatorButton()
        updateHoverTracking()
    }

    private func removeItems() {
        removeHoverTracking()
        if let separator = separatorItem {
            separator.menu = nil
            NSStatusBar.system.removeStatusItem(separator)
            separatorItem = nil
        }
        if let toggle = toggleItem {
            toggle.menu = nil
            NSStatusBar.system.removeStatusItem(toggle)
            toggleItem = nil
        }
    }

    /// 适配 macOS 27.2 MenuBarAgent：单个状态项宽度若超过刘海右侧半栏宽度会被系统跳过，
    /// 因此将折叠占位宽度精确控制在 auxiliaryTopRightArea.width - 45pt 以内。
    private func collapsedSeparatorLength() -> CGFloat {
        let screen = toggleItem?.button?.window?.screen ?? NSScreen.main
        if let auxRight = screen?.auxiliaryTopRightArea, auxRight.width > 80 {
            return floor(max(200.0, auxRight.width - 45.0))
        }
        if let screen {
            return floor(max(600.0, min(screen.frame.width - 80.0, 2000.0)))
        }
        return 600.0
    }

    private func configureHoverObserver() {
        hoverObserver.onEnter = { [weak self] in
            guard let self, self.isEnabled, self.hoverToExpand, self.isCollapsed else { return }
            self.cancelHoverExpand()
            let workItem = DispatchWorkItem { [weak self] in
                guard let self, self.isEnabled, self.hoverToExpand, self.isCollapsed else { return }
                self.expand(scheduleAutoCollapse: true, notify: true)
            }
            self.hoverExpandWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250), execute: workItem)
        }
        hoverObserver.onExit = { [weak self] in
            self?.cancelHoverExpand()
        }
    }

    private func cancelHoverExpand() {
        hoverExpandWorkItem?.cancel()
        hoverExpandWorkItem = nil
    }

    private func updateHoverTracking() {
        removeHoverTracking()
        guard isEnabled, hoverToExpand, let button = toggleItem?.button else { return }

        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: hoverObserver,
            userInfo: nil
        )
        button.addTrackingArea(area)
        hoverTrackingArea = area
    }

    private func removeHoverTracking() {
        if let area = hoverTrackingArea, let button = toggleItem?.button {
            button.removeTrackingArea(area)
        }
        hoverTrackingArea = nil
    }

    private func configureToggleButton() {
        guard let button = toggleItem?.button else { return }
        button.target = self
        button.action = #selector(handleToggleClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = L10n.tr("collapse.tooltip.toggle")
        updateToggleIcon()
    }

    private func configureSeparatorButton() {
        guard let button = separatorItem?.button else { return }
        button.isEnabled = true
        button.target = nil
        button.action = nil
        (button.cell as? NSButtonCell)?.highlightsBy = []
        button.toolTip = L10n.tr("collapse.tooltip.separator")
        button.image = cachedSeparatorImage
    }

    private func updateToggleIcon() {
        guard let button = toggleItem?.button else { return }
        let symbolName: String
        if isCollapsed {
            switch iconStyle {
            case .chevron:
                symbolName = "chevron.left"
            case .ellipsis:
                symbolName = "ellipsis"
            }
        } else {
            symbolName = "chevron.right"
        }

        let config = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: L10n.tr("collapse.a11y.toggle"))?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        button.image = image
    }

    private func makeSeparatorImage() -> NSImage {
        let size = NSSize(width: Self.expandedSeparatorLength, height: 22)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.withAlphaComponent(0.65).setFill()
            NSBezierPath(
                roundedRect: NSRect(x: 7.25, y: 4.0, width: 1.5, height: 14.0),
                xRadius: 0.75,
                yRadius: 0.75
            ).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc private func handleToggleClick(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp, let toggleItem {
            onRequestMenu?(toggleItem)
        } else {
            toggle()
        }
    }
}
