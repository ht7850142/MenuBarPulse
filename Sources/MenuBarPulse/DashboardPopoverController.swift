import AppKit

/// Frosted-glass dashboard card background (dynamically adapts to Light/Dark appearance).
@MainActor
private final class DashboardCardView: NSView {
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
private final class HairlineView: NSView {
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
private final class PillBadgeView: NSView {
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
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Interactive row in the Top 3 CPU/Memory process list.
@MainActor
private final class ClickableProcessRow: NSControl {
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

/// Pure AppKit frosted-glass NSPopover dashboard (Overview with 60s curves + NSSwitch Settings).
@MainActor
final class DashboardPopoverController: NSObject, NSPopoverDelegate {
    static let popoverWidth: CGFloat = 324
    static let popoverHeight: CGFloat = 562

    private let preferences: PreferencesStore
    private var popover: NSPopover?
    private var ranking = RankingCache()

    private var rootView: NSVisualEffectView?
    private var tabSegment: NSSegmentedControl?
    private var subtitleLabel: NSTextField?
    private var headerDividerView: NSView?
    private var footerDividerView: NSView?
    private var overviewContainer: NSView?
    private var settingsContainer: NSScrollView?
    private var currentTab: Int = 0

    // Overview controls
    private var cpuPercentLabel: NSTextField?
    private var cpuTempLabel: NSTextField?
    private var cpuSplitLabel: NSTextField?
    private var cpuSparkline: SparklineView?
    private var coreBarsView: CoreBarsView?

    private var gpuDivider: NSView?
    private var gpuSectionView: NSView?
    private var gpuPercentLabel: NSTextField?
    private var gpuTempLabel: NSTextField?
    private var gpuMemLabel: NSTextField?
    private var gpuSparkline: SparklineView?

    private var memPressureBadge: PillBadgeView?
    private var memSummaryLabel: NSTextField?
    private var memBarView: MemorySegmentedBarView?
    private var memBreakdownLabel: NSTextField?
    private var memSwapLabel: NSTextField?
    private var memSparkline: SparklineView?

    private var netInterfaceBadge: NSTextField?
    private var netIPButton: NSButton?
    private var netDownLabel: NSTextField?
    private var netUpLabel: NSTextField?
    private var netTotalLabel: NSTextField?
    private var netSparkline: SparklineView?
    private var diskTempLabel: NSTextField?
    private var diskDetailLabel: NSTextField?
    private var diskTotalLabel: NSTextField?

    private var batteryIconView: NSImageView?
    private var batteryTitleLabel: NSTextField?
    private var batteryWattsLabel: NSTextField?
    private var batteryDetailLabel: NSTextField?

    private var topAgeLabel: NSTextField?
    private var topStatusLabel: NSTextField?
    private var topCPURows: [ClickableProcessRow] = []
    private var topMemRows: [ClickableProcessRow] = []
    private var topColumnsStack: NSView?

    private var footerFootprintLabel: NSTextField?
    private var footerCollapseButton: NSButton?

    // Settings controls (native NSSwitch)
    private var monitorSwitches: [String: NSSwitch] = [:]
    private var restoreDefaultsButton: NSButton?
    private var layoutSegment: NSSegmentedControl?
    private var memoryStylePopUp: NSPopUpButton?
    private var batteryStylePopUp: NSPopUpButton?
    private var appearanceSegment: NSSegmentedControl?
    private var networkScopeSegment: NSSegmentedControl?
    private var speedUnitSegment: NSSegmentedControl?
    private var tempUnitSegment: NSSegmentedControl?
    private var refreshSegment: NSSegmentedControl?
    private var collapseEnableSwitch: NSSwitch?
    private var hoverExpandSwitch: NSSwitch?
    private var hotkeySwitch: NSSwitch?
    private var collapseIconSegment: NSSegmentedControl?
    private var autoCollapsePopUp: NSPopUpButton?
    private var languagePopUp: NSPopUpButton?
    private var loginSwitch: NSSwitch?

    // Click-to-close debounce & idle teardown
    private weak var lastAnchorButton: NSStatusBarButton?
    private var lastClosedUptime: TimeInterval = 0
    private var ipResetWorkItem: DispatchWorkItem?
    private var idleUnloadWorkItem: DispatchWorkItem?
    private var pendingRanking: DispatchWorkItem?
    private var cachedIPAddress: String?
    private var showingCopiedIP = false
    private lazy var chipName = SystemMetricsSampler.chipDisplayName()
    private lazy var cachedTopologySummary = SystemMetricsSampler.cpuCoreTopologySummary()
    private var lastBatteryIconName: String?

    var snapshotProvider: (() -> MetricsSnapshot)?
    var historyProvider: (() -> MetricsHistory)?
    var isCollapsedProvider: (() -> Bool)?
    var isCollapseEnabledProvider: (() -> Bool)?

    var onOpenChanged: ((Bool) -> Void)?
    var onTabChanged: (() -> Void)?
    var onRequestSettingsUpdate: ((_ restartTimer: Bool) -> Void)?
    var onLanguageChanged: (() -> Void)?
    var onRequestTopProcesses: (() -> Void)?
    var onActivateProcess: ((String) -> Void)?
    var onToggleCollapse: (() -> Void)?
    var onResetPositions: (() -> Void)?
    var onOpenSystemMenuBarSettings: (() -> Void)?
    var onShowCollapseHelp: (() -> Void)?
    var onOpenActivityMonitor: (() -> Void)?
    var onQuit: (() -> Void)?

    var isShown: Bool {
        popover?.isShown == true
    }

    var isOverviewShown: Bool {
        isShown && currentTab == 0
    }

    init(preferences: PreferencesStore) {
        self.preferences = preferences
        super.init()
    }

    func toggle(from item: NSStatusItem) {
        guard let button = item.button else { return }
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if lastAnchorButton === button && (now - lastClosedUptime) < 0.25 {
            lastAnchorButton = nil
            return
        }
        show(from: button)
    }

    func close() {
        if let popover, popover.isShown {
            popover.performClose(nil)
        }
    }

    func reloadLocalization() {
        cachedTopologySummary = SystemMetricsSampler.cpuCoreTopologySummary()
        guard rootView != nil else { return }
        let savedTab = currentTab
        unloadViews(detachContentController: false)
        ensureViewLoaded()
        updateFooterFootprint()
        if let snapshot = snapshotProvider?(), let history = historyProvider?() {
            update(snapshot: snapshot, history: history, isCollapsed: isCollapsedProvider?() ?? false)
        }
        rebuildTopProcessesUI()
        switchTab(savedTab)
        syncSettingsUI()
    }

    func unloadViewsIfClosed() {
        guard !isShown else { return }
        unloadViews()
    }

    private func unloadViews(detachContentController: Bool = true) {
        idleUnloadWorkItem?.cancel()
        idleUnloadWorkItem = nil
        ipResetWorkItem?.cancel()
        ipResetWorkItem = nil
        showingCopiedIP = false
        lastBatteryIconName = nil
        cachedIPAddress = nil

        if detachContentController {
            popover?.delegate = nil
            popover?.contentViewController = nil
            popover = nil
        }
        rootView = nil
        tabSegment = nil
        subtitleLabel = nil
        headerDividerView = nil
        footerDividerView = nil
        overviewContainer = nil
        settingsContainer = nil

        cpuPercentLabel = nil
        cpuTempLabel = nil
        cpuSplitLabel = nil
        cpuSparkline = nil
        coreBarsView = nil

        gpuDivider = nil
        gpuSectionView = nil
        gpuPercentLabel = nil
        gpuTempLabel = nil
        gpuMemLabel = nil
        gpuSparkline = nil

        memPressureBadge = nil
        memSummaryLabel = nil
        memBarView = nil
        memBreakdownLabel = nil
        memSwapLabel = nil
        memSparkline = nil

        netInterfaceBadge = nil
        netIPButton = nil
        netDownLabel = nil
        netUpLabel = nil
        netTotalLabel = nil
        netSparkline = nil
        diskTempLabel = nil
        diskDetailLabel = nil
        diskTotalLabel = nil

        batteryIconView = nil
        batteryTitleLabel = nil
        batteryWattsLabel = nil
        batteryDetailLabel = nil

        topAgeLabel = nil
        topStatusLabel = nil
        topCPURows.removeAll()
        topMemRows.removeAll()
        topColumnsStack = nil

        footerFootprintLabel = nil
        footerCollapseButton = nil

        monitorSwitches.removeAll()
        restoreDefaultsButton = nil
        layoutSegment = nil
        memoryStylePopUp = nil
        batteryStylePopUp = nil
        appearanceSegment = nil
        networkScopeSegment = nil
        speedUnitSegment = nil
        tempUnitSegment = nil
        refreshSegment = nil
        collapseEnableSwitch = nil
        hoverExpandSwitch = nil
        hotkeySwitch = nil
        collapseIconSegment = nil
        autoCollapsePopUp = nil
        languagePopUp = nil
        loginSwitch = nil
    }

