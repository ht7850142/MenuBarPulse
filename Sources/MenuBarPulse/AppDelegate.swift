import AppKit

/// 后台采样调度器（将非 Sendable 的底层增量状态严格封闭在串行队列内）
private final class MetricsWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.ht7850142.menubar-pulse.metrics", qos: .utility)
    private let sampler = SystemMetricsSampler()
    private var timer: DispatchSourceTimer?
    private var currentMask: SampleMask = .all

    func updateMask(_ mask: SampleMask) {
        queue.async { [weak self] in
            self?.currentMask = mask
        }
    }

    func start(
        intervalSeconds: Int,
        mask: SampleMask,
        onSample: @escaping @Sendable (MetricsSnapshot) -> Void
    ) {
        stop()

        let source = DispatchSource.makeTimerSource(queue: queue)
        queue.async { [weak self] in
            self?.currentMask = mask
        }

        let interval = DispatchTimeInterval.seconds(max(1, intervalSeconds))
        source.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(400))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let snapshot = self.sampler.sample(mask: self.currentMask)
            onSample(snapshot)
        }
        timer = source
        source.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    func sampleOnce(mask: SampleMask, onSample: @escaping @Sendable (MetricsSnapshot) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            let snapshot = self.sampler.sample(mask: mask)
            onSample(snapshot)
        }
    }

    /// 进程列表查询放到独立的并发全局队列，避免高负载时阻塞主采样计时器
    func sampleTopProcesses(onComplete: @escaping @Sendable (TopProcessesSnapshot) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = SystemMetricsSampler.sampleTopProcesses()
            onComplete(result)
        }
    }

    func resetBaseline() {
        queue.async { [weak self] in
            self?.sampler.resetBaselines()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = PreferencesStore()
    private let worker = MetricsWorker()
    private let globalHotKey = GlobalHotKey()
    private let barController = MonitorBarController()
    private var hasBuiltInBattery: Bool { preferences.hasBattery }

    private lazy var menuController = StatusMenuController(preferences: preferences)
    private lazy var popoverController = DashboardPopoverController(preferences: preferences)
    private var collapseManager: BarCollapseManager!
    private var latestSnapshot: MetricsSnapshot = .empty
    private var history = MetricsHistory()

    private var isDetailUIOpen: Bool {
        popoverController.isShown || menuController.isMenuOpen
    }

    /// 暂停采集的原因（系统睡眠、屏幕熄灭、锁屏、切换到其他用户），任一存在即暂停
    private var pauseReasons: Set<String> = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var screenObserver: NSObjectProtocol?
    private var powerStateObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuController()
        setupPopoverController()
        setupStatusItems(startCollapsed: preferences.settings.isCollapsed)

        globalHotKey.onTrigger = { [weak self] in
            self?.collapseManager.toggle()
        }

        registerWorkspaceNotifications()
        applySettingsAndRefresh(restartTimer: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        worker.stop()
        globalHotKey.invalidate()
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        for observer in distributedObservers {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        distributedObservers.removeAll()
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        if let powerStateObserver {
            NotificationCenter.default.removeObserver(powerStateObserver)
        }
    }

    private func setupMenuController() {
        menuController.snapshotProvider = { [weak self] in
            self?.latestSnapshot ?? .empty
        }
        menuController.isCollapsedProvider = { [weak self] in
            self?.collapseManager.isCollapsed ?? false
        }
        menuController.isCollapseEnabledProvider = { [weak self] in
            self?.collapseManager.isEnabled ?? false
        }
        menuController.onRequestSettingsUpdate = { [weak self] restartTimer in
            self?.applySettingsAndRefresh(restartTimer: restartTimer)
        }
        menuController.onToggleCollapse = { [weak self] in
            self?.collapseManager.toggle()
        }
        menuController.onResetPositions = { [weak self] in
            self?.resetStatusItemPositions()
        }
        menuController.onOpenSystemMenuBarSettings = {
            if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        }
        menuController.onShowCollapseHelp = {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = L10n.tr("alert.help.title")
            alert.informativeText = L10n.tr("alert.help.body")
            alert.addButton(withTitle: L10n.tr("common.got_it"))
            alert.runModal()
        }
        menuController.onOpenActivityMonitor = {
            let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
        menuController.onQuit = {
            NSApp.terminate(nil)
        }
        menuController.onRequestTopProcesses = { [weak self] in
            self?.requestTopProcessesSample()
        }
        menuController.onMenuOpenChanged = { [weak self] _ in
            self?.handleDetailUIOpenChanged()
        }
    }

    private func setupPopoverController() {
        popoverController.snapshotProvider = { [weak self] in
            self?.latestSnapshot ?? .empty
        }
        popoverController.historyProvider = { [weak self] in
            self?.history ?? MetricsHistory()
        }
        popoverController.isCollapsedProvider = { [weak self] in
            self?.collapseManager.isCollapsed ?? false
        }
        popoverController.isCollapseEnabledProvider = { [weak self] in
            self?.collapseManager.isEnabled ?? false
        }
        popoverController.onRequestSettingsUpdate = { [weak self] restartTimer in
            self?.applySettingsAndRefresh(restartTimer: restartTimer)
        }
        popoverController.onLanguageChanged = { [weak self] in
            guard let self else { return }
            self.popoverController.reloadLocalization()
            self.menuController.reloadLocalization()
            self.barController.refreshTooltips()
            self.collapseManager.refreshLocalization()
            self.barController.render(snapshot: self.latestSnapshot, settings: self.preferences.settings, force: true)
        }
        popoverController.onRequestTopProcesses = { [weak self] in
            self?.requestTopProcessesSample()
        }
        popoverController.onActivateProcess = { [weak self] name in
            self?.activateProcessOrActivityMonitor(named: name)
        }
        popoverController.onToggleCollapse = { [weak self] in
            self?.collapseManager.toggle()
        }
        popoverController.onResetPositions = { [weak self] in
            self?.resetStatusItemPositions()
        }
        popoverController.onOpenSystemMenuBarSettings = {
            if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        }
        popoverController.onShowCollapseHelp = { [weak self] in
            self?.menuController.onShowCollapseHelp?()
        }
        popoverController.onOpenActivityMonitor = { [weak self] in
            self?.menuController.onOpenActivityMonitor?()
        }
        popoverController.onQuit = {
            NSApp.terminate(nil)
        }
        popoverController.onOpenChanged = { [weak self] _ in
            self?.handleDetailUIOpenChanged()
        }
    }

    private func requestTopProcessesSample() {
        worker.sampleTopProcesses { [weak self] top in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.menuController.setTopProcesses(top)
                self.popoverController.setTopProcesses(top)
            }
        }
    }

    private func activateProcessOrActivityMonitor(named name: String) {
        let lower = name.lowercased()
        let apps = NSWorkspace.shared.runningApplications
        if let match = apps.first(where: {
            ($0.localizedName?.lowercased() == lower) ||
            ($0.executableURL?.deletingPathExtension().lastPathComponent.lowercased() == lower) ||
            ($0.bundleURL?.deletingPathExtension().lastPathComponent.lowercased() == lower)
        }) {
            if match.activationPolicy == .regular {
                popoverController.close()
                match.activate()
                return
            }
        }
        popoverController.close()
        menuController.onOpenActivityMonitor?()
    }

    private func handleDetailUIOpenChanged() {
        if isDetailUIOpen {
            // 若用户能点开仪表盘或菜单，屏幕必然处于解锁唤醒态，防止极端情况下遗漏解锁通知导致永久暂停
            setPaused(false, reason: "lock")
            setPaused(false, reason: "screen")
            collapseManager.cancelAutoCollapse()
            if !preferences.hasVisibleMonitors {
                restartSamplingIfNeeded()
            } else {
                let scope = preferences.settings.networkScope
                worker.updateMask(.menu(networkScope: scope))
                worker.sampleOnce(mask: .all(networkScope: scope)) { [weak self] snapshot in
                    DispatchQueue.main.async { [weak self] in
                        self?.handleSnapshot(snapshot, maskOverride: .all(networkScope: scope))
                    }
                }
            }
        } else {
            if !preferences.hasVisibleMonitors {
                restartSamplingIfNeeded()
            } else {
                worker.updateMask(currentSampleMask())
            }
            if collapseManager.isEnabled && !collapseManager.isCollapsed {
                collapseManager.rescheduleAutoCollapse()
            }
        }
    }

    private func setupStatusItems(startCollapsed: Bool) {
        // 先同步最右侧的监控槽位（从右到左创建），再初始化折叠控制器
        barController.onSelectItem = { [weak self] item, isRightClick in
            guard let self else { return }
            if isRightClick {
                self.popoverController.close()
                self.menuController.openMenu(from: item)
            } else {
                self.popoverController.toggle(from: item)
            }
        }
        barController.onAppearanceChanged = { [weak self] in
            guard let self else { return }
            self.barController.render(snapshot: self.latestSnapshot, settings: self.preferences.settings, force: true)
        }
        barController.syncModules(settings: preferences.settings, hasBattery: hasBuiltInBattery)

        collapseManager = BarCollapseManager(
            isEnabled: preferences.settings.collapseEnabled,
            iconStyle: preferences.settings.collapseIconStyle,
            autoCollapseDelay: preferences.settings.autoCollapseDelay,
            hoverToExpand: preferences.settings.hoverToExpand,
            startCollapsed: startCollapsed
        )
        collapseManager.onRequestMenu = { [weak self] toggleItem in
            self?.popoverController.toggle(from: toggleItem)
        }
        collapseManager.onStateChanged = { [weak self] collapsed in
            guard let self else { return }
            self.preferences.settings.isCollapsed = collapsed
            self.preferences.save()
            self.menuController.updateLiveMenuText(snapshot: self.latestSnapshot, isCollapsed: collapsed)
            if self.popoverController.isShown {
                self.popoverController.update(snapshot: self.latestSnapshot, history: self.history, isCollapsed: collapsed)
            }
        }
    }

    // MARK: - 定时采集与渲染

    private func currentSampleMask() -> SampleMask {
        let s = preferences.settings
        if isDetailUIOpen {
            return .menu(networkScope: s.networkScope)
        }
        return SampleMask(
            includeCPU: s.showCPU,
            includeCPUTemp: s.showCPUTemp,
            includeMemory: s.showMemory,
            includeNetwork: s.showNetwork,
            includeDiskIO: s.showDiskIO,
            includeBattery: s.showBattery && hasBuiltInBattery,
            includeInterfaceNames: false,
            forceSlowSensors: false,
            includeSystemPower: false,
            includeGPU: s.showGPU,
            includeMemoryDetails: false,
            includeLocalIP: false,
            networkScope: s.networkScope
        )
    }

    private func applySettingsAndRefresh(restartTimer: Bool) {
        let settings = preferences.settings

        barController.syncModules(settings: settings, hasBattery: hasBuiltInBattery)
        barController.render(snapshot: latestSnapshot, settings: settings, force: true)
        popoverController.syncSettingsUI()
        if popoverController.isShown {
            popoverController.update(snapshot: latestSnapshot, history: history, isCollapsed: collapseManager.isCollapsed)
        }

        collapseManager.setEnabled(settings.collapseEnabled)
        collapseManager.updateConfiguration(
            iconStyle: settings.collapseIconStyle,
            autoCollapseDelay: settings.autoCollapseDelay,
            hoverToExpand: settings.hoverToExpand
        )

        let wantsHotkey = settings.collapseEnabled && settings.hotkeyEnabled
        if !globalHotKey.setEnabled(wantsHotkey) && wantsHotkey {
            preferences.settings.hotkeyEnabled = false
            preferences.save()
            DispatchQueue.main.async {
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = L10n.tr("alert.hotkey.title")
                alert.informativeText = L10n.tr("alert.hotkey.body")
                alert.addButton(withTitle: L10n.tr("common.ok"))
                alert.runModal()
            }
        }

        if restartTimer {
            restartSamplingIfNeeded()
        } else {
            worker.updateMask(currentSampleMask())
        }
    }

    private func restartSamplingIfNeeded() {
        guard pauseReasons.isEmpty else {
            worker.stop()
            return
        }
        let s = preferences.settings
        let shouldSampleContinuously = preferences.hasVisibleMonitors || isDetailUIOpen
        let mask = currentSampleMask()
        if shouldSampleContinuously {
            let effectiveInterval = ProcessInfo.processInfo.isLowPowerModeEnabled
                ? max(2, s.refreshInterval * 2)
                : s.refreshInterval
            worker.start(intervalSeconds: effectiveInterval, mask: mask) { [weak self] snapshot in
                DispatchQueue.main.async { [weak self] in
                    self?.handleSnapshot(snapshot)
                }
            }
        } else {
            worker.stop()
        }
    }

    private func handleSnapshot(_ snapshot: MetricsSnapshot, maskOverride: SampleMask? = nil) {
        latestSnapshot = snapshot
        let mask = maskOverride ?? currentSampleMask()
        history.record(snapshot, mask: mask, at: ProcessInfo.processInfo.systemUptime)
        barController.render(snapshot: snapshot, settings: preferences.settings)
        menuController.updateLiveMenuText(snapshot: snapshot, isCollapsed: collapseManager.isCollapsed)
        if popoverController.isShown {
            popoverController.update(snapshot: snapshot, history: history, isCollapsed: collapseManager.isCollapsed)
        }
    }

    private func resetStatusItemPositions() {
        let keys = [
            "NSStatusItem Preferred Position io.github.ht7850142.menubar-pulse.toggle",
            "NSStatusItem Preferred Position io.github.ht7850142.menubar-pulse.separator",
            "NSStatusItem VisibleCC io.github.ht7850142.menubar-pulse.toggle",
            "NSStatusItem VisibleCC io.github.ht7850142.menubar-pulse.separator"
        ]
        for key in keys {
            UserDefaults.standard.removeObject(forKey: key)
        }

        preferences.settings.isCollapsed = false
        preferences.save()

        collapseManager.invalidate()
        barController.resetPositions(settings: preferences.settings, hasBattery: hasBuiltInBattery)
        setupStatusItems(startCollapsed: false)
        applySettingsAndRefresh(restartTimer: false)
    }

    private func setPaused(_ paused: Bool, reason: String) {
        let wasPaused = !pauseReasons.isEmpty
        if paused {
            pauseReasons.insert(reason)
        } else {
            pauseReasons.remove(reason)
        }
        let isPaused = !pauseReasons.isEmpty
        guard wasPaused != isPaused else { return }
        if isPaused {
            worker.stop()
        } else {
            worker.resetBaseline()
            if reason == "system" {
                history.clear()
            }
            restartSamplingIfNeeded()
        }
    }

    private func registerWorkspaceNotifications() {
        let center = NSWorkspace.shared.notificationCenter
        let pausePairs: [(Notification.Name, Bool, String)] = [
            (NSWorkspace.willSleepNotification, true, "system"),
            (NSWorkspace.didWakeNotification, false, "system"),
            (NSWorkspace.screensDidSleepNotification, true, "screen"),
            (NSWorkspace.screensDidWakeNotification, false, "screen"),
            (NSWorkspace.sessionDidResignActiveNotification, true, "session"),
            (NSWorkspace.sessionDidBecomeActiveNotification, false, "session")
        ]
        for (name, paused, reason) in pausePairs {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.setPaused(paused, reason: reason)
                }
            }
            workspaceObservers.append(observer)
        }

        let distCenter = DistributedNotificationCenter.default()
        let lockPairs: [(Notification.Name, Bool)] = [
            (Notification.Name("com.apple.screenIsLocked"), true),
            (Notification.Name("com.apple.screenIsUnlocked"), false)
        ]
        for (name, paused) in lockPairs {
            let observer = distCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.setPaused(paused, reason: "lock")
                }
            }
            distributedObservers.append(observer)
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.collapseManager.handleScreenParametersChanged()
                self.barController.render(snapshot: self.latestSnapshot, settings: self.preferences.settings, force: true)
            }
        }

        powerStateObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.restartSamplingIfNeeded()
            }
        }
    }
}
