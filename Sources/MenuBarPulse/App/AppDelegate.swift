import AppKit
import os

/// 主线程繁忙时只排一个刷新任务。保留最近的采样供曲线使用，界面只画最后一帧。
struct PendingSamples: Sendable {
    struct Entry: Sendable {
        let snapshot: MetricsSnapshot
        let mask: SampleMask
        let uptime: TimeInterval
        let generation: UInt
    }

    private let buffer = OSAllocatedUnfairLock(initialState: [Entry]())

    func append(_ sample: Entry) -> Bool {
        buffer.withLock { entries in
            let needsDispatch = entries.isEmpty
            if entries.count == MetricsHistory.capacity { entries.removeFirst() }
            entries.append(sample)
            return needsDispatch
        }
    }

    func drain(generation: UInt?, into history: inout MetricsHistory) -> MetricsSnapshot? {
        let samples = buffer.withLock { entries in
            defer { entries = [] }
            return entries
        }
        // 暂停时丢弃整批。重新启动采样后，同一批里也可能包含旧计时器留下的读数。
        guard let generation else { return nil }
        var latest: MetricsSnapshot?
        for sample in samples where sample.generation == generation {
            history.record(sample.snapshot, mask: sample.mask, at: sample.uptime)
            latest = sample.snapshot
        }
        return latest
    }
}

/// 后台采样调度器（将非 Sendable 的底层增量状态严格封闭在串行队列内）
private final class MetricsWorker: @unchecked Sendable {
    typealias Completion = @Sendable (MetricsSnapshot, SampleMask, TimeInterval) -> Void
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
        onSample: @escaping Completion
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
            self.sample(mask: self.currentMask, onSample: onSample)
        }
        timer = source
        source.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    func sampleOnce(mask: SampleMask, onSample: @escaping Completion) {
        queue.async { [weak self] in
            self?.sample(mask: mask, onSample: onSample)
        }
    }

    private func sample(mask: SampleMask, onSample: Completion) {
        let now = ProcessInfo.processInfo.systemUptime
        onSample(sampler.sample(mask: mask, now: now), mask, now)
    }

    /// 进程列表查询放到独立的并发全局队列，避免高负载时阻塞主采样计时器
    func sampleTopProcesses(onComplete: @escaping @Sendable (TopProcessesSnapshot) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = SystemMetricsSampler.sampleTopProcesses()
            onComplete(result)
        }
    }

    func resetBaseline(afterSystemSleep: Bool) {
        queue.async { [weak self] in
            self?.sampler.resetBaselines(afterSystemSleep: afterSystemSleep)
        }
    }
}

/// 系统唤醒、亮屏、解锁没有固定顺序，直到最后一个暂停原因解除才恢复。
struct SamplingPauseState {
    enum Reason { case system, screen, session, lock }
    enum Change: Equatable { case none, pause, resume(clearHistory: Bool) }

    private var reasons: Set<Reason> = []
    private var slept = false
    var isPaused: Bool { !reasons.isEmpty }

    mutating func set(_ paused: Bool, reason: Reason) -> Change {
        let wasPaused = isPaused
        if paused {
            reasons.insert(reason)
            if reason == .system { slept = true }
        } else {
            reasons.remove(reason)
        }
        guard wasPaused != isPaused else { return .none }
        if isPaused { return .pause }
        defer { slept = false }
        return .resume(clearHistory: slept)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = PreferencesStore()
    private let worker = MetricsWorker()
    private let globalHotKey = GlobalHotKey()
    private let barController = MonitorBarController()
    private let floatingPanel = FloatingMonitorPanelController()
    private var clippedTickStreak = 0
    private var hasBuiltInBattery: Bool { preferences.hasBattery }

    private lazy var popoverController = DashboardPopoverController(preferences: preferences)
    private var collapseManager: BarCollapseManager!
    private var latestSnapshot: MetricsSnapshot = .empty
    private var history = MetricsHistory()

    private var pauseState = SamplingPauseState()
    private var samplingGeneration: UInt = 0
    private let pendingSamples = PendingSamples()
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var screenObserver: NSObjectProtocol?
    private var powerStateObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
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
        floatingPanel.hide()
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
            self.barController.refreshTooltips()
            self.floatingPanel.refreshLocalization()
            self.collapseManager.refreshLocalization()
            self.barController.render(snapshot: self.latestSnapshot, settings: self.preferences.settings, force: true)
            self.floatingPanel.render(snapshot: self.latestSnapshot, settings: self.preferences.settings, force: true)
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
        popoverController.onResetFloatingPosition = { [weak self] in
            guard let self else { return }
            self.preferences.settings.floatingOriginX = nil
            self.preferences.settings.floatingOriginY = nil
            self.preferences.save()
            self.floatingPanel.resetPosition()
        }
        popoverController.onOpenSystemMenuBarSettings = {
            if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        }
        popoverController.onShowCollapseHelp = { [weak self] in
            self?.showCollapseHelpAlert()
        }
        popoverController.onOpenActivityMonitor = { [weak self] in
            self?.openActivityMonitor()
        }
        popoverController.onQuit = {
            NSApp.terminate(nil)
        }
        popoverController.onOpenChanged = { [weak self] open in
            self?.handleDetailUIOpenChanged(open)
        }
        popoverController.onTabChanged = { [weak self] in
            self?.updateDetailSampling()
        }
    }