    private func show(from button: NSStatusBarButton) {
        idleUnloadWorkItem?.cancel()
        idleUnloadWorkItem = nil
        let popover = ensureViewLoaded()
        lastAnchorButton = button
        popover.contentSize = NSSize(width: Self.popoverWidth, height: Self.popoverHeight)
        syncSettingsUI()
        updateFooterFootprint()
        if let snapshot = snapshotProvider?(), let history = historyProvider?() {
            update(snapshot: snapshot, history: history, isCollapsed: isCollapsedProvider?() ?? false)
        }
        switchTab(currentTab)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        if currentTab == 0 {
            triggerRankingIfNeeded(deferred: true)
        }
        onOpenChanged?(true)
    }

    // MARK: - NSPopoverDelegate

    func popoverWillClose(_ notification: Notification) {
        cancelPendingRanking()
    }

    func popoverDidClose(_ notification: Notification) {
        lastClosedUptime = ProcessInfo.processInfo.systemUptime
        cancelPendingRanking()
        ipResetWorkItem?.cancel()
        ipResetWorkItem = nil
        showingCopiedIP = false
        idleUnloadWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.unloadViewsIfClosed()
        }
        idleUnloadWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: work)
        onOpenChanged?(false)
    }

    // MARK: - Data Updates & Ranking

    func triggerRankingIfNeeded(deferred: Bool = false) {
        let start = ranking.begin(at: ProcessInfo.processInfo.systemUptime)
        if rootView != nil {
            rebuildTopProcessesUI()
        }
        guard start else { return }
        guard deferred else {
            onRequestTopProcesses?()
            return
        }
        // 只看一眼或直接切去设置时，避免启动 ps 和多组 footprint。
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingRanking = nil
            guard self.isOverviewShown else {
                self.ranking.cancelPending()
                return
            }
            self.onRequestTopProcesses?()
        }
        pendingRanking = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(350), execute: work)
    }

    private func cancelPendingRanking() {
        guard let pendingRanking else { return }
        pendingRanking.cancel()
        self.pendingRanking = nil
        ranking.cancelPending()
    }

    func refreshTopProcessesNow() {
        cancelPendingRanking()
        ranking.invalidate()
        triggerRankingIfNeeded()
    }

    func setTopProcesses(_ snapshot: TopProcessesSnapshot) {
        ranking.finish(snapshot, at: ProcessInfo.processInfo.systemUptime)
        if rootView != nil && currentTab == 0 {
            rebuildTopProcessesUI()
        }
    }

    func update(snapshot: MetricsSnapshot, history: MetricsHistory, isCollapsed: Bool) {
        guard rootView != nil else { return }

        let s = preferences.settings
        let collapseOn = isCollapseEnabledProvider?() ?? s.collapseEnabled
        footerCollapseButton?.isHidden = !collapseOn
        footerCollapseButton?.title = isCollapsed ? L10n.tr("footer.expand_icons") : L10n.tr("footer.collapse_icons")
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        var subtitleParts = [chipName]
        if let topo = cachedTopologySummary {
            subtitleParts.append(topo)
        }
        let subtitle = subtitleParts.joined(separator: " · ") + (lowPower ? L10n.tr("subtitle.low_power") : "")
        if subtitleLabel?.stringValue != subtitle { subtitleLabel?.stringValue = subtitle }
        guard currentTab == 0 else { return }

        let tempUnit = s.tempUnit
        let speedUnit = s.speedUnit

        // 1. CPU & GPU
        let cpu = snapshot.cpu
        setText(cpuPercentLabel, "\(cpu.totalPercentageInt)%")
        cpuPercentLabel?.textColor = MonitorStatusRenderer.accentColor(for: AlertThresholds.cpuUsage.tier(for: cpu.totalRatio), fallback: .labelColor)
        setText(cpuTempLabel, MetricsFormatter.formatDetailedTemp(cpu.temperatureCelsius, unit: tempUnit))
        cpuTempLabel?.textColor = MonitorStatusRenderer.accentColor(
            for: AlertThresholds.cpuTemperature.tier(for: cpu.temperatureCelsius), fallback: .secondaryLabelColor
        )
        if let peakC = cpu.peakTemperatureCelsius {
            cpuTempLabel?.toolTip = L10n.fmt("cpu.peak_tooltip", MetricsFormatter.formatDetailedTemp(peakC, unit: tempUnit), cpu.sensorCount)
        } else {
            cpuTempLabel?.toolTip = nil
        }
        setText(cpuSplitLabel, L10n.fmt("cpu.split", cpu.userPercentageInt, cpu.systemPercentageInt))
        cpuSparkline?.update(primary: history.cpu.orderedValues)
        coreBarsView?.update(ratios: cpu.perCoreRatios)

        let showGPURow = snapshot.gpu.isAvailable || s.showGPU || s.showGPUTemp
        gpuDivider?.isHidden = !showGPURow
        gpuSectionView?.isHidden = !showGPURow
        if showGPURow {
            let gpu = snapshot.gpu
            setText(gpuPercentLabel, gpu.isAvailable ? "\(gpu.utilizationPercentageInt)%" : "--%")
            gpuPercentLabel?.textColor = MonitorStatusRenderer.accentColor(for: AlertThresholds.gpuUsage.tier(for: gpu.utilizationRatio), fallback: .labelColor)
            if let gTemp = gpu.temperatureCelsius {
                setText(gpuTempLabel, MetricsFormatter.formatCompactTemp(gTemp, unit: tempUnit))
                gpuTempLabel?.textColor = MonitorStatusRenderer.accentColor(for: AlertThresholds.gpuTemperature.tier(for: gTemp), fallback: .secondaryLabelColor)
                gpuTempLabel?.isHidden = false
            } else {
                gpuTempLabel?.isHidden = true
            }
            if let mem = gpu.inUseMemoryBytes, mem > 0 {
                setText(gpuMemLabel, L10n.fmt("gpu.mem", MetricsFormatter.formatCompactGB(mem)))
            } else if gpu.isAvailable {
                setText(gpuMemLabel, L10n.fmt("gpu.render", Int((gpu.rendererRatio * 100).rounded())))
            } else {
                setText(gpuMemLabel, L10n.tr("gpu.unavailable"))
            }
            gpuSparkline?.update(primary: history.gpu.orderedValues)
        }

        // 2. Memory
        let mem = snapshot.memory
        let pressureColor = MonitorStatusRenderer.accentColor(
            for: mem.pressureAlertTier,
            fallback: mem.pressureLevel == 1 ? .systemGreen : .secondaryLabelColor
        )
        memPressureBadge?.configure(text: mem.pressureBadgeText, tint: pressureColor)
        memPressureBadge?.toolTip = mem.pressurePercent.map {
            L10n.fmt("mem.pressure.tooltip", $0, 100 - $0)
        }
        setText(memSummaryLabel, String(
            format: "%@ / %@ (%d%%)",
            MetricsFormatter.formatCompactGB(mem.usedBytes),
            MetricsFormatter.formatCompactGB(mem.totalBytes),
            mem.usedPercentageInt
        ))
        memSummaryLabel?.textColor = MonitorStatusRenderer.accentColor(for: mem.pressureAlertTier, fallback: .labelColor)
        let total = max(1.0, Double(mem.totalBytes))
        memBarView?.update(
            appRatio: Double(mem.appBytes) / total,
            wiredRatio: Double(mem.wiredBytes) / total,
            compressedRatio: Double(mem.compressedBytes) / total
        )
        setText(memBreakdownLabel, L10n.fmt(
            "mem.breakdown",
            MetricsFormatter.formatCompactGB(mem.appBytes),
            MetricsFormatter.formatCompactGB(mem.wiredBytes),
            MetricsFormatter.formatCompactGB(mem.compressedBytes)
        ))
        let swapText = MetricsFormatter.formatCompactSwap(mem.swapUsedBytes, totalBytes: mem.swapTotalBytes)
        setText(memSwapLabel, L10n.fmt("mem.swap", swapText))
        memSparkline?.setSecondaryColor(pressureColor)
        memSparkline?.update(
            primary: history.memory.orderedValues,
            secondary: history.memoryPressure.orderedValues
        )

        // 3. Network & Disk
        let net = snapshot.network
        if s.networkScope == .primary, let primary = net.primaryInterface {
            setText(netInterfaceBadge, L10n.fmt("net.primary_badge", primary))
        } else if !net.activeInterfaces.isEmpty {
            setText(netInterfaceBadge, net.activeInterfaces.prefix(2).joined(separator: ", "))
        } else {
            setText(netInterfaceBadge, L10n.tr("net.no_conn"))
        }
        cachedIPAddress = net.localIPv4
        if !showingCopiedIP {
            if let ip = net.localIPv4 {
                if netIPButton?.title != ip { netIPButton?.title = ip }
                netIPButton?.isEnabled = true
                netIPButton?.isHidden = false
            } else {
                netIPButton?.isHidden = true
            }
        }
        setText(netDownLabel, "↓ \(MetricsFormatter.formatDetailedSpeed(net.downloadBytesPerSec, unit: speedUnit))")
        setText(netUpLabel, "↑ \(MetricsFormatter.formatDetailedSpeed(net.uploadBytesPerSec, unit: speedUnit))")
        setText(netTotalLabel, "↓\(MetricsFormatter.formatTotalBytes(net.sessionDownloadBytes)) ↑\(MetricsFormatter.formatTotalBytes(net.sessionUploadBytes))")
        netSparkline?.update(primary: history.netDown.orderedValues, secondary: history.netUp.orderedValues)

        let disk = snapshot.disk
        if let dTemp = disk.temperatureCelsius {
            setText(diskTempLabel, MetricsFormatter.formatCompactTemp(dTemp, unit: tempUnit))
            diskTempLabel?.textColor = MonitorStatusRenderer.accentColor(for: AlertThresholds.ssdTemperature.tier(for: dTemp), fallback: .secondaryLabelColor)
            diskTempLabel?.isHidden = false
        } else {
            diskTempLabel?.isHidden = true
        }
        setText(diskDetailLabel, L10n.fmt(
            "disk.rw",
            MetricsFormatter.formatCompactSpeed(disk.readBytesPerSec, unit: .bytes),
            MetricsFormatter.formatCompactSpeed(disk.writeBytesPerSec, unit: .bytes)
        ))
        setText(diskTotalLabel, "\(MetricsFormatter.formatTotalBytes(disk.sessionReadBytes)) / \(MetricsFormatter.formatTotalBytes(disk.sessionWriteBytes))")

        // 4. Battery
        let bat = snapshot.battery
        if !bat.isPresent {
            if lastBatteryIconName != "powerplug" {
                batteryIconView?.image = sfSymbol("powerplug", size: 13)
                lastBatteryIconName = "powerplug"
            }
            batteryIconView?.contentTintColor = .secondaryLabelColor
            setText(batteryTitleLabel, L10n.tr("bat.none.title"))
            setText(batteryWattsLabel, "AC")
            batteryWattsLabel?.textColor = .secondaryLabelColor
            setText(batteryDetailLabel, L10n.tr("bat.none.detail"))
        } else {
            let stateText: String
            let iconName: String
            let iconColor: NSColor
            if bat.isCharging {
                stateText = L10n.tr("bat.state.charging")
                iconName = "battery.100percent.bolt"
                iconColor = .systemGreen
            } else if bat.externalConnected {
                stateText = bat.fullyCharged ? L10n.tr("bat.state.full") : L10n.tr("bat.state.hold")
                iconName = "powerplug.fill"
                iconColor = .secondaryLabelColor
            } else {
                stateText = L10n.tr("bat.state.battery")
                iconName = bat.capacityPercent <= 20 ? "battery.25percent" : "battery.75percent"
                if bat.capacityPercent <= 10 {
                    iconColor = .systemRed
                } else if bat.capacityPercent <= 20 {
                    iconColor = .systemOrange
                } else if bat.capacityPercent <= 30 {
                    iconColor = MonitorStatusRenderer.amberWarningColor
                } else {
                    iconColor = .labelColor
                }
            }
            if lastBatteryIconName != iconName {
                batteryIconView?.image = sfSymbol(iconName, size: 13)
                lastBatteryIconName = iconName
            }
            batteryIconView?.contentTintColor = iconColor
            setText(batteryTitleLabel, "\(bat.capacityPercent)% · \(stateText)")
            setText(batteryWattsLabel, MetricsFormatter.formatCompactWatts(bat))
            if bat.isCharging {
                batteryWattsLabel?.textColor = .systemGreen
                batteryTitleLabel?.textColor = .labelColor
            } else if !bat.externalConnected && bat.capacityPercent <= 30 {
                batteryWattsLabel?.textColor = iconColor
                batteryTitleLabel?.textColor = iconColor
            } else {
                batteryWattsLabel?.textColor = .labelColor
                batteryTitleLabel?.textColor = .labelColor
            }

            var parts: [String] = []
            if let sysW = bat.systemWatts {
                parts.append(L10n.fmt("bat.sys_watts", sysW))
            }
            if let health = bat.healthPercent {
                parts.append(L10n.fmt("bat.health", health))
            }
            if let bTemp = bat.temperatureCelsius {
                parts.append(MetricsFormatter.formatDetailedTemp(bTemp, unit: tempUnit))
            }
            parts.append(L10n.fmt("bat.cycles", bat.cycleCount))
            if let mins = bat.timeRemainingMinutes {
                let dur = MetricsFormatter.formatMinutes(mins)
                parts.append(bat.isCharging ? L10n.fmt("bat.to_full", dur) : L10n.fmt("bat.remaining", dur))
            } else if bat.externalConnected && bat.adapterWatts > 0 {
                parts.append(L10n.fmt("bat.adapter", bat.adapterWatts))
            }
            setText(batteryDetailLabel, parts.joined(separator: " · "))
        }

        updateRankingStatus()
    }

