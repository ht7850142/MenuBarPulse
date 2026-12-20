import AppKit

/// 下拉菜单的构建、实时刷新与配置交互控制器
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let preferences: PreferencesStore
    let mainMenu = NSMenu()
    private let topProcessesSubmenu = NSMenu()
    var topProcessesMenu: NSMenu { topProcessesSubmenu }

    private var symbolCache: [String: NSImage] = [:]
    private var ranking = RankingCache()
    var onRequestTopProcesses: (() -> Void)?
    private(set) var isMenuOpen = false
    private weak var activeMenuOwnerItem: NSStatusItem?

    // 动态菜单行引用，仅在菜单打开期间刷新文本
    private var cpuSummaryItem: NSMenuItem?
    private var cpuBreakdownItem: NSMenuItem?
    private var memSummaryItem: NSMenuItem?
    private var memBreakdownItem: NSMenuItem?
    private var netSpeedItem: NSMenuItem?
    private var netSessionItem: NSMenuItem?
    private var diskSpeedItem: NSMenuItem?
    private var diskSessionItem: NSMenuItem?
    private var batterySummaryItem: NSMenuItem?
    private var batteryDetailItem: NSMenuItem?
    private var collapseToggleMenuItem: NSMenuItem?
    private var loginMenuItem: NSMenuItem?
    private var selfFootprintMenuItem: NSMenuItem?
    private var restoreDefaultsItem: NSMenuItem?

    private var monitorToggleItems: [String: NSMenuItem] = [:]
    private var layoutModeItems: [BarLayoutMode: NSMenuItem] = [:]
    private var networkScopeItems: [NetworkScope: NSMenuItem] = [:]
    private var batteryStyleItems: [BatteryStyle: NSMenuItem] = [:]
    private var memoryStyleItems: [MemoryStyle: NSMenuItem] = [:]
    private var speedUnitItems: [SpeedUnit: NSMenuItem] = [:]
    private var tempUnitItems: [TemperatureUnit: NSMenuItem] = [:]
    private var appearanceStyleItems: [AppearanceStyle: NSMenuItem] = [:]
    private var refreshIntervalItems: [Int: NSMenuItem] = [:]

    private var collapseEnableItem: NSMenuItem?
    private var autoCollapseItems: [Int: NSMenuItem] = [:]
    private var hoverExpandItem: NSMenuItem?
    private var hotkeyMenuItem: NSMenuItem?
    private var collapseIconItems: [CollapseIconStyle: NSMenuItem] = [:]

    var snapshotProvider: (() -> MetricsSnapshot)?
    var isCollapsedProvider: (() -> Bool)?
    var isCollapseEnabledProvider: (() -> Bool)?
    var onMenuOpenChanged: ((Bool) -> Void)?
    var onRequestSettingsUpdate: ((_ restartTimer: Bool) -> Void)?
    var onToggleCollapse: (() -> Void)?
    var onResetPositions: (() -> Void)?
    var onOpenSystemMenuBarSettings: (() -> Void)?
    var onShowCollapseHelp: (() -> Void)?
    var onOpenActivityMonitor: (() -> Void)?
    var onQuit: (() -> Void)?

    init(preferences: PreferencesStore) {
        self.preferences = preferences
        super.init()
        mainMenu.delegate = self
        mainMenu.autoenablesItems = false
        topProcessesSubmenu.autoenablesItems = false
        topProcessesSubmenu.delegate = self
        topProcessesSubmenu.addItem(makeInfoItem(title: L10n.tr("proc.loading"), symbolName: nil))
        buildStaticMenuSkeleton()
        syncStaticMenuStates()
    }

    func reloadLocalization() {
        monitorToggleItems.removeAll()
        layoutModeItems.removeAll()
        networkScopeItems.removeAll()
        batteryStyleItems.removeAll()
        memoryStyleItems.removeAll()
        speedUnitItems.removeAll()
        tempUnitItems.removeAll()
        appearanceStyleItems.removeAll()
        refreshIntervalItems.removeAll()
        autoCollapseItems.removeAll()
        collapseIconItems.removeAll()
        buildStaticMenuSkeleton()
        syncStaticMenuStates()
        rebuildTopProcessesSubmenu()
    }

    func openMenu(from item: NSStatusItem) {
        guard !isMenuOpen else { return }
        activeMenuOwnerItem = item
        item.menu = mainMenu
        item.button?.performClick(nil)
        if !isMenuOpen {
            item.menu = nil
            activeMenuOwnerItem = nil
        }
    }

    func setTopProcesses(_ snapshot: TopProcessesSnapshot) {
        ranking.finish(snapshot, at: ProcessInfo.processInfo.systemUptime)
        if isMenuOpen {
            rebuildTopProcessesSubmenu()
        }
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        if menu === topProcessesSubmenu {
            let start = ranking.begin(at: ProcessInfo.processInfo.systemUptime)
            rebuildTopProcessesSubmenu()
            if start { onRequestTopProcesses?() }
            return
        }

        isMenuOpen = true
        syncStaticMenuStates()
        if let snapshot = snapshotProvider?() {
            updateLiveMenuText(snapshot: snapshot, isCollapsed: isCollapsedProvider?() ?? false)
        }
        onMenuOpenChanged?(true)
    }

    func menuDidClose(_ menu: NSMenu) {
        if menu === topProcessesSubmenu {
            return
        }

        isMenuOpen = false
        activeMenuOwnerItem?.menu = nil
        activeMenuOwnerItem = nil
        onMenuOpenChanged?(false)
    }

    // MARK: - 实时文本更新

    func updateLiveMenuText(snapshot: MetricsSnapshot, isCollapsed: Bool) {
        guard isMenuOpen else { return }

        let tempUnit = preferences.settings.tempUnit
        let cpu = snapshot.cpu
        let avgTempStr = MetricsFormatter.formatDetailedTemp(cpu.temperatureCelsius, unit: tempUnit)
        let peakTempStr = MetricsFormatter.formatDetailedTemp(cpu.peakTemperatureCelsius, unit: tempUnit)
        if snapshot.gpu.isAvailable {
            cpuSummaryItem?.title = L10n.fmt("menu.cpu.summary_gpu", cpu.totalPercentageInt, avgTempStr, snapshot.gpu.utilizationPercentageInt)
        } else {
            cpuSummaryItem?.title = L10n.fmt("menu.cpu.summary", cpu.totalPercentageInt, avgTempStr)
        }
        cpuBreakdownItem?.title = L10n.fmt("menu.cpu.detail", cpu.userPercentageInt, cpu.systemPercentageInt, peakTempStr)

        let mem = snapshot.memory
        let usedGB = MetricsFormatter.formatDetailedGB(mem.usedBytes)
        let totalGB = MetricsFormatter.formatDetailedGB(mem.totalBytes)
        memSummaryItem?.title = L10n.fmt("menu.mem.summary", usedGB, totalGB, mem.usedPercentageInt, mem.pressureLabel)

        let appStr = MetricsFormatter.formatCompactGB(mem.appBytes)
        let wiredStr = MetricsFormatter.formatCompactGB(mem.wiredBytes)
        let compStr = MetricsFormatter.formatCompactGB(mem.compressedBytes)
        let swapStr = MetricsFormatter.formatCompactSwap(mem.swapUsedBytes, totalBytes: mem.swapTotalBytes)
        memBreakdownItem?.title = L10n.fmt("menu.mem.detail", appStr, wiredStr, compStr, swapStr)

        let net = snapshot.network
        let speedUnit = preferences.settings.speedUnit
        let downStr = MetricsFormatter.formatDetailedSpeed(net.downloadBytesPerSec, unit: speedUnit)
        let upStr = MetricsFormatter.formatDetailedSpeed(net.uploadBytesPerSec, unit: speedUnit)
        netSpeedItem?.title = "↓ \(downStr)   ↑ \(upStr)"

        let ifaces: String
        if preferences.settings.networkScope == .primary, let primary = net.primaryInterface {
            ifaces = L10n.fmt("menu.net.primary_tag", primary)
        } else if net.activeInterfaces.isEmpty {
            ifaces = L10n.tr("menu.net.no_iface")
        } else {
            ifaces = net.activeInterfaces.joined(separator: ", ")
        }
        let ipPart = net.localIPv4.map { " · IP \($0)" } ?? ""
        let totalDown = MetricsFormatter.formatTotalBytes(net.sessionDownloadBytes)
        let totalUp = MetricsFormatter.formatTotalBytes(net.sessionUploadBytes)
        netSessionItem?.title = L10n.fmt("menu.net.detail", ifaces, ipPart, totalDown, totalUp)

        let disk = snapshot.disk
        let readStr = MetricsFormatter.formatDetailedSpeed(disk.readBytesPerSec, unit: .bytes)
        let writeStr = MetricsFormatter.formatDetailedSpeed(disk.writeBytesPerSec, unit: .bytes)
        diskSpeedItem?.title = L10n.fmt("menu.disk.speed", readStr, writeStr)
        let totalRead = MetricsFormatter.formatTotalBytes(disk.sessionReadBytes)
        let totalWrite = MetricsFormatter.formatTotalBytes(disk.sessionWriteBytes)
        diskSessionItem?.title = L10n.fmt("menu.disk.detail", totalRead, totalWrite)

        let bat = snapshot.battery
        if !bat.isPresent {
            batterySummaryItem?.image = symbolImage("powerplug")
            batterySummaryItem?.title = L10n.tr("menu.bat.none")
            batteryDetailItem?.title = L10n.tr("menu.bat.none_detail")
        } else {
            let stateText: String
            let iconName: String
            if bat.isCharging {
                stateText = L10n.tr("bat.state.charging")
                iconName = "battery.100percent.bolt"
            } else if bat.externalConnected {
                stateText = bat.fullyCharged ? L10n.tr("bat.state.full") : L10n.tr("bat.state.hold")
                iconName = "powerplug"
            } else {
                stateText = L10n.tr("bat.state.battery")
                iconName = bat.capacityPercent <= 20 ? "battery.25percent" : "battery.75percent"
            }

            batterySummaryItem?.image = symbolImage(iconName)
            let wattsStr = MetricsFormatter.formatCompactWatts(bat)
            batterySummaryItem?.title = L10n.fmt("menu.bat.summary", bat.capacityPercent, stateText, wattsStr)

            var detailParts: [String] = []
            if let sysW = bat.systemWatts {
                detailParts.append(L10n.fmt("bat.sys_watts", sysW))
            }
            if let mins = bat.timeRemainingMinutes {
                let dur = MetricsFormatter.formatMinutes(mins)
                detailParts.append(bat.isCharging ? L10n.fmt("bat.to_full", dur) : L10n.fmt("bat.remaining", dur))
            }
            if bat.externalConnected && bat.adapterWatts > 0 {
                detailParts.append(L10n.fmt("menu.bat.adapter", bat.adapterWatts))
            }
            if let health = bat.healthPercent {
                detailParts.append(L10n.fmt("bat.health", health))
            }
            detailParts.append(L10n.fmt("menu.bat.cycles", bat.cycleCount))
            batteryDetailItem?.title = "   " + detailParts.joined(separator: " · ")
        }

        let isCollapseOn = isCollapseEnabledProvider?() ?? preferences.settings.collapseEnabled
        collapseToggleMenuItem?.isEnabled = isCollapseOn
        collapseToggleMenuItem?.title = isCollapsed ? L10n.tr("menu.expand_icons") : L10n.tr("menu.collapse_icons")
        collapseToggleMenuItem?.image = symbolImage(isCollapsed ? "chevron.left.circle" : "chevron.right.circle")
    }

    // MARK: - 菜单构建（仅初始化一次骨架，展开时刷新状态）

    private func buildStaticMenuSkeleton() {
        mainMenu.removeAllItems()

        func addMetricSection(header: String, symbol: String) -> (NSMenuItem, NSMenuItem) {
            mainMenu.addItem(NSMenuItem.sectionHeader(title: header))
            let summary = makeInfoItem(title: "", symbolName: symbol)
            let detail = makeInfoItem(title: "", symbolName: nil)
            mainMenu.addItem(summary)
            mainMenu.addItem(detail)
            mainMenu.addItem(.separator())
            return (summary, detail)
        }

        (cpuSummaryItem, cpuBreakdownItem) = addMetricSection(header: L10n.tr("menu.header.cpu"), symbol: "cpu")
        (memSummaryItem, memBreakdownItem) = addMetricSection(header: L10n.tr("menu.header.memory"), symbol: "memorychip")
        (netSpeedItem, netSessionItem) = addMetricSection(header: L10n.tr("menu.header.network"), symbol: "network")
        (diskSpeedItem, diskSessionItem) = addMetricSection(header: L10n.tr("menu.header.disk"), symbol: "internaldrive")
        (batterySummaryItem, batteryDetailItem) = addMetricSection(header: L10n.tr("menu.header.battery"), symbol: "battery.75percent")

        let topProcItem = NSMenuItem(title: L10n.tr("menu.top_proc"), action: nil, keyEquivalent: "")
        topProcItem.image = symbolImage("list.number")
        topProcItem.submenu = topProcessesSubmenu
        mainMenu.addItem(topProcItem)

        mainMenu.addItem(.separator())

        let toggleMenuItem = makeActionItem(title: L10n.tr("menu.collapse_icons"), symbolName: "chevron.right.circle", action: #selector(toggleCollapseAction))
        collapseToggleMenuItem = toggleMenuItem
        mainMenu.addItem(toggleMenuItem)

        mainMenu.addItem(.separator())

        let displayMenuItem = NSMenuItem(title: L10n.tr("menu.display_settings"), action: nil, keyEquivalent: "")
        displayMenuItem.image = symbolImage("slider.horizontal.3")
        displayMenuItem.submenu = buildDisplaySubmenu()
        mainMenu.addItem(displayMenuItem)

        let collapseMenuItem = NSMenuItem(title: L10n.tr("menu.collapse_settings"), action: nil, keyEquivalent: "")
        collapseMenuItem.image = symbolImage("menubar.rectangle")
        collapseMenuItem.submenu = buildCollapseSubmenu()
        mainMenu.addItem(collapseMenuItem)

        mainMenu.addItem(.separator())

        let loginItem = makeActionItem(title: L10n.tr("settings.launch_at_login"), symbolName: "power", action: #selector(toggleLaunchAtLogin(_:)))
        loginMenuItem = loginItem
        mainMenu.addItem(loginItem)

        let footprintItem = makeInfoItem(title: "", symbolName: nil)
        selfFootprintMenuItem = footprintItem
        mainMenu.addItem(footprintItem)

        mainMenu.addItem(makeActionItem(title: L10n.tr("menu.quit"), symbolName: "xmark.circle", action: #selector(quitApp), keyEquivalent: "q"))
    }

    private func syncStaticMenuStates() {
        let settings = preferences.settings
        let hasBattery = preferences.hasBattery

        let collapsed = isCollapsedProvider?() ?? false
        collapseToggleMenuItem?.isEnabled = isCollapseEnabledProvider?() ?? settings.collapseEnabled
        collapseToggleMenuItem?.title = collapsed ? L10n.tr("menu.expand_icons") : L10n.tr("menu.collapse_icons")
        collapseToggleMenuItem?.image = symbolImage(collapsed ? "chevron.left.circle" : "chevron.right.circle")

        loginMenuItem?.state = preferences.launchAtLogin ? .on : .off
        if let footprintBytes = SystemMetricsSampler.selfPhysicalFootprintBytes() {
            let mb = Double(footprintBytes) / 1_048_576.0
            selfFootprintMenuItem?.title = L10n.fmt("menu.self_mem", mb)
            selfFootprintMenuItem?.isHidden = false
        } else {
            selfFootprintMenuItem?.isHidden = true
        }

        monitorToggleItems["network"]?.state = settings.showNetwork ? .on : .off
        monitorToggleItems["disk"]?.state = settings.showDiskIO ? .on : .off
        monitorToggleItems["cpu"]?.state = settings.showCPU ? .on : .off
        monitorToggleItems["cpuTemp"]?.state = settings.showCPUTemp ? .on : .off
        monitorToggleItems["gpu"]?.state = settings.showGPU ? .on : .off
        monitorToggleItems["memory"]?.state = settings.showMemory ? .on : .off
        monitorToggleItems["battery"]?.state = settings.showBattery ? .on : .off
        monitorToggleItems["battery"]?.isEnabled = hasBattery
        restoreDefaultsItem?.isHidden = settings.usesDefaultMonitors

        for (mode, item) in layoutModeItems {
            item.state = settings.barLayoutMode == mode ? .on : .off
        }
        for (scope, item) in networkScopeItems {
            item.state = settings.networkScope == scope ? .on : .off
        }
        for (style, item) in batteryStyleItems {
            item.state = settings.batteryStyle == style ? .on : .off
            item.isEnabled = settings.showBattery && hasBattery
        }
        for (style, item) in memoryStyleItems {
            item.state = settings.memoryStyle == style ? .on : .off
            item.isEnabled = settings.showMemory
        }
        for (unit, item) in speedUnitItems {
            item.state = settings.speedUnit == unit ? .on : .off
            item.isEnabled = settings.showNetwork
        }
        for (unit, item) in tempUnitItems {
            item.state = settings.tempUnit == unit ? .on : .off
            item.isEnabled = settings.showCPUTemp
        }
        for (appearance, item) in appearanceStyleItems {
            item.state = settings.appearanceStyle == appearance ? .on : .off
        }
        for (sec, item) in refreshIntervalItems {
            item.state = settings.refreshInterval == sec ? .on : .off
        }

        let collapseEnabled = settings.collapseEnabled
        collapseEnableItem?.state = collapseEnabled ? .on : .off
        for (delay, item) in autoCollapseItems {
            item.state = settings.autoCollapseDelay == delay ? .on : .off
            item.isEnabled = collapseEnabled
        }
        hoverExpandItem?.state = settings.hoverToExpand ? .on : .off
        hoverExpandItem?.isEnabled = collapseEnabled
        hotkeyMenuItem?.state = settings.hotkeyEnabled ? .on : .off
        hotkeyMenuItem?.isEnabled = collapseEnabled
        for (style, item) in collapseIconItems {
            item.state = settings.collapseIconStyle == style ? .on : .off
            item.isEnabled = collapseEnabled
        }
    }

    private func rebuildTopProcessesSubmenu() {
        topProcessesSubmenu.removeAllItems()

        let latestTopProcesses = ranking.latest
        if ranking.isLoading {
            topProcessesSubmenu.addItem(makeInfoItem(title: L10n.tr("proc.loading"), symbolName: nil))
        } else {
            topProcessesSubmenu.addItem(NSMenuItem.sectionHeader(title: L10n.tr("menu.header.top_cpu")))
            if latestTopProcesses.topCPU.isEmpty {
                topProcessesSubmenu.addItem(makeInfoItem(title: L10n.tr("proc.none_cpu"), symbolName: nil))
            } else {
                for (idx, entry) in latestTopProcesses.topCPU.enumerated() {
                    let title = String(format: "%d. %@  —  %.1f%%", idx + 1, entry.name, entry.cpuPercent)
                    topProcessesSubmenu.addItem(makeInfoItem(title: title, symbolName: nil))
                }
            }

            topProcessesSubmenu.addItem(.separator())
            let memHeaderTitle: String
            if let age = ranking.ageSeconds(at: ProcessInfo.processInfo.systemUptime), age >= 2 {
                memHeaderTitle = L10n.fmt("menu.header.top_mem_age", age)
            } else {
                memHeaderTitle = L10n.tr("menu.header.top_mem")
            }
            topProcessesSubmenu.addItem(NSMenuItem.sectionHeader(title: memHeaderTitle))
            if latestTopProcesses.topMemory.isEmpty {
                topProcessesSubmenu.addItem(makeInfoItem(title: L10n.tr("proc.none_data"), symbolName: nil))
            } else {
                for (idx, entry) in latestTopProcesses.topMemory.enumerated() {
                    let memStr = MetricsFormatter.formatDetailedGB(entry.memoryBytes)
                    topProcessesSubmenu.addItem(makeInfoItem(title: "\(idx + 1). \(entry.name)  —  \(memStr)", symbolName: nil))
                }
            }
            if latestTopProcesses.incomplete {
                topProcessesSubmenu.addItem(makeInfoItem(title: L10n.tr("proc.incomplete"), symbolName: nil))
            }
            topProcessesSubmenu.addItem(.separator())
            topProcessesSubmenu.addItem(makeActionItem(title: L10n.tr("menu.resample"), symbolName: "arrow.clockwise", action: #selector(refreshTopProcessesNow)))
        }

        topProcessesSubmenu.addItem(.separator())
        topProcessesSubmenu.addItem(makeActionItem(title: L10n.tr("menu.open_am"), symbolName: "gauge.with.needle", action: #selector(openActivityMonitor)))
    }

    private func buildDisplaySubmenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        menu.addItem(NSMenuItem.sectionHeader(title: L10n.tr("menu.header.monitors")))
        let toggles: [(title: String, key: String)] = [
            (L10n.tr("menu.show_network"), "network"),
            (L10n.tr("menu.show_disk"), "disk"),
            (L10n.tr("menu.show_cpu"), "cpu"),
            (L10n.tr("menu.show_cpu_temp"), "cpuTemp"),
            (L10n.tr("menu.show_gpu"), "gpu"),
            (L10n.tr("menu.show_memory"), "memory"),
            (L10n.tr("menu.show_battery"), "battery")
        ]
        for entry in toggles {
            let item = NSMenuItem(title: entry.title, action: #selector(toggleMonitorOption(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = entry.key
            monitorToggleItems[entry.key] = item
            menu.addItem(item)
        }

        let restore = NSMenuItem(title: L10n.tr("menu.restore_defaults"), action: #selector(restoreDefaultMonitors), keyEquivalent: "")
        restore.target = self
        restoreDefaultsItem = restore
        menu.addItem(restore)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.tr("menu.header.layout")))
        for mode in BarLayoutMode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(selectBarLayoutMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            layoutModeItems[mode] = item
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.tr("menu.header.netscope")))
        for scope in NetworkScope.allCases {
            let item = NSMenuItem(title: scope.title, action: #selector(selectNetworkScope(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = scope.rawValue
            networkScopeItems[scope] = item
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.tr("menu.header.batstyle")))
        for style in BatteryStyle.allCases {
            let item = NSMenuItem(title: style.title, action: #selector(selectBatteryStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style.rawValue
            batteryStyleItems[style] = item
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.tr("menu.header.memstyle")))
        for style in MemoryStyle.allCases {
            let item = NSMenuItem(title: style.title, action: #selector(selectMemoryStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style.rawValue
            memoryStyleItems[style] = item
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.tr("menu.header.units")))
        for unit in SpeedUnit.allCases {
            let item = NSMenuItem(title: L10n.fmt("menu.unit.speed", unit.title), action: #selector(selectSpeedUnit(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = unit.rawValue
            speedUnitItems[unit] = item
            menu.addItem(item)
        }
        for unit in TemperatureUnit.allCases {
            let item = NSMenuItem(title: L10n.fmt("menu.unit.temp", unit.title), action: #selector(selectTempUnit(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = unit.rawValue
            tempUnitItems[unit] = item
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.tr("menu.header.appearance")))
        for appearance in AppearanceStyle.allCases {
            let item = NSMenuItem(title: appearance.title, action: #selector(selectAppearanceStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = appearance.rawValue
            appearanceStyleItems[appearance] = item
            menu.addItem(item)
        }

        menu.addItem(.separator())
        for sec in PreferencesStore.refreshIntervalOptions {
            let item = NSMenuItem(title: L10n.fmt("menu.refresh_every", sec), action: #selector(selectRefreshInterval(_:)), keyEquivalent: "")
            item.target = self
            item.tag = sec
            refreshIntervalItems[sec] = item
            menu.addItem(item)
        }

        return menu
    }

    private func buildCollapseSubmenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let enableItem = NSMenuItem(title: L10n.tr("menu.collapse.enable"), action: #selector(toggleCollapseFeature), keyEquivalent: "")
        enableItem.target = self
        collapseEnableItem = enableItem
        menu.addItem(enableItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.tr("menu.header.collapse_mode")))
        for delay in PreferencesStore.autoCollapseOptions {
            let item = NSMenuItem(
                title: PreferencesStore.autoCollapseTitle(for: delay),
                action: #selector(selectAutoCollapseDelay(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = delay
            autoCollapseItems[delay] = item
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.tr("menu.header.interaction")))
        let hoverItem = NSMenuItem(title: L10n.tr("menu.collapse.hover"), action: #selector(toggleHoverToExpand), keyEquivalent: "")
        hoverItem.target = self
        hoverExpandItem = hoverItem
        menu.addItem(hoverItem)

        let hotkeyItem = NSMenuItem(title: L10n.tr("menu.collapse.hotkey"), action: #selector(toggleHotkey), keyEquivalent: "")
        hotkeyItem.target = self
        hotkeyMenuItem = hotkeyItem
        menu.addItem(hotkeyItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem.sectionHeader(title: L10n.tr("menu.header.collapse_icon")))
        for style in CollapseIconStyle.allCases {
            let item = NSMenuItem(title: style.title, action: #selector(selectCollapseIconStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style.rawValue
            collapseIconItems[style] = item
            menu.addItem(item)
        }

        menu.addItem(.separator())
        let resetItem = NSMenuItem(title: L10n.tr("menu.collapse.reset"), action: #selector(resetStatusItemPositions), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        let sysSettingsItem = NSMenuItem(title: L10n.tr("menu.collapse.sys"), action: #selector(openSystemMenuBarSettings), keyEquivalent: "")
        sysSettingsItem.target = self
        menu.addItem(sysSettingsItem)

        let helpItem = NSMenuItem(title: L10n.tr("menu.collapse.help"), action: #selector(showCollapseHelp), keyEquivalent: "")
        helpItem.target = self
        menu.addItem(helpItem)

        menu.addItem(.separator())
        let tip = NSMenuItem(title: L10n.tr("menu.collapse.tip"), action: nil, keyEquivalent: "")
        tip.isEnabled = false
        menu.addItem(tip)

        return menu
    }

    // MARK: - 菜单响应动作

    @objc private func refreshTopProcessesNow() {
        ranking.invalidate()
        if ranking.begin(at: ProcessInfo.processInfo.systemUptime) {
            rebuildTopProcessesSubmenu()
            onRequestTopProcesses?()
        }
    }

    @objc private func toggleCollapseAction() {
        onToggleCollapse?()
    }

    @objc private func toggleCollapseFeature() {
        let nextEnabled = !preferences.settings.collapseEnabled
        preferences.settings.collapseEnabled = nextEnabled
        if !nextEnabled && !preferences.hasVisibleMonitors {
            preferences.settings.restoreDefaultMonitors()
        }
        preferences.save()
        onRequestSettingsUpdate?(true)
    }

    @objc private func toggleMonitorOption(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        switch key {
        case "network": preferences.settings.showNetwork.toggle()
        case "disk": preferences.settings.showDiskIO.toggle()
        case "cpu": preferences.settings.showCPU.toggle()
        case "cpuTemp": preferences.settings.showCPUTemp.toggle()
        case "gpu": preferences.settings.showGPU.toggle()
        case "memory": preferences.settings.showMemory.toggle()
        case "battery": preferences.settings.showBattery.toggle()
        default: return
        }
        preferences.settings.ensureMenuAccess(hasBattery: preferences.hasBattery)
        preferences.save()
        onRequestSettingsUpdate?(true)
    }

    @objc private func restoreDefaultMonitors() {
        preferences.settings.restoreDefaultMonitors()
        preferences.save()
        onRequestSettingsUpdate?(true)
    }

    @objc private func selectBarLayoutMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = BarLayoutMode(rawValue: raw) else { return }
        preferences.settings.barLayoutMode = mode
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func selectNetworkScope(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let scope = NetworkScope(rawValue: raw) else { return }
        preferences.settings.networkScope = scope
        preferences.save()
        onRequestSettingsUpdate?(true)
    }

    @objc private func selectBatteryStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let style = BatteryStyle(rawValue: raw) else { return }
        preferences.settings.batteryStyle = style
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func selectMemoryStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let style = MemoryStyle(rawValue: raw) else { return }
        preferences.settings.memoryStyle = style
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func selectSpeedUnit(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let unit = SpeedUnit(rawValue: raw) else { return }
        preferences.settings.speedUnit = unit
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func selectTempUnit(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let unit = TemperatureUnit(rawValue: raw) else { return }
        preferences.settings.tempUnit = unit
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func selectAppearanceStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let style = AppearanceStyle(rawValue: raw) else { return }
        preferences.settings.appearanceStyle = style
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func selectRefreshInterval(_ sender: NSMenuItem) {
        preferences.settings.refreshInterval = sender.tag
        preferences.save()
        onRequestSettingsUpdate?(true)
    }

    @objc private func selectAutoCollapseDelay(_ sender: NSMenuItem) {
        preferences.settings.autoCollapseDelay = sender.tag
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func toggleHoverToExpand() {
        preferences.settings.hoverToExpand.toggle()
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func toggleHotkey() {
        preferences.settings.hotkeyEnabled.toggle()
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func selectCollapseIconStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let style = CollapseIconStyle(rawValue: raw) else { return }
        preferences.settings.collapseIconStyle = style
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func resetStatusItemPositions() {
        onResetPositions?()
    }

    @objc private func openSystemMenuBarSettings() {
        onOpenSystemMenuBarSettings?()
    }

    @objc private func showCollapseHelp() {
        onShowCollapseHelp?()
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        let targetState = !preferences.launchAtLogin
        if let error = preferences.setLaunchAtLogin(targetState) {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = L10n.tr("alert.login.title")
            alert.informativeText = L10n.fmt("alert.login.body", error.localizedDescription)
            alert.addButton(withTitle: L10n.tr("common.ok"))
            alert.runModal()
        }
    }

    @objc private func openActivityMonitor() {
        onOpenActivityMonitor?()
    }

    @objc private func quitApp() {
        onQuit?()
    }

    // MARK: - 菜单项构造辅助

    private func makeInfoItem(title: String, symbolName: String?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        if let symbolName {
            item.image = symbolImage(symbolName)
        }
        return item
    }

    private func makeActionItem(
        title: String,
        symbolName: String?,
        action: Selector,
        keyEquivalent: String = ""
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        if let symbolName {
            item.image = symbolImage(symbolName)
        }
        return item
    }

    private func symbolImage(_ name: String) -> NSImage? {
        if let cached = symbolCache[name] {
            return cached
        }
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else {
            return nil
        }
        symbolCache[name] = image
        return image
    }
}
