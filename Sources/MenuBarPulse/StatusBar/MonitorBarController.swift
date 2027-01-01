import AppKit

/// 管理状态栏监控槽位（支持紧凑单条 / 双块 / 全独立分块，及按需重绘与 ⌘ 拖动排序）
@MainActor
final class MonitorBarController {
    private var items: [MonitorSlot: NSStatusItem] = [:]
    private var renderers: [MonitorSlot: MonitorStatusRenderer.SlotRenderer] = [:]
    private var mixedScales = false

    var onSelectItem: ((NSStatusItem) -> Void)?

    var primaryItem: NSStatusItem? {
        for slot in MonitorSlot.allCases {
            if let item = items[slot] {
                return item
            }
        }
        return nil
    }

    func syncModules(settings: DisplaySettings, hasBattery: Bool) {
        let desired = MonitorStatusRenderer.activeSlots(settings: settings, hasBattery: hasBattery)
        let desiredSlots = Set(desired.map(\.slot))

        // 先移除不再属于当前布局的槽位，避免残留在系统状态栏里占位
        for slot in Array(items.keys) where !desiredSlots.contains(slot) {
            removeSlot(slot)
        }

        // 按从右向左创建顺序同步槽位
        for (slot, modules) in desired {
            renderers[slot] = MonitorStatusRenderer.SlotRenderer(modules: modules)
            let targetWidth = MonitorStatusRenderer.slotWidth(modules: modules, settings: settings)
            if let existing = items[slot] {
                if abs(existing.length - targetWidth) > 0.1 {
                    existing.length = targetWidth
                }
            } else {
                items[slot] = createItem(for: slot, width: targetWidth)
            }
        }
    }

    func render(snapshot: MetricsSnapshot, settings: DisplaySettings, force: Bool = false) {
        // 用户按住 ⌘ + 鼠标拖动重排图标期间不替换图像，保持拖拽手感顺滑
        if !force && NSEvent.pressedMouseButtons != 0 && NSEvent.modifierFlags.contains(.command) {
            return
        }

        if force {
            mixedScales = Set(NSScreen.screens.map(\.backingScaleFactor)).count > 1
        }
        for (slot, renderer) in renderers {
            guard let button = items[slot]?.button else { continue }
            let scale = button.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            if let image = renderer.updatedImage(
                snapshot: snapshot, settings: settings, scale: scale,
                mixedScales: mixedScales, force: force
            ) {
                button.image = image
            }
        }
    }

    func invalidateAll() {
        for slot in Array(items.keys) {
            removeSlot(slot)
        }
        items.removeAll()
        renderers.removeAll()
    }

    func refreshTooltips() {
        for (slot, item) in items {
            item.button?.toolTip = slot.tooltip
        }
    }

    nonisolated static func isStatusItemClipped(
        frame: NSRect,
        isVisible: Bool,
        isOccluded: Bool,
        screenFrame: NSRect?,
        auxiliaryTopRight: NSRect?
    ) -> Bool {
        guard isVisible, !isOccluded, frame.width >= 2.0, frame.height >= 2.0 else {
            return true
        }
        if let screenFrame, !frame.intersects(screenFrame) {
            return true
        }
        if let auxiliaryTopRight, auxiliaryTopRight.width > 0, frame.minX < auxiliaryTopRight.minX - 4.0 {
            return true
        }
        return false
    }

    func isAnyActiveSlotClipped() -> Bool {
        guard !items.isEmpty else { return false }
        for item in items.values {
            guard let window = item.button?.window else { return true }
            let screen = window.screen ?? NSScreen.main
            let isOccluded = !window.occlusionState.contains(.visible)
            if Self.isStatusItemClipped(
                frame: window.frame,
                isVisible: window.isVisible,
                isOccluded: isOccluded,
                screenFrame: screen?.frame,
                auxiliaryTopRight: screen?.auxiliaryTopRightArea
            ) {
                return true
            }
        }
        return false
    }

    func resetPositions(settings: DisplaySettings, hasBattery: Bool) {
        var keys: [String] = []
        for slot in MonitorSlot.allCases {
            keys.append("NSStatusItem Preferred Position \(slot.autosaveName)")
            keys.append("NSStatusItem VisibleCC \(slot.autosaveName)")
        }
        for key in keys {
            UserDefaults.standard.removeObject(forKey: key)
        }

        invalidateAll()
        syncModules(settings: settings, hasBattery: hasBattery)
    }

    private func removeSlot(_ slot: MonitorSlot) {
        renderers.removeValue(forKey: slot)
        if let removed = items.removeValue(forKey: slot) {
            removed.menu = nil
            NSStatusBar.system.removeStatusItem(removed)
        }
    }

    private func createItem(for slot: MonitorSlot, width: CGFloat) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: max(1, width))
        item.autosaveName = slot.autosaveName

        if let button = item.button {
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleNone
            button.toolTip = slot.tooltip
            button.target = self
            button.action = #selector(handleSlotClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        return item
    }

    @objc private func handleSlotClick(_ sender: NSStatusBarButton) {
        for (_, item) in items where item.button === sender {
            onSelectItem?(item)
            return
        }
    }
}