    func syncSettingsUI() {
        guard rootView != nil else { return }
        let s = preferences.settings
        let hasBattery = preferences.hasBattery
        footerCollapseButton?.isHidden = !s.collapseEnabled
        guard settingsContainer != nil else { return }

        monitorSwitches["network"]?.state = s.showNetwork ? .on : .off
        monitorSwitches["disk"]?.state = s.showDiskIO ? .on : .off
        monitorSwitches["cpu"]?.state = s.showCPU ? .on : .off
        monitorSwitches["cpuTemp"]?.state = s.showCPUTemp ? .on : .off
        monitorSwitches["gpu"]?.state = s.showGPU ? .on : .off
        monitorSwitches["gpuTemp"]?.state = s.showGPUTemp ? .on : .off
        monitorSwitches["ssdTemp"]?.state = s.showSSDTemp ? .on : .off
        monitorSwitches["memory"]?.state = s.showMemory ? .on : .off
        monitorSwitches["memoryPressure"]?.state = s.showMemoryPressure ? .on : .off
        monitorSwitches["battery"]?.state = s.showBattery ? .on : .off
        monitorSwitches["battery"]?.isEnabled = hasBattery
        monitorSwitches["batteryTemp"]?.state = s.showBatteryTemp ? .on : .off
        monitorSwitches["batteryTemp"]?.isEnabled = hasBattery
        restoreDefaultsButton?.isHidden = s.usesDefaultMonitors

        if let idx = BarLayoutMode.allCases.firstIndex(of: s.barLayoutMode) {
            layoutSegment?.selectedSegment = idx
        }
        if let idx = MemoryStyle.allCases.firstIndex(of: s.memoryStyle) {
            memoryStylePopUp?.selectItem(at: idx)
        }
        memoryStylePopUp?.isEnabled = s.showMemory
        if let idx = BatteryStyle.allCases.firstIndex(of: s.batteryStyle) {
            batteryStylePopUp?.selectItem(at: idx)
        }
        batteryStylePopUp?.isEnabled = s.showBattery && hasBattery
        if let idx = AppearanceStyle.allCases.firstIndex(of: s.appearanceStyle) {
            appearanceSegment?.selectedSegment = idx
        }

        if let idx = NetworkScope.allCases.firstIndex(of: s.networkScope) {
            networkScopeSegment?.selectedSegment = idx
        }
        if let idx = SpeedUnit.allCases.firstIndex(of: s.speedUnit) {
            speedUnitSegment?.selectedSegment = idx
        }
        speedUnitSegment?.isEnabled = s.showNetwork
        if let idx = TemperatureUnit.allCases.firstIndex(of: s.tempUnit) {
            tempUnitSegment?.selectedSegment = idx
        }
        tempUnitSegment?.isEnabled = s.showCPUTemp || s.showGPUTemp || s.showSSDTemp || (s.showBatteryTemp && hasBattery)
        if let idx = PreferencesStore.refreshIntervalOptions.firstIndex(of: s.refreshInterval) {
            refreshSegment?.selectedSegment = idx
        }

        let collapseOn = s.collapseEnabled
        collapseEnableSwitch?.state = collapseOn ? .on : .off
        hoverExpandSwitch?.state = s.hoverToExpand ? .on : .off
        hoverExpandSwitch?.isEnabled = collapseOn
        hotkeySwitch?.state = s.hotkeyEnabled ? .on : .off
        hotkeySwitch?.isEnabled = collapseOn
        if let idx = CollapseIconStyle.allCases.firstIndex(of: s.collapseIconStyle) {
            collapseIconSegment?.selectedSegment = idx
        }
        collapseIconSegment?.isEnabled = collapseOn
        if let idx = PreferencesStore.autoCollapseOptions.firstIndex(of: s.autoCollapseDelay) {
            autoCollapsePopUp?.selectItem(at: idx)
        }
        autoCollapsePopUp?.isEnabled = collapseOn
        footerCollapseButton?.isHidden = !collapseOn

        if let idx = AppLanguage.allCases.firstIndex(of: s.language) {
            languagePopUp?.selectItem(at: idx)
        }
        loginSwitch?.state = preferences.launchAtLogin ? .on : .off
    }

