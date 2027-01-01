import AppKit

/// 零权限防隐藏悬浮监控条（仅在 AntiHideMode 为 alwaysFloat 或检测到状态栏项被刘海/菜单标题遮挡时按需创建）。
/// 关闭/隐藏时彻底释放 NSPanel 与渲染缓冲，保持常规模式零额外内存开销。
@MainActor
final class FloatingMonitorPanelController {
    private static let horizontalPadding: CGFloat = 6.0
    private static let verticalPadding: CGFloat = 2.0

    @MainActor
    private final class PillContainerView: NSVisualEffectView {
        var onSelect: (() -> Void)?
        var onMoveOrigin: ((CGPoint) -> Void)?
        var onResetOrigin: (() -> Void)?

        private var dragStartMouse: NSPoint = .zero
        private var dragStartOrigin: NSPoint = .zero
        private var didDrag = false

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            material = .menu
            blendingMode = .behindWindow
            state = .active
            wantsLayer = true
            layer?.cornerRadius = 7.0
            layer?.masksToBounds = true
            layer?.borderWidth = 0.5
            updateBorderColor()
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            updateBorderColor()
        }

        private func updateBorderColor() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.38).cgColor
            }
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                didDrag = true
                onResetOrigin?()
                return
            }
            dragStartMouse = NSEvent.mouseLocation
            dragStartOrigin = window?.frame.origin ?? .zero
            didDrag = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let window else { return }
            let now = NSEvent.mouseLocation
            let dx = now.x - dragStartMouse.x
            let dy = now.y - dragStartMouse.y
            if abs(dx) > 3.0 || abs(dy) > 3.0 {
                didDrag = true
            }
            guard didDrag else { return }
            let screen = window.screen ?? NSScreen.main
            let proposed = CGPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy)
            let target = screen.map {
                FloatingMonitorPanelController.clampedOrigin(proposed, size: window.frame.size, in: $0.frame)
            } ?? proposed
            window.setFrameOrigin(target)
        }

        override func mouseUp(with event: NSEvent) {
            if didDrag {
                if let origin = window?.frame.origin {
                    onMoveOrigin?(origin)
                }
            } else {
                onSelect?()
            }
            didDrag = false
        }

        override func rightMouseUp(with event: NSEvent) {
            onSelect?()
        }
    }

    private var panel: NSPanel?
    private var pillView: PillContainerView?
    private var imageView: NSImageView?
    private var renderer: MonitorStatusRenderer.SlotRenderer?
    private var currentModules: [MonitorModule] = []

    var onSelectView: ((NSView) -> Void)?
    var onMoveOrigin: ((CGPoint) -> Void)?
    var onResetOrigin: (() -> Void)?

    var isShown: Bool {
        panel?.isVisible == true
    }

    nonisolated static func clampedOrigin(_ origin: CGPoint, size: NSSize, in bounds: NSRect) -> CGPoint {
        let maxX = max(bounds.minX, bounds.maxX - size.width)
        let maxY = max(bounds.minY, bounds.maxY - size.height)
        return CGPoint(
            x: min(max(origin.x, bounds.minX), maxX),
            y: min(max(origin.y, bounds.minY), maxY)
        )
    }

    static func defaultOrigin(size: NSSize, in screen: NSScreen) -> CGPoint {
        let visible = screen.visibleFrame
        let raw = CGPoint(
            x: visible.maxX - size.width - 8.0,
            y: visible.maxY - size.height - 6.0
        )
        return clampedOrigin(raw, size: size, in: screen.frame)
    }

    func show(
        modules: [MonitorModule],
        snapshot: MetricsSnapshot,
        settings: DisplaySettings,
        savedOrigin: CGPoint?
    ) {
        guard !modules.isEmpty else {
            hide()
            return
        }
        let slotW = MonitorStatusRenderer.slotWidth(modules: modules, settings: settings)
        let size = NSSize(
            width: max(40.0, slotW + Self.horizontalPadding * 2.0),
            height: MonitorStatusRenderer.barHeight + Self.verticalPadding * 2.0
        )
        let screen = NSScreen.main ?? NSScreen.screens.first
        let origin: CGPoint
        if let savedOrigin, let screen {
            origin = Self.clampedOrigin(savedOrigin, size: size, in: screen.frame)
        } else if let screen {
            origin = Self.defaultOrigin(size: size, in: screen)
        } else {
            origin = savedOrigin ?? CGPoint(x: 100, y: 100)
        }

        if panel == nil {
            createPanel(frame: NSRect(origin: origin, size: size))
        } else if let panel {
            panel.setFrame(NSRect(origin: origin, size: size), display: false)
        }

        if currentModules != modules || renderer == nil {
            currentModules = modules
            renderer = MonitorStatusRenderer.SlotRenderer(modules: modules)
        }

        pillView?.toolTip = L10n.tr("floating.tooltip")
        imageView?.frame = NSRect(
            x: Self.horizontalPadding,
            y: Self.verticalPadding,
            width: slotW,
            height: MonitorStatusRenderer.barHeight
        )
        render(snapshot: snapshot, settings: settings, force: true)
        panel?.orderFrontRegardless()
    }

    func sync(
        modules: [MonitorModule],
        snapshot: MetricsSnapshot,
        settings: DisplaySettings,
        savedOrigin: CGPoint?
    ) {
        guard isShown else { return }
        show(modules: modules, snapshot: snapshot, settings: settings, savedOrigin: savedOrigin)
    }

    func render(snapshot: MetricsSnapshot, settings: DisplaySettings, force: Bool = false) {
        guard let panel, let renderer, let imageView else { return }
        let scale = panel.backingScaleFactor
        if let image = renderer.updatedImage(
            snapshot: snapshot,
            settings: settings,
            scale: scale,
            mixedScales: false,
            force: force
        ) {
            imageView.image = image
        }
    }

    func resetPosition() {
        guard let panel, let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        panel.setFrameOrigin(Self.defaultOrigin(size: panel.frame.size, in: screen))
    }

    func refreshLocalization() {
        pillView?.toolTip = L10n.tr("floating.tooltip")
    }

    func handleScreenParametersChanged() {
        guard let panel else { return }
        let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        let clamped = Self.clampedOrigin(panel.frame.origin, size: panel.frame.size, in: screen.frame)
        panel.setFrameOrigin(clamped)
    }

    func hide() {
        guard panel != nil else { return }
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        pillView = nil
        imageView = nil
        renderer = nil
        currentModules.removeAll()
    }

    private func createPanel(frame: NSRect) {
        let p = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = false

        let pill = PillContainerView(frame: NSRect(origin: .zero, size: frame.size))
        pill.autoresizingMask = [.width, .height]
        pill.toolTip = L10n.tr("floating.tooltip")
        pill.onSelect = { [weak self, weak pill] in
            guard let pill else { return }
            self?.onSelectView?(pill)
        }
        pill.onMoveOrigin = { [weak self] origin in
            self?.onMoveOrigin?(origin)
        }
        pill.onResetOrigin = { [weak self] in
            self?.resetPosition()
            self?.onResetOrigin?()
        }

        let iv = NSImageView(frame: NSRect(
            x: Self.horizontalPadding,
            y: Self.verticalPadding,
            width: max(1, frame.width - Self.horizontalPadding * 2.0),
            height: MonitorStatusRenderer.barHeight
        ))
        iv.imageScaling = .scaleNone
        iv.imageAlignment = .alignCenter
        pill.addSubview(iv)

        p.contentView = pill
        self.panel = p
        self.pillView = pill
        self.imageView = iv
    }
}
