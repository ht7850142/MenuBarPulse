import AppKit

/// 管理状态栏监控槽位（支持紧凑单条 / 双块 / 全独立分块，及按需重绘与 ⌘ 拖动排序）
@MainActor
final class MonitorBarController {
    private struct RenderKey: Equatable {
        let model: MonitorStatusRenderer.SlotRenderModel
        let appearanceName: String
        let scale: CGFloat
    }

    private var items: [MonitorSlot: NSStatusItem] = [:]
    private var slotModules: [MonitorSlot: [MonitorModule]] = [:]
    private var lastRenderKeys: [MonitorSlot: RenderKey] = [:]
    private var appearanceObservations: [MonitorSlot: NSKeyValueObservation] = [:]

    var onSelectItem: ((NSStatusItem, Bool) -> Void)?
    var onAppearanceChanged: (() -> Void)?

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
            slotModules[slot] = modules
            let targetWidth = MonitorStatusRenderer.slotWidth(modules: modules, settings: settings)
            if let existing = items[slot] {
                if abs(existing.length - targetWidth) > 0.1 {
                    existing.length = targetWidth
                }
                lastRenderKeys[slot] = nil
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

        for slot in MonitorSlot.allCases {
            guard let item = items[slot],
                  let button = item.button,
                  let modules = slotModules[slot] else { continue }
            renderSingleSlot(
                slot,
                modules: modules,
                button: button,
                snapshot: snapshot,
                settings: settings,
                force: force
            )
        }
    }

    func invalidateAll() {
        for slot in Array(items.keys) {
            removeSlot(slot)
        }
        appearanceObservations.removeAll()
        items.removeAll()
        slotModules.removeAll()
        lastRenderKeys.removeAll()
    }

    func refreshTooltips() {
        for (slot, item) in items {
            item.button?.toolTip = slot.tooltip
        }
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
        appearanceObservations.removeValue(forKey: slot)?.invalidate()
        lastRenderKeys.removeValue(forKey: slot)
        slotModules.removeValue(forKey: slot)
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

            // 监听每个按钮自身外观变化（壁纸明暗变化与系统深浅色切换都能立即响应）
            appearanceObservations[slot] = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { [weak self] in
                    guard let self, let button = self.items[slot]?.button else { return }
                    self.lastRenderKeys[slot] = nil
                    if let cached = button.image, cached.isTemplate {
                        return
                    }
                    self.onAppearanceChanged?()
                }
            }
        }
        return item
    }

    private func renderSingleSlot(
        _ slot: MonitorSlot,
        modules: [MonitorModule],
        button: NSStatusBarButton,
        snapshot: MetricsSnapshot,
        settings: DisplaySettings,
        force: Bool
    ) {
        let model = MonitorStatusRenderer.makeSlotModel(modules: modules, snapshot: snapshot, settings: settings)
        let appearance = button.effectiveAppearance
        let scale = button.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let key = RenderKey(
            model: model,
            appearanceName: appearance.bestMatch(from: [.darkAqua, .aqua])?.rawValue ?? appearance.name.rawValue,
            scale: scale
        )

        if !force && lastRenderKeys[slot] == key {
            return
        }

        lastRenderKeys[slot] = key
        button.image = MonitorStatusRenderer.renderSlot(
            modules: modules,
            model: model,
            settings: settings,
            appearance: appearance,
            scale: scale
        )
    }

    @objc private func handleSlotClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        for (_, item) in items where item.button === sender {
            onSelectItem?(item, isRightClick)
            return
        }
    }
}