    private func updateFooterFootprint() {
        if let bytes = SystemMetricsSampler.selfPhysicalFootprintBytes() {
            footerFootprintLabel?.stringValue = L10n.fmt("footer.self_mem", Double(bytes) / 1_048_576.0)
        } else {
            footerFootprintLabel?.stringValue = ""
        }
    }

    private func updateRankingStatus() {
        guard let label = topAgeLabel else { return }
        let text: String
        var tooltip: String?
        if ranking.isLoading {
            text = L10n.tr("proc.sampling")
        } else if ranking.latest.incomplete {
            let empty = ranking.latest.topCPU.isEmpty && ranking.latest.topMemory.isEmpty
            text = L10n.tr(empty ? "proc.none_data" : "proc.partial")
            tooltip = L10n.tr("proc.incomplete")
        } else if let age = ranking.ageSeconds(at: ProcessInfo.processInfo.systemUptime) {
            text = age < 2 ? L10n.tr("proc.just_now") : L10n.fmt("proc.seconds_ago", age)
        } else {
            text = ""
        }
        if label.stringValue != text { label.stringValue = text }
        if label.toolTip != tooltip { label.toolTip = tooltip }
    }

    private func rebuildTopProcessesUI() {
        guard topCPURows.count == 3, topMemRows.count == 3 else { return }
        updateRankingStatus()
        if ranking.isLoading {
            topStatusLabel?.stringValue = L10n.tr("proc.loading")
            topStatusLabel?.isHidden = false
            topColumnsStack?.isHidden = true
            return
        }

        topStatusLabel?.isHidden = true
        topColumnsStack?.isHidden = false
        let latest = ranking.latest
        for i in 0 ..< 3 {
            if i < latest.topCPU.count {
                let entry = latest.topCPU[i]
                topCPURows[i].configure(rank: i + 1, name: entry.name, value: String(format: "%.1f%%", entry.cpuPercent))
            } else {
                topCPURows[i].configure(rank: i + 1, name: nil, value: nil)
            }
            if i < latest.topMemory.count {
                let entry = latest.topMemory[i]
                topMemRows[i].configure(
                    rank: i + 1,
                    name: entry.name,
                    value: MetricsFormatter.formatCompactGB(entry.memoryBytes),
                    isAccent: i == 0
                )
            } else {
                topMemRows[i].configure(rank: i + 1, name: nil, value: nil)
            }
        }
    }

    // MARK: - View Construction