    private func showCollapseHelpAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.tr("alert.help.title")
        alert.informativeText = L10n.tr("alert.help.body")
        alert.addButton(withTitle: L10n.tr("common.got_it"))
        alert.runModal()
    }

    private func openActivityMonitor() {
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func requestTopProcessesSample() {
        worker.sampleTopProcesses { [weak self] top in
            DispatchQueue.main.async { [weak self] in
                self?.popoverController.setTopProcesses(top)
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
        openActivityMonitor()
    }

    private func handleDetailUIOpenChanged(_ open: Bool) {
        if open {
            // 用户点开菜单时屏幕已经解锁，弥补可能遗漏的通知。
            setPaused(false, reason: .lock)
            setPaused(false, reason: .screen)
            collapseManager.cancelAutoCollapse()
        } else if collapseManager.isEnabled && !collapseManager.isCollapsed {
            collapseManager.rescheduleAutoCollapse()
        }
        updateDetailSampling()
    }

    private func updateDetailSampling() {
        guard preferences.hasVisibleMonitors else {
            restartSamplingIfNeeded()
            return
        }
        worker.updateMask(currentSampleMask())
        if popoverController.isOverviewShown && !pauseState.isPaused {
            let mask = SampleMask.all(
                networkScope: preferences.settings.networkScope,
                acPowerDisplay: preferences.settings.acPowerDisplay
            )
            worker.sampleOnce(mask: mask, onSample: sampleHandler())
        }
    }

    private func setupStatusItems(startCollapsed: Bool) {
        // 先同步最右侧的监控槽位（从右到左创建），再初始化折叠控制器
        barController.onSelectItem = { [weak self] item in
            self?.popoverController.toggle(from: item)
        }
        floatingPanel.onSelectView = { [weak self] view in
            self?.popoverController.toggle(from: view)
        }
        floatingPanel.onMoveOrigin = { [weak self] origin in
            guard let self else { return }
            self.preferences.settings.floatingOriginX = Double(origin.x)
            self.preferences.settings.floatingOriginY = Double(origin.y)
            self.preferences.save()
        }
        floatingPanel.onResetOrigin = { [weak self] in
            guard let self else { return }
            self.preferences.settings.floatingOriginX = nil
            self.preferences.settings.floatingOriginY = nil
            self.preferences.save()
        }
        if preferences.settings.antiHideMode != .alwaysFloat {
            barController.syncModules(settings: preferences.settings, hasBattery: hasBuiltInBattery)
        }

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
            if self.popoverController.isShown {
                self.popoverController.update(snapshot: self.latestSnapshot, history: self.history, isCollapsed: collapsed)
            }
        }
    }

    // MARK: - 定时采集与渲染

    private func enabledVisualModules(settings: DisplaySettings) -> [MonitorModule] {
        MonitorModule.visualOrder.filter { $0.isEnabled(settings: settings, hasBattery: hasBuiltInBattery) }
    }

    private func savedFloatingOrigin(settings: DisplaySettings) -> CGPoint? {
        guard let x = settings.floatingOriginX, let y = settings.floatingOriginY else { return nil }
        return CGPoint(x: x, y: y)
    }

    private func currentSampleMask() -> SampleMask {
        let s = preferences.settings
        if popoverController.isOverviewShown {
            return .menu(networkScope: s.networkScope, acPowerDisplay: s.acPowerDisplay)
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
            includeGPUTemp: s.showGPUTemp,
            includeSSDTemp: s.showSSDTemp,
            includeBatteryTemp: s.showBatteryTemp && hasBuiltInBattery,
            includeMemoryDetails: false,
            includeLocalIP: false,
            networkScope: s.networkScope,
            acPowerDisplay: s.acPowerDisplay
        )
    }

    private func applySettingsAndRefresh(restartTimer: Bool) {
        let settings = preferences.settings
        let visibleModules = enabledVisualModules(settings: settings)

        if settings.antiHideMode == .alwaysFloat && !visibleModules.isEmpty {
            clippedTickStreak = 0
            barController.invalidateAll()
            floatingPanel.show(
                modules: visibleModules,
                snapshot: latestSnapshot,
                settings: settings,
                savedOrigin: savedFloatingOrigin(settings: settings)
            )
        } else {
            barController.syncModules(settings: settings, hasBattery: hasBuiltInBattery)
            barController.render(snapshot: latestSnapshot, settings: settings, force: true)
            if settings.antiHideMode == .off || visibleModules.isEmpty {
                clippedTickStreak = 0
                floatingPanel.hide()
            } else if floatingPanel.isShown {
                floatingPanel.sync(
                    modules: visibleModules,
                    snapshot: latestSnapshot,
                    settings: settings,
                    savedOrigin: savedFloatingOrigin(settings: settings)
                )
            }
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

        // 快捷键注册和折叠开关都可能改变最终状态。面板打开期间不要重新开始自动收起倒计时。
        popoverController.syncSettingsUI()
        if popoverController.isShown {
            collapseManager.cancelAutoCollapse()
            popoverController.update(snapshot: latestSnapshot, history: history, isCollapsed: collapseManager.isCollapsed)
        }
        if restartTimer {
            restartSamplingIfNeeded()
        } else {
            worker.updateMask(currentSampleMask())
        }
    }

    private func restartSamplingIfNeeded() {
        samplingGeneration &+= 1
        guard !pauseState.isPaused else {
            worker.stop()
            return
        }
        let s = preferences.settings
        let shouldSampleContinuously = preferences.hasVisibleMonitors || popoverController.isOverviewShown
        let mask = currentSampleMask()
        if shouldSampleContinuously {
            let effectiveInterval = ProcessInfo.processInfo.isLowPowerModeEnabled
                ? max(2, s.refreshInterval * 2)
                : s.refreshInterval
            worker.start(intervalSeconds: effectiveInterval, mask: mask, onSample: sampleHandler())
        } else {
            worker.stop()
        }
    }

    private func sampleHandler() -> MetricsWorker.Completion {
        let generation = samplingGeneration
        let pending = pendingSamples
        return { [weak self] snapshot, mask, uptime in
            let entry = PendingSamples.Entry(snapshot: snapshot, mask: mask, uptime: uptime, generation: generation)
            guard pending.append(entry) else { return }
            DispatchQueue.main.async { [weak self] in
                self?.handlePendingSamples()
            }
        }
    }

    private func handlePendingSamples() {
        let generation = pauseState.isPaused ? nil : samplingGeneration
        guard let snapshot = pendingSamples.drain(generation: generation, into: &history) else { return }
        latestSnapshot = snapshot
        let s = preferences.settings
        if s.antiHideMode != .alwaysFloat {
            barController.render(snapshot: snapshot, settings: s)
        }
        if s.antiHideMode == .alwaysFloat {
            floatingPanel.render(snapshot: snapshot, settings: s)
        } else if s.antiHideMode == .autoFloat && !pauseState.isPaused && !popoverController.isShown {
            let modules = enabledVisualModules(settings: s)
            if !modules.isEmpty && barController.isAnyActiveSlotClipped() {
                clippedTickStreak += 1
                if clippedTickStreak >= 2 {
                    if floatingPanel.isShown {
                        floatingPanel.render(snapshot: snapshot, settings: s)
                    } else {
                        floatingPanel.show(
                            modules: modules,
                            snapshot: snapshot,
                            settings: s,
                            savedOrigin: savedFloatingOrigin(settings: s)
                        )
                    }
                }
            } else {
                clippedTickStreak = 0
                if floatingPanel.isShown {
                    floatingPanel.hide()
                }
            }
        }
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

    private func setPaused(_ paused: Bool, reason: SamplingPauseState.Reason) {
        switch pauseState.set(paused, reason: reason) {
        case .none:
            return
        case .pause:
            worker.stop()
        case let .resume(clearHistory):
            worker.resetBaseline(afterSystemSleep: clearHistory)
            if clearHistory { history.clear() }
            restartSamplingIfNeeded()
        }
    }

    private func registerWorkspaceNotifications() {
        let center = NSWorkspace.shared.notificationCenter
        let pausePairs: [(Notification.Name, Bool, SamplingPauseState.Reason)] = [
            (NSWorkspace.willSleepNotification, true, .system),
            (NSWorkspace.didWakeNotification, false, .system),
            (NSWorkspace.screensDidSleepNotification, true, .screen),
            (NSWorkspace.screensDidWakeNotification, false, .screen),
            (NSWorkspace.sessionDidResignActiveNotification, true, .session),
            (NSWorkspace.sessionDidBecomeActiveNotification, false, .session)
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
                    self?.setPaused(paused, reason: .lock)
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
                self.floatingPanel.handleScreenParametersChanged()
                self.barController.render(snapshot: self.latestSnapshot, settings: self.preferences.settings, force: true)
                self.floatingPanel.render(snapshot: self.latestSnapshot, settings: self.preferences.settings, force: true)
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