    @discardableResult
    private func ensureViewLoaded() -> NSPopover {
        if let popover, rootView != nil { return popover }
        // 语言切换时保留已打开的窗口，空闲卸载后才重新创建。
        let popover = self.popover ?? NSPopover()
        if self.popover == nil {
            popover.behavior = .transient
            popover.animates = true
            popover.delegate = self
            self.popover = popover
        }

        let visual = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: Self.popoverWidth, height: Self.popoverHeight))
        visual.material = .popover
        visual.blendingMode = .behindWindow
        visual.state = .active
        visual.translatesAutoresizingMaskIntoConstraints = false

        let header = buildHeaderView()
        let headerDivider = HairlineView()
        let footerDivider = HairlineView()
        let footer = buildFooterView()

        visual.addSubview(header)
        visual.addSubview(headerDivider)
        visual.addSubview(footerDivider)
        visual.addSubview(footer)

        NSLayoutConstraint.activate([
            visual.widthAnchor.constraint(equalToConstant: Self.popoverWidth),
            visual.heightAnchor.constraint(equalToConstant: Self.popoverHeight),

            header.topAnchor.constraint(equalTo: visual.topAnchor),
            header.leadingAnchor.constraint(equalTo: visual.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: visual.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 42),

            headerDivider.topAnchor.constraint(equalTo: header.bottomAnchor),
            headerDivider.leadingAnchor.constraint(equalTo: visual.leadingAnchor),
            headerDivider.trailingAnchor.constraint(equalTo: visual.trailingAnchor),

            footerDivider.leadingAnchor.constraint(equalTo: visual.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: visual.trailingAnchor),
            footerDivider.bottomAnchor.constraint(equalTo: footer.topAnchor),

            footer.leadingAnchor.constraint(equalTo: visual.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: visual.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: visual.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: 32)
        ])

        rootView = visual
        headerDividerView = headerDivider
        footerDividerView = footerDivider
        if currentTab == 0 { ensureOverviewLoaded() }

        let vc = NSViewController()
        vc.view = visual
        popover.contentViewController = vc
        return popover
    }

    private func ensureOverviewLoaded() {
        guard overviewContainer == nil, let visual = rootView,
              let header = headerDividerView, let footer = footerDividerView else { return }
        let overview = buildOverviewView()
        visual.addSubview(overview)
        NSLayoutConstraint.activate([
            overview.topAnchor.constraint(equalTo: header.bottomAnchor),
            overview.leadingAnchor.constraint(equalTo: visual.leadingAnchor),
            overview.trailingAnchor.constraint(equalTo: visual.trailingAnchor),
            overview.bottomAnchor.constraint(equalTo: footer.topAnchor)
        ])
        overviewContainer = overview
    }

    private func ensureSettingsLoaded() {
        guard settingsContainer == nil,
              let visual = rootView,
              let headerDivider = headerDividerView,
              let footerDivider = footerDividerView else { return }

        let settings = buildSettingsView()
        visual.addSubview(settings)
        NSLayoutConstraint.activate([
            settings.topAnchor.constraint(equalTo: headerDivider.bottomAnchor),
            settings.leadingAnchor.constraint(equalTo: visual.leadingAnchor),
            settings.trailingAnchor.constraint(equalTo: visual.trailingAnchor),
            settings.bottomAnchor.constraint(equalTo: footerDivider.topAnchor)
        ])
        settings.isHidden = (currentTab != 1)
        settingsContainer = settings
        syncSettingsUI()
    }

    private func buildHeaderView() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: "MenuBarPulse")
        title.font = .systemFont(ofSize: 12.5, weight: .semibold)
        title.textColor = .labelColor
        title.translatesAutoresizingMaskIntoConstraints = false

        let subtitle = NSTextField(labelWithString: chipName)
        subtitle.font = .systemFont(ofSize: isCJK ? 9.0 : 9.5, weight: .regular)
        subtitle.textColor = .secondaryLabelColor
        subtitle.lineBreakMode = .byTruncatingTail
        subtitle.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel = subtitle

        let leftStack = NSStackView(views: [title, subtitle])
        leftStack.orientation = .vertical
        leftStack.alignment = .leading
        leftStack.spacing = 0.5
        leftStack.translatesAutoresizingMaskIntoConstraints = false

        let seg = NSSegmentedControl(
            labels: [L10n.tr("tab.overview"), L10n.tr("tab.settings")],
            trackingMode: .selectOne,
            target: self,
            action: #selector(tabChanged(_:))
        )
        seg.controlSize = .small
        seg.font = .systemFont(ofSize: isCJK ? 9.8 : 10.5, weight: .medium)
        seg.selectedSegment = 0
        seg.translatesAutoresizingMaskIntoConstraints = false
        seg.widthAnchor.constraint(greaterThanOrEqualToConstant: 108).isActive = true
        seg.setContentCompressionResistancePriority(.required, for: .horizontal)
        tabSegment = seg

        view.addSubview(leftStack)
        view.addSubview(seg)
        NSLayoutConstraint.activate([
            leftStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            leftStack.trailingAnchor.constraint(lessThanOrEqualTo: seg.leadingAnchor, constant: -8),
            leftStack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            seg.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            seg.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        return view
    }

    private func buildOverviewView() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [
            buildComputeCard(),
            buildMemoryCard(),
            buildNetworkDiskCard(),
            buildBatteryCard(),
            buildTopProcessesCard()
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -8)
        ])
        for arranged in stack.arrangedSubviews {
            arranged.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return container
    }

    private func buildComputeCard() -> NSView {
        let card = DashboardCardView()

        let cpuBadge = makeCardTitle(L10n.tr("card.cpu"), symbol: "cpu")
        let pct = makeMonoValueLabel("--%", size: 12.5, weight: .semibold)
        cpuPercentLabel = pct
        let temp = makeMonoValueLabel("--°C", size: 10.5, weight: .medium, color: .secondaryLabelColor)
        cpuTempLabel = temp
        let split = makeMutedLabel(L10n.fmt("cpu.split", 0, 0), size: isCJK ? 9.0 : 9.5)
        cpuSplitLabel = split

        let cpuTop = makeRow([cpuBadge, pct, temp, makeSpacer(), split], spacing: 6)

        let spark = SparklineView(primaryColor: .systemBlue, fixedMax: 1.0, capacity: 60)
        spark.hoverFormatter = { val, _, ago in
            let time = ago == 0 ? L10n.tr("spark.ago_now") : L10n.fmt("spark.ago_sec", ago)
            return "\(Int((val * 100).rounded()))% · \(time)"
        }
        spark.translatesAutoresizingMaskIntoConstraints = false
        spark.heightAnchor.constraint(equalToConstant: 30).isActive = true
        cpuSparkline = spark

        let cores = CoreBarsView()
        cores.translatesAutoresizingMaskIntoConstraints = false
        cores.heightAnchor.constraint(equalToConstant: 12).isActive = true
        coreBarsView = cores

        let div = HairlineView()
        gpuDivider = div

        let gpuBadge = makeCardTitle(L10n.tr("card.gpu"), symbol: "square.stack.3d.up")
        let gPct = makeMonoValueLabel("--%", size: 11.0, weight: .semibold)
        gpuPercentLabel = gPct
        let gTemp = makeMonoValueLabel("", size: isCJK ? 9.0 : 9.5, weight: .medium, color: .secondaryLabelColor)
        gTemp.isHidden = true
        gpuTempLabel = gTemp
        let gMem = makeMutedLabel("", size: isCJK ? 9.0 : 9.5)
        gpuMemLabel = gMem
        let gSpark = SparklineView(primaryColor: .systemTeal, fixedMax: 1.0, capacity: 60, showGridline: false)
        gSpark.hoverFormatter = { val, _, ago in
            let time = ago == 0 ? L10n.tr("spark.ago_now") : L10n.fmt("spark.ago_sec", ago)
            return "\(Int((val * 100).rounded()))% · \(time)"
        }
        gSpark.translatesAutoresizingMaskIntoConstraints = false
        gSpark.widthAnchor.constraint(equalToConstant: 96).isActive = true
        gSpark.heightAnchor.constraint(equalToConstant: 18).isActive = true
        gpuSparkline = gSpark

        let gpuRow = makeRow([gpuBadge, gPct, gTemp, gMem, makeSpacer(), gSpark], spacing: 4)
        gpuSectionView = gpuRow

        let inner = NSStackView(views: [cpuTop, spark, cores, div, gpuRow])
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 4.5
        inner.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(inner)
        pinCardInner(inner, in: card)
        return card
    }

    private func buildMemoryCard() -> NSView {
        let card = DashboardCardView()

        let title = makeCardTitle(L10n.tr("card.memory"), symbol: "memorychip")
        let pill = PillBadgeView()
        pill.configure(text: L10n.tr("mem.pressure.normal"), tint: .systemGreen)
        memPressureBadge = pill

        let summary = makeMonoValueLabel("-- / -- GB", size: 10.5, weight: .semibold)
        memSummaryLabel = summary
        let topRow = makeRow([title, pill, makeSpacer(), summary], spacing: 5)

        let segBar = MemorySegmentedBarView()
        segBar.translatesAutoresizingMaskIntoConstraints = false
        segBar.heightAnchor.constraint(equalToConstant: 6).isActive = true
        memBarView = segBar

        let breakdown = makeMutedLabel(L10n.fmt("mem.breakdown", "--", "--", "--"), size: isCJK ? 8.8 : 9.2)
        breakdown.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        memBreakdownLabel = breakdown
        let swap = makeMonoValueLabel(L10n.fmt("mem.swap", "0M"), size: isCJK ? 8.8 : 9.2, weight: .medium, color: .secondaryLabelColor)
        swap.setContentCompressionResistancePriority(.required, for: .horizontal)
        memSwapLabel = swap
        let detailRow = makeRow([breakdown, makeSpacer(), swap], spacing: 8)

        let spark = SparklineView(primaryColor: .systemPurple, secondaryColor: .systemGreen, fixedMax: 1.0, capacity: 60, showGridline: false)
        spark.hoverFormatter = { val, pressureVal, ago in
            let time = ago == 0 ? L10n.tr("spark.ago_now") : L10n.fmt("spark.ago_sec", ago)
            let usedPct = Int((val * 100).rounded())
            if let pressureVal {
                let pressPct = Int((pressureVal * 100).rounded())
                return L10n.fmt("mem.spark.hover_pressure", usedPct, pressPct, time)
            }
            return "\(usedPct)% · \(time)"
        }
        spark.translatesAutoresizingMaskIntoConstraints = false
        spark.heightAnchor.constraint(equalToConstant: 20).isActive = true
        memSparkline = spark

        let inner = NSStackView(views: [topRow, segBar, detailRow, spark])
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 4
        inner.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(inner)
        pinCardInner(inner, in: card)
        return card
    }

    private func buildNetworkDiskCard() -> NSView {
        let card = DashboardCardView()

        let title = makeCardTitle(L10n.tr("card.network"), symbol: "network")
        let iface = makeMutedLabel(L10n.fmt("net.primary_badge", "en0"), size: isCJK ? 9.0 : 9.5)
        netInterfaceBadge = iface

        let ipBtn = NSButton(title: "", target: self, action: #selector(copyIPAddress))
        ipBtn.isBordered = false
        ipBtn.font = .monospacedDigitSystemFont(ofSize: 9.5, weight: .medium)
        ipBtn.contentTintColor = .controlAccentColor
        ipBtn.translatesAutoresizingMaskIntoConstraints = false
        ipBtn.toolTip = L10n.tr("net.ip_tooltip")
        ipBtn.isHidden = true
        netIPButton = ipBtn

        let topRow = makeRow([title, iface, makeSpacer(), ipBtn], spacing: 5)

        let down = makeMonoValueLabel("↓ 0 B/s", size: 10.5, weight: .semibold, color: .systemBlue)
        netDownLabel = down
        let up = makeMonoValueLabel("↑ 0 B/s", size: 10.5, weight: .semibold, color: .systemTeal)
        netUpLabel = up
        let total = makeMutedLabel("↓0 B ↑0 B", size: isCJK ? 9.0 : 9.5)
        netTotalLabel = total
        let speedRow = makeRow([down, up, makeSpacer(), total], spacing: 8)

        let spark = SparklineView(
            primaryColor: .systemBlue,
            secondaryColor: .systemTeal,
            fixedMax: nil,
            minAutoScale: 102_400,
            capacity: 60
        )
        spark.hoverFormatter = { [weak self] down, up, ago in
            let unit = self?.preferences.settings.speedUnit ?? .bytes
            let d = MetricsFormatter.formatCompactSpeed(down, unit: unit)
            let u = MetricsFormatter.formatCompactSpeed(up ?? 0, unit: unit)
            let time = ago == 0 ? L10n.tr("spark.ago_now") : L10n.fmt("spark.ago_sec", ago)
            return "↓\(d) ↑\(u) · \(time)"
        }
        spark.translatesAutoresizingMaskIntoConstraints = false
        spark.heightAnchor.constraint(equalToConstant: 26).isActive = true
        netSparkline = spark

        let div = HairlineView()
        let diskBadge = makeCardTitle(L10n.tr("card.disk"), symbol: "internaldrive")
        let dTemp = makeMonoValueLabel("", size: isCJK ? 9.0 : 9.5, weight: .medium, color: .secondaryLabelColor)
        dTemp.isHidden = true
        diskTempLabel = dTemp
        let diskDetail = makeMonoValueLabel(L10n.fmt("disk.rw", "0 B", "0 B"), size: isCJK ? 9.5 : 10.0, weight: .medium, color: .labelColor)
        diskDetailLabel = diskDetail
        let diskTotal = makeMutedLabel("0 B / 0 B", size: isCJK ? 9.0 : 9.5)
        diskTotalLabel = diskTotal
        let diskRow = makeRow([diskBadge, dTemp, diskDetail, makeSpacer(), diskTotal], spacing: 5)

        let inner = NSStackView(views: [topRow, speedRow, spark, div, diskRow])
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 4
        inner.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(inner)
        pinCardInner(inner, in: card)
        return card
    }

    private func buildBatteryCard() -> NSView {
        let card = DashboardCardView()

        let icon = NSImageView()
        icon.image = sfSymbol("battery.75percent", size: 13)
        icon.contentTintColor = .labelColor
        icon.translatesAutoresizingMaskIntoConstraints = false
        batteryIconView = icon

        let title = makeMonoValueLabel("--%", size: isCJK ? 10.5 : 11.0, weight: .semibold)
        batteryTitleLabel = title
        let watts = makeMonoValueLabel("--W", size: isCJK ? 10.2 : 11.0, weight: .semibold)
        batteryWattsLabel = watts
        let topRow = makeRow([icon, title, makeSpacer(), watts], spacing: 5)

        let detail = makeMutedLabel(L10n.tr("bat.loading"), size: isCJK ? 9.0 : 9.5)
        batteryDetailLabel = detail

        let inner = NSStackView(views: [topRow, detail])
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 3
        inner.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(inner)
        pinCardInner(inner, in: card)
        return card
    }

    private func buildTopProcessesCard() -> NSView {
        let card = DashboardCardView()

        let title = makeCardTitle(L10n.tr("card.processes"), symbol: "list.number")
        let age = makeMutedLabel("", size: isCJK ? 9.0 : 9.5)
        topAgeLabel = age

        let refreshBtn = makeIconButton(symbol: "arrow.clockwise", tooltip: L10n.tr("proc.refresh_tooltip"), action: #selector(refreshRankingAction))
        let amBtn = makeIconButton(symbol: "gauge.with.needle", tooltip: L10n.tr("proc.am_tooltip"), action: #selector(openActivityMonitorAction))
        let topRow = makeRow([title, age, makeSpacer(), refreshBtn, amBtn], spacing: 6)

        let status = makeMutedLabel(L10n.tr("proc.loading"), size: isCJK ? 9.5 : 10.0)
        status.isHidden = true
        topStatusLabel = status

        let cpuHeader = makeMutedLabel(L10n.tr("proc.top_cpu"), size: isCJK ? 9.0 : 9.5)
        let memHeader = makeMutedLabel(L10n.tr("proc.top_mem"), size: isCJK ? 9.0 : 9.5)
        topCPURows = (0..<3).map { _ in
            let row = ClickableProcessRow()
            row.onClick = { [weak self] name in self?.onActivateProcess?(name) }
            return row
        }
        topMemRows = (0..<3).map { _ in
            let row = ClickableProcessRow()
            row.onClick = { [weak self] name in self?.onActivateProcess?(name) }
            return row
        }

        let leftCol = NSStackView(views: [cpuHeader] + topCPURows)
        leftCol.orientation = .vertical
        leftCol.alignment = .leading
        leftCol.spacing = 1
        leftCol.translatesAutoresizingMaskIntoConstraints = false

        let rightCol = NSStackView(views: [memHeader] + topMemRows)
        rightCol.orientation = .vertical
        rightCol.alignment = .leading
        rightCol.spacing = 1
        rightCol.translatesAutoresizingMaskIntoConstraints = false

        for row in topCPURows {
            row.widthAnchor.constraint(equalTo: leftCol.widthAnchor).isActive = true
        }
        for row in topMemRows {
            row.widthAnchor.constraint(equalTo: rightCol.widthAnchor).isActive = true
        }

        let colDiv = HairlineView(axis: .vertical)
        colDiv.heightAnchor.constraint(equalToConstant: 66).isActive = true

        let cols = NSStackView(views: [leftCol, colDiv, rightCol])
        cols.orientation = .horizontal
        cols.alignment = .top
        cols.spacing = 6
        cols.translatesAutoresizingMaskIntoConstraints = false
        leftCol.widthAnchor.constraint(equalTo: rightCol.widthAnchor).isActive = true
        topColumnsStack = cols

        let inner = NSStackView(views: [topRow, status, cols])
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 4
        inner.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(inner)
        pinCardInner(inner, in: card)
        return card
    }

    private func buildSettingsView() -> NSScrollView {
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let doc = FlippedView(frame: NSRect(x: 0, y: 0, width: Self.popoverWidth, height: 640))
        doc.translatesAutoresizingMaskIntoConstraints = false

        // Card 1: Menu Bar Modules (2-column native NSSwitch grid)
        let modulesCard = DashboardCardView()
        let modTitle = makeCardTitle(L10n.tr("settings.modules"), symbol: "slider.horizontal.3")
        let restoreBtn = NSButton(title: L10n.tr("common.reset"), target: self, action: #selector(restoreDefaultsAction))
        restoreBtn.isBordered = false
        restoreBtn.font = .systemFont(ofSize: isCJK ? 9.5 : 10.0, weight: .medium)
        restoreBtn.contentTintColor = .controlAccentColor
        restoreDefaultsButton = restoreBtn
        let modHeader = makeRow([modTitle, makeSpacer(), restoreBtn], spacing: 4)

        let pairs: [(String, String, String?, String?)] = [
            (L10n.tr("settings.mod.network"), "network", L10n.tr("settings.mod.disk"), "disk"),
            (L10n.tr("settings.mod.cpu"), "cpu", L10n.tr("settings.mod.cpu_temp"), "cpuTemp"),
            (L10n.tr("settings.mod.gpu"), "gpu", L10n.tr("settings.mod.gpu_temp"), "gpuTemp"),
            (L10n.tr("settings.mod.memory"), "memory", L10n.tr("settings.mod.memory_pressure"), "memoryPressure"),
            (L10n.tr("settings.mod.battery"), "battery", L10n.tr("settings.mod.battery_temp"), "batteryTemp"),
            (L10n.tr("settings.mod.ssd_temp"), "ssdTemp", nil, nil)
        ]
        var modRows: [NSView] = [modHeader]
        for (t1, k1, t2, k2) in pairs {
            let s1 = makeSwitchRow(t1, key: k1)
            let s2: NSView
            let midSep: NSView
            if let t2, let k2 {
                s2 = makeSwitchRow(t2, key: k2)
                let sep = HairlineView(axis: .vertical)
                sep.heightAnchor.constraint(equalToConstant: 14).isActive = true
                midSep = sep
            } else {
                let placeholder = NSView()
                placeholder.translatesAutoresizingMaskIntoConstraints = false
                s2 = placeholder
                let spacer = NSView()
                spacer.translatesAutoresizingMaskIntoConstraints = false
                spacer.widthAnchor.constraint(equalToConstant: 0.75).isActive = true
                spacer.heightAnchor.constraint(equalToConstant: 14).isActive = true
                midSep = spacer
            }
            let r = NSStackView(views: [s1, midSep, s2])
            r.orientation = .horizontal
            r.alignment = .centerY
            r.spacing = 8
            r.translatesAutoresizingMaskIntoConstraints = false
            s1.widthAnchor.constraint(equalTo: s2.widthAnchor).isActive = true
            modRows.append(r)
        }
        let modInner = makeCardStack(modRows, spacing: 5.5)
        modulesCard.addSubview(modInner)
        pinCardInner(modInner, in: modulesCard)

        // Card 2: Layout & Style
        let styleCard = DashboardCardView()
        let controlFont = NSFont.systemFont(ofSize: isCJK ? 9.5 : 10.0, weight: .regular)
        let layoutSeg = NSSegmentedControl(
            labels: BarLayoutMode.allCases.map(\.shortTitle),
            trackingMode: .selectOne,
            target: self,
            action: #selector(layoutChanged(_:))
        )
        layoutSeg.controlSize = .small
        layoutSeg.font = controlFont
        layoutSegment = layoutSeg

        let memPop = NSPopUpButton()
        memPop.controlSize = .small
        memPop.font = controlFont
        for style in MemoryStyle.allCases { memPop.addItem(withTitle: style.title) }
        memPop.target = self
        memPop.action = #selector(memoryStyleChanged(_:))
        memoryStylePopUp = memPop

        let batPop = NSPopUpButton()
        batPop.controlSize = .small
        batPop.font = controlFont
        for style in BatteryStyle.allCases { batPop.addItem(withTitle: style.title) }
        batPop.target = self
        batPop.action = #selector(batteryStyleChanged(_:))
        batteryStylePopUp = batPop

        let appSeg = NSSegmentedControl(
            labels: AppearanceStyle.allCases.map(\.shortTitle),
            trackingMode: .selectOne,
            target: self,
            action: #selector(appearanceChanged(_:))
        )
        appSeg.controlSize = .small
        appSeg.font = controlFont
        appearanceSegment = appSeg

        let styleInner = makeCardStack([
            makeCardTitle(L10n.tr("settings.layout_style"), symbol: "rectangle.grid.1x2"),
            makeLabeledRow(L10n.tr("settings.row.layout"), layoutSeg),
            makeLabeledRow(L10n.tr("settings.row.mem_style"), memPop),
            makeLabeledRow(L10n.tr("settings.row.bat_style"), batPop),
            makeLabeledRow(L10n.tr("settings.row.appearance"), appSeg)
        ], spacing: 6)
        styleCard.addSubview(styleInner)
        pinCardInner(styleInner, in: styleCard)

        // Card 3: Sampling & Units
        let collectCard = DashboardCardView()
        let scopeSeg = NSSegmentedControl(
            labels: NetworkScope.allCases.map(\.shortTitle),
            trackingMode: .selectOne,
            target: self,
            action: #selector(networkScopeChanged(_:))
        )
        scopeSeg.controlSize = .small
        scopeSeg.font = controlFont
        networkScopeSegment = scopeSeg

        let speedSeg = NSSegmentedControl(
            labels: SpeedUnit.allCases.map(\.shortTitle),
            trackingMode: .selectOne,
            target: self,
            action: #selector(speedUnitChanged(_:))
        )
        speedSeg.controlSize = .small
        speedSeg.font = controlFont
        speedUnitSegment = speedSeg

        let tempSeg = NSSegmentedControl(
            labels: ["°C", "°F"],
            trackingMode: .selectOne,
            target: self,
            action: #selector(tempUnitChanged(_:))
        )
        tempSeg.controlSize = .small
        tempSeg.font = controlFont
        tempUnitSegment = tempSeg

        let refSeg = NSSegmentedControl(
            labels: PreferencesStore.refreshIntervalOptions.map { L10n.fmt("settings.refresh_sec", $0) },
            trackingMode: .selectOne,
            target: self,
            action: #selector(refreshIntervalChanged(_:))
        )
        refSeg.controlSize = .small
        refSeg.font = controlFont
        refreshSegment = refSeg

        let collectInner = makeCardStack([
            makeCardTitle(L10n.tr("settings.sampling_units"), symbol: "gauge.with.dots.needle.67percent"),
            makeLabeledRow(L10n.tr("settings.row.net_scope"), scopeSeg),
            makeLabeledRow(L10n.tr("settings.row.speed_unit"), speedSeg),
            makeLabeledRow(L10n.tr("settings.row.temp_unit"), tempSeg),
            makeLabeledRow(L10n.tr("settings.row.refresh"), refSeg)
        ], spacing: 6)
        collectCard.addSubview(collectInner)
        pinCardInner(collectInner, in: collectCard)

        // Card 4: Icon Collapsing
        let collapseCard = DashboardCardView()
        let enableSw = makeMiniSwitch(action: #selector(toggleCollapseFeatureAction))
        collapseEnableSwitch = enableSw
        let enableRow = makeLabeledRow(L10n.tr("settings.collapse.enable"), enableSw)

        let hoverSw = makeMiniSwitch(action: #selector(toggleHoverAction))
        hoverExpandSwitch = hoverSw
        let hoverRow = makeCustomSwitchRow(L10n.tr("settings.collapse.hover"), hoverSw)

        let hkSw = makeMiniSwitch(action: #selector(toggleHotkeyAction))
        hotkeySwitch = hkSw
        let hkRow = makeCustomSwitchRow(L10n.tr("settings.collapse.hotkey"), hkSw)

        let colMidSep = HairlineView(axis: .vertical)
        colMidSep.heightAnchor.constraint(equalToConstant: 14).isActive = true
        let subToggles = NSStackView(views: [hoverRow, colMidSep, hkRow])
        subToggles.orientation = .horizontal
        subToggles.alignment = .centerY
        subToggles.spacing = 8
        subToggles.translatesAutoresizingMaskIntoConstraints = false
        hoverRow.widthAnchor.constraint(equalTo: hkRow.widthAnchor).isActive = true

        let iconSeg = NSSegmentedControl(
            labels: ["‹ / ›", "••• / ›"],
            trackingMode: .selectOne,
            target: self,
            action: #selector(collapseIconChanged(_:))
        )
        iconSeg.controlSize = .small
        iconSeg.font = controlFont
        collapseIconSegment = iconSeg

        let delayPop = NSPopUpButton()
        delayPop.controlSize = .small
        delayPop.font = controlFont
        for sec in PreferencesStore.autoCollapseOptions {
            delayPop.addItem(withTitle: PreferencesStore.autoCollapseTitle(for: sec))
        }
        delayPop.target = self
        delayPop.action = #selector(autoCollapseDelayChanged(_:))
        autoCollapsePopUp = delayPop

        let resetBtn = makeSmallButton(L10n.tr("settings.btn.reset_pos"), action: #selector(resetPositionsAction))
        let helpBtn = makeSmallButton(L10n.tr("settings.btn.help"), action: #selector(showHelpAction))
        let sysBtn = makeSmallButton(L10n.tr("settings.btn.sys_bar"), action: #selector(openSysMenuBarAction))
        let btnRow = NSStackView(views: [resetBtn, helpBtn, sysBtn])
        btnRow.distribution = .fillEqually
        btnRow.spacing = 6
        btnRow.translatesAutoresizingMaskIntoConstraints = false

        let collapseInner = makeCardStack([
            makeCardTitle(L10n.tr("settings.collapse"), symbol: "menubar.rectangle"),
            enableRow,
            subToggles,
            makeLabeledRow(L10n.tr("settings.row.icon_style"), iconSeg),
            makeLabeledRow(L10n.tr("settings.row.auto_collapse"), delayPop),
            btnRow
        ], spacing: 6)
        collapseCard.addSubview(collapseInner)
        pinCardInner(collapseInner, in: collapseCard)

        // Card 5: General (Language + Launch at Login + Version)
        let generalCard = DashboardCardView()
        let langPop = NSPopUpButton()
        langPop.controlSize = .small
        langPop.font = controlFont
        for lang in AppLanguage.allCases {
            langPop.addItem(withTitle: lang.menuTitle)
        }
        langPop.target = self
        langPop.action = #selector(languageChanged(_:))
        languagePopUp = langPop

        let lSw = makeMiniSwitch(action: #selector(toggleLaunchAtLoginAction))
        loginSwitch = lSw

        let verLabel = makeMutedLabel("MenuBarPulse v\(L10n.appVersionString)", size: 9.5)
        verLabel.alignment = .center

        let generalInner = makeCardStack([
            makeCardTitle(L10n.tr("settings.general"), symbol: "gearshape"),
            makeLabeledRow(L10n.tr("settings.row.language"), langPop),
            makeLabeledRow(L10n.tr("settings.launch_at_login"), lSw)
        ], spacing: 6)
        generalCard.addSubview(generalInner)
        pinCardInner(generalInner, in: generalCard)

        let stack = NSStackView(views: [modulesCard, styleCard, collectCard, collapseCard, generalCard, verLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false

        doc.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: doc.topAnchor, constant: 8),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -10),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -10)
        ])
        for arranged in stack.arrangedSubviews {
            arranged.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        scroll.documentView = doc
        doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor).isActive = true
        return scroll
    }

    private func buildFooterView() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false

        let fp = makeMutedLabel("", size: isCJK ? 9.0 : 9.5)
        footerFootprintLabel = fp

        let colBtn = makeSmallButton(L10n.tr("footer.collapse_icons"), action: #selector(toggleCollapseAction))
        footerCollapseButton = colBtn

        let quitBtn = makeSmallButton(L10n.tr("common.quit"), action: #selector(quitAction))

        let row = makeRow([fp, makeSpacer(), colBtn, quitBtn], spacing: 6)
        view.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            row.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        return view
    }

    // MARK: - Tabs & Actions

    private func switchTab(_ index: Int) {
        currentTab = index
        tabSegment?.selectedSegment = index
        if index == 1 {
            ensureSettingsLoaded()
        } else {
            ensureOverviewLoaded()
        }
        overviewContainer?.isHidden = (index != 0)
        settingsContainer?.isHidden = (index != 1)
        if index == 1 {
            cancelPendingRanking()
            syncSettingsUI()
        }
    }

    @objc private func tabChanged(_ sender: NSSegmentedControl) {
        guard sender.selectedSegment != currentTab else { return }
        switchTab(sender.selectedSegment)
        if currentTab == 0 {
            if let snapshot = snapshotProvider?(), let history = historyProvider?() {
                update(snapshot: snapshot, history: history, isCollapsed: isCollapsedProvider?() ?? false)
            }
            triggerRankingIfNeeded(deferred: true)
        }
        onTabChanged?()
    }

    @objc private func copyIPAddress() {
        guard let ip = cachedIPAddress else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ip, forType: .string)
        showingCopiedIP = true
        netIPButton?.title = L10n.fmt("net.copied", ip)
        ipResetWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.showingCopiedIP = false
            self.netIPButton?.title = self.cachedIPAddress ?? ""
        }
        ipResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    @objc private func refreshRankingAction() {
        refreshTopProcessesNow()
    }

    @objc private func openActivityMonitorAction() {
        close()
        onOpenActivityMonitor?()
    }

    @objc private func toggleCollapseAction() {
        onToggleCollapse?()
    }

    @objc private func quitAction() {
        onQuit?()
    }

    @objc private func toggleMonitorSwitch(_ sender: NSSwitch) {
        guard let key = sender.identifier?.rawValue else { return }
        let enabled = sender.state == .on
        switch key {
        case "network": preferences.settings.showNetwork = enabled
        case "disk": preferences.settings.showDiskIO = enabled
        case "cpu": preferences.settings.showCPU = enabled
        case "cpuTemp": preferences.settings.showCPUTemp = enabled
        case "gpu": preferences.settings.showGPU = enabled
        case "gpuTemp": preferences.settings.showGPUTemp = enabled
        case "ssdTemp": preferences.settings.showSSDTemp = enabled
        case "memory": preferences.settings.showMemory = enabled
        case "memoryPressure": preferences.settings.showMemoryPressure = enabled
        case "battery": preferences.settings.showBattery = enabled
        case "batteryTemp": preferences.settings.showBatteryTemp = enabled
        default: return
        }
        preferences.settings.ensureMenuAccess(hasBattery: preferences.hasBattery)
        preferences.save()
        syncSettingsUI()
        onRequestSettingsUpdate?(true)
    }

    @objc private func restoreDefaultsAction() {
        preferences.settings.restoreDefaultMonitors()
        preferences.save()
        syncSettingsUI()
        onRequestSettingsUpdate?(true)
    }

    @objc private func layoutChanged(_ sender: NSSegmentedControl) {
        let modes = BarLayoutMode.allCases
        guard modes.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.barLayoutMode = modes[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func memoryStyleChanged(_ sender: NSPopUpButton) {
        let styles = MemoryStyle.allCases
        guard styles.indices.contains(sender.indexOfSelectedItem) else { return }
        preferences.settings.memoryStyle = styles[sender.indexOfSelectedItem]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func batteryStyleChanged(_ sender: NSPopUpButton) {
        let styles = BatteryStyle.allCases
        guard styles.indices.contains(sender.indexOfSelectedItem) else { return }
        preferences.settings.batteryStyle = styles[sender.indexOfSelectedItem]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func appearanceChanged(_ sender: NSSegmentedControl) {
        let styles = AppearanceStyle.allCases
        guard styles.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.appearanceStyle = styles[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func networkScopeChanged(_ sender: NSSegmentedControl) {
        let scopes = NetworkScope.allCases
        guard scopes.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.networkScope = scopes[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(true)
    }

    @objc private func speedUnitChanged(_ sender: NSSegmentedControl) {
        let units = SpeedUnit.allCases
        guard units.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.speedUnit = units[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func tempUnitChanged(_ sender: NSSegmentedControl) {
        let units = TemperatureUnit.allCases
        guard units.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.tempUnit = units[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func refreshIntervalChanged(_ sender: NSSegmentedControl) {
        let opts = PreferencesStore.refreshIntervalOptions
        guard opts.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.refreshInterval = opts[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(true)
    }

    @objc private func toggleCollapseFeatureAction(_ sender: NSSwitch) {
        let next = sender.state == .on
        preferences.settings.collapseEnabled = next
        if !next && !preferences.hasVisibleMonitors {
            preferences.settings.restoreDefaultMonitors()
        }
        preferences.save()
        syncSettingsUI()
        onRequestSettingsUpdate?(true)
    }

    @objc private func toggleHoverAction(_ sender: NSSwitch) {
        preferences.settings.hoverToExpand = (sender.state == .on)
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func toggleHotkeyAction(_ sender: NSSwitch) {
        preferences.settings.hotkeyEnabled = (sender.state == .on)
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func collapseIconChanged(_ sender: NSSegmentedControl) {
        let styles = CollapseIconStyle.allCases
        guard styles.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.collapseIconStyle = styles[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func autoCollapseDelayChanged(_ sender: NSPopUpButton) {
        let opts = PreferencesStore.autoCollapseOptions
        guard opts.indices.contains(sender.indexOfSelectedItem) else { return }
        preferences.settings.autoCollapseDelay = opts[sender.indexOfSelectedItem]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc private func languageChanged(_ sender: NSPopUpButton) {
        let langs = AppLanguage.allCases
        guard langs.indices.contains(sender.indexOfSelectedItem) else { return }
        let chosen = langs[sender.indexOfSelectedItem]
        guard preferences.settings.language != chosen else { return }
        preferences.settings.language = chosen
        preferences.save()
        L10n.setLanguage(chosen)
        onLanguageChanged?()
    }

    @objc private func resetPositionsAction() {
        close()
        onResetPositions?()
    }

    @objc private func showHelpAction() {
        onShowCollapseHelp?()
    }

    @objc private func openSysMenuBarAction() {
        onOpenSystemMenuBarSettings?()
    }

    @objc private func toggleLaunchAtLoginAction(_ sender: NSSwitch) {
        let targetState = (sender.state == .on)
        if let error = preferences.setLaunchAtLogin(targetState) {
            sender.state = preferences.launchAtLogin ? .on : .off
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = L10n.tr("alert.login.title")
            alert.informativeText = L10n.fmt("alert.login.body", error.localizedDescription)
            alert.addButton(withTitle: L10n.tr("common.ok"))
            alert.runModal()
        }
    }

    // MARK: - Layout Helpers

    private var isCJK: Bool { L10n.isCJKActive }

    private func makeCardTitle(_ text: String, symbol: String) -> NSView {
        let icon = NSImageView()
        icon.image = sfSymbol(symbol, size: 10.5)
        icon.contentTintColor = .secondaryLabelColor
        icon.translatesAutoresizingMaskIntoConstraints = false
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: isCJK ? 9.5 : 10.0, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        let row = NSStackView(views: [icon, label])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 4
        row.translatesAutoresizingMaskIntoConstraints = false
        return row
    }

    private func makeMonoValueLabel(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .monospacedDigitSystemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private func setText(_ label: NSTextField?, _ text: String) {
        guard let label, label.stringValue != text else { return }
        label.stringValue = text
    }

    private func makeMutedLabel(_ text: String, size: CGFloat) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    private func makeSpacer() -> NSView {
        let v = NSView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.setContentHuggingPriority(.init(1), for: .horizontal)
        v.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        return v
    }

    private func makeRow(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = spacing
        row.translatesAutoresizingMaskIntoConstraints = false
        return row
    }

    private func makeCardStack(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    private func makeLabeledRow(_ title: String, _ control: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: isCJK ? 9.8 : 10.5, weight: .regular)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        control.translatesAutoresizingMaskIntoConstraints = false
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        return makeRow([label, makeSpacer(), control], spacing: 6)
    }

    private func makeMiniSwitch(action: Selector) -> NSSwitch {
        let sw = NSSwitch()
        sw.controlSize = .mini
        sw.target = self
        sw.action = action
        sw.translatesAutoresizingMaskIntoConstraints = false
        sw.setContentHuggingPriority(.required, for: .horizontal)
        sw.setContentCompressionResistancePriority(.required, for: .horizontal)
        return sw
    }

    private func makeSwitchRow(_ title: String, key: String) -> NSView {
        let sw = makeMiniSwitch(action: #selector(toggleMonitorSwitch(_:)))
        sw.identifier = NSUserInterfaceItemIdentifier(key)
        monitorSwitches[key] = sw
        return makeCustomSwitchRow(title, sw)
    }

    private func makeCustomSwitchRow(_ title: String, _ sw: NSSwitch) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: isCJK ? 9.8 : 10.5, weight: .regular)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return makeRow([label, makeSpacer(), sw], spacing: 4)
    }

    private func makeSmallButton(_ title: String, action: Selector) -> NSButton {
        let btn = NSButton(title: title, target: self, action: action)
        btn.controlSize = .small
        btn.bezelStyle = .rounded
        btn.font = .systemFont(ofSize: isCJK ? 9.5 : 10.0, weight: .regular)
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }

    private func makeIconButton(symbol: String, tooltip: String, action: Selector) -> NSButton {
        let btn = NSButton(image: sfSymbol(symbol, size: 11) ?? NSImage(), target: self, action: action)
        btn.contentTintColor = .secondaryLabelColor
        btn.isBordered = false
        btn.toolTip = tooltip
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }

    private func pinCardInner(_ inner: NSStackView, in card: NSView) {
        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: card.topAnchor, constant: 7),
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 9),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -9),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -7)
        ])
        for v in inner.arrangedSubviews {
            v.widthAnchor.constraint(equalTo: inner.widthAnchor).isActive = true
        }
    }

    private func sfSymbol(_ name: String, size: CGFloat) -> NSImage? {
        let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
        img?.isTemplate = true
        return img
    }

    #if DEBUG
    var isViewLoadedForTesting: Bool { rootView != nil }
    var isOverviewLoadedForTesting: Bool { overviewContainer != nil }
    var isPopoverLoadedForTesting: Bool { popover != nil }
    var isSettingsLoadedForTesting: Bool { settingsContainer != nil }

    func makeSnapshotView(
        tab: Int,
        snapshot: MetricsSnapshot,
        history: MetricsHistory,
        top: TopProcessesSnapshot,
        appearance: NSAppearance
    ) -> NSView {
        unloadViews()
        currentTab = tab
        ensureViewLoaded()
        switchTab(tab)
        syncSettingsUI()
        update(snapshot: snapshot, history: history, isCollapsed: false)
        setTopProcesses(top)
        footerFootprintLabel?.stringValue = L10n.fmt("footer.self_mem", 15.0)
        let view = rootView!
        view.appearance = appearance
        view.frame = NSRect(x: 0, y: 0, width: Self.popoverWidth, height: Self.popoverHeight)
        view.layoutSubtreeIfNeeded()
        return view
    }
    #endif
}
