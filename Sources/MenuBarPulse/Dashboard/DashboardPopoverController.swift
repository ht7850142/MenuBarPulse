import AppKit

/// Pure AppKit frosted-glass NSPopover dashboard (Overview with 60s curves + NSSwitch Settings).
@MainActor
final class DashboardPopoverController: NSObject, NSPopoverDelegate {
    static let popoverWidth: CGFloat = 324
    static let popoverHeight: CGFloat = 614

    let preferences: PreferencesStore
    var popover: NSPopover?
    var ranking = RankingCache()

    var rootView: NSVisualEffectView?
    var tabSegment: NSSegmentedControl?
    var subtitleLabel: NSTextField?
    var headerDividerView: NSView?
    var footerDividerView: NSView?
    var overviewContainer: NSView?
    var settingsContainer: NSScrollView?
    var currentTab: Int = 0

    // Overview controls
    var cpuPercentLabel: NSTextField?
    var cpuTempLabel: NSTextField?
    var cpuSplitLabel: NSTextField?
    var cpuSparkline: SparklineView?
    var coreBarsView: CoreBarsView?
    var cpuMetaRow: NSView?
    var cpuPeakMetaLabel: NSTextField?
    var cpuLoadLabel: NSTextField?

    var gpuDivider: NSView?
    var gpuSectionView: NSView?
    var gpuPercentLabel: NSTextField?
    var gpuTempLabel: NSTextField?
    var gpuSparkline: SparklineView?
    var gpuDetailRow: NSView?
    var gpuStageLabel: NSTextField?
    var gpuMemDetailLabel: NSTextField?

    var memPressureBadge: PillBadgeView?
    var memSummaryLabel: NSTextField?
    var memBarView: MemorySegmentedBarView?
    var memBreakdownLabel: NSTextField?
    var memSwapLabel: NSTextField?
    var memCacheRow: NSView?
    var memCacheLabel: NSTextField?
    var memFreeMarginLabel: NSTextField?
    var memSparkline: SparklineView?

    var netInterfaceBadge: NSTextField?
    var netIPButton: NSButton?
    var netDownLabel: NSTextField?
    var netUpLabel: NSTextField?
    var netTotalLabel: NSTextField?
    var netSparkline: SparklineView?
    var diskTempLabel: NSTextField?
    var diskDetailLabel: NSTextField?
    var diskTotalLabel: NSTextField?
    var diskSpaceRow: NSView?
    var diskSpaceLabel: NSTextField?
    var diskUsedPctLabel: NSTextField?

    var batteryIconView: NSImageView?
    var batteryTitleLabel: NSTextField?
    var batteryWattsLabel: NSTextField?
    var batteryDetailLabel: NSTextField?
    var batteryMetaRow: NSView?
    var batteryCapLabel: NSTextField?
    var uptimeLabel: NSTextField?

    var topAgeLabel: NSTextField?
    var topStatusLabel: NSTextField?
    var topCPURows: [ClickableProcessRow] = []
    var topMemRows: [ClickableProcessRow] = []
    var topColumnsStack: NSView?

    var footerFootprintLabel: NSTextField?
    var footerCollapseButton: NSButton?

    // Settings controls (native NSSwitch)
    var monitorSwitches: [MonitorModule: NSSwitch] = [:]
    var restoreDefaultsButton: NSButton?
    var layoutSegment: NSSegmentedControl?
    var antiHideSegment: NSSegmentedControl?
    var resetFloatButton: NSButton?
    var memoryStylePopUp: NSPopUpButton?
    var batteryStylePopUp: NSPopUpButton?
    var acPowerPopUp: NSPopUpButton?
    var cpuStylePopUp: NSPopUpButton?
    var gpuStylePopUp: NSPopUpButton?
    var netStyleSegment: NSSegmentedControl?
    var diskStyleSegment: NSSegmentedControl?
    var appearanceSegment: NSSegmentedControl?
    var networkScopeSegment: NSSegmentedControl?
    var speedUnitSegment: NSSegmentedControl?
    var tempUnitSegment: NSSegmentedControl?
    var refreshSegment: NSSegmentedControl?
    var collapseEnableSwitch: NSSwitch?
    var hoverExpandSwitch: NSSwitch?
    var hotkeySwitch: NSSwitch?
    var collapseIconSegment: NSSegmentedControl?
    var autoCollapsePopUp: NSPopUpButton?
    var languagePopUp: NSPopUpButton?
    var loginSwitch: NSSwitch?

    // Click-to-close debounce & idle teardown
    private weak var lastAnchorView: NSView?
    private var lastClosedUptime: TimeInterval = 0
    var ipResetWorkItem: DispatchWorkItem?
    private var idleUnloadWorkItem: DispatchWorkItem?
    private var pendingRanking: DispatchWorkItem?
    var cachedIPAddress: String?
    var showingCopiedIP = false
    lazy var chipName = SystemMetricsSampler.chipDisplayName()
    lazy var cachedTopologySummary = SystemMetricsSampler.cpuCoreTopologySummary()
    var lastBatteryIconName: String?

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
    var onResetFloatingPosition: (() -> Void)?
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
        toggle(from: button)
    }

    func toggle(from anchorView: NSView) {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if lastAnchorView === anchorView && (now - lastClosedUptime) < 0.25 {
            lastAnchorView = nil
            return
        }
        show(from: anchorView)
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
        cpuMetaRow = nil
        cpuPeakMetaLabel = nil
        cpuLoadLabel = nil

        gpuDivider = nil
        gpuSectionView = nil
        gpuPercentLabel = nil
        gpuTempLabel = nil
        gpuSparkline = nil
        gpuDetailRow = nil
        gpuStageLabel = nil
        gpuMemDetailLabel = nil

        memPressureBadge = nil
        memSummaryLabel = nil
        memBarView = nil
        memBreakdownLabel = nil
        memSwapLabel = nil
        memCacheRow = nil
        memCacheLabel = nil
        memFreeMarginLabel = nil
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
        diskSpaceRow = nil
        diskSpaceLabel = nil
        diskUsedPctLabel = nil

        batteryIconView = nil
        batteryTitleLabel = nil
        batteryWattsLabel = nil
        batteryDetailLabel = nil
        batteryMetaRow = nil
        batteryCapLabel = nil
        uptimeLabel = nil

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
        antiHideSegment = nil
        resetFloatButton = nil
        memoryStylePopUp = nil
        batteryStylePopUp = nil
        acPowerPopUp = nil
        cpuStylePopUp = nil
        gpuStylePopUp = nil
        netStyleSegment = nil
        diskStyleSegment = nil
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

    private func show(from anchorView: NSView) {
        idleUnloadWorkItem?.cancel()
        idleUnloadWorkItem = nil
        let popover = ensureViewLoaded()
        lastAnchorView = anchorView
        popover.contentSize = NSSize(width: Self.popoverWidth, height: Self.popoverHeight)
        syncSettingsUI()
        updateFooterFootprint()
        if let snapshot = snapshotProvider?(), let history = historyProvider?() {
            update(snapshot: snapshot, history: history, isCollapsed: isCollapsedProvider?() ?? false)
        }
        switchTab(currentTab)
        popover.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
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

    // MARK: - Ranking Coordination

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

    func cancelPendingRanking() {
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

    func updateFooterFootprint() {
        if let bytes = SystemMetricsSampler.selfPhysicalFootprintBytes() {
            footerFootprintLabel?.stringValue = L10n.fmt("footer.self_mem", Double(bytes) / 1_048_576.0)
        } else {
            footerFootprintLabel?.stringValue = ""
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

    // MARK: - Tabs & Footer Actions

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

    @objc func tabChanged(_ sender: NSSegmentedControl) {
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

    @objc func toggleCollapseAction() {
        onToggleCollapse?()
    }

    @objc func quitAction() {
        onQuit?()
    }

    // MARK: - Layout Helpers

    var isCJK: Bool { L10n.isCJKActive }

    func makeCardTitle(_ text: String, symbol: String) -> NSView {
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

    func makeMonoValueLabel(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .monospacedDigitSystemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    func setText(_ label: NSTextField?, _ text: String) {
        guard let label, label.stringValue != text else { return }
        label.stringValue = text
    }

    func makeMutedLabel(_ text: String, size: CGFloat) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    func makeSpacer() -> NSView {
        let v = NSView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.setContentHuggingPriority(.init(1), for: .horizontal)
        v.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        return v
    }

    func makeRow(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = spacing
        row.translatesAutoresizingMaskIntoConstraints = false
        return row
    }

    func makeCardStack(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    func makeLabeledRow(_ title: String, _ control: NSView) -> NSView {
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

    func makeMiniSwitch(action: Selector) -> NSSwitch {
        let sw = NSSwitch()
        sw.controlSize = .mini
        sw.target = self
        sw.action = action
        sw.translatesAutoresizingMaskIntoConstraints = false
        sw.setContentHuggingPriority(.required, for: .horizontal)
        sw.setContentCompressionResistancePriority(.required, for: .horizontal)
        return sw
    }

    func makeSwitchRow(_ module: MonitorModule) -> NSView {
        let meta = module.spec
        let sw = makeMiniSwitch(action: #selector(toggleMonitorSwitch(_:)))
        sw.identifier = NSUserInterfaceItemIdentifier(module.rawValue)
        monitorSwitches[module] = sw
        return makeCustomSwitchRow(L10n.tr(meta.titleKey), sw)
    }

    func makeCustomSwitchRow(_ title: String, _ sw: NSSwitch) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: isCJK ? 9.8 : 10.5, weight: .regular)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return makeRow([label, makeSpacer(), sw], spacing: 4)
    }

    func makeSmallButton(_ title: String, action: Selector) -> NSButton {
        let btn = NSButton(title: title, target: self, action: action)
        btn.controlSize = .small
        btn.bezelStyle = .rounded
        btn.font = .systemFont(ofSize: isCJK ? 9.5 : 10.0, weight: .regular)
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }

    func makeIconButton(symbol: String, tooltip: String, action: Selector) -> NSButton {
        let btn = NSButton(image: sfSymbol(symbol, size: 11) ?? NSImage(), target: self, action: action)
        btn.contentTintColor = .secondaryLabelColor
        btn.isBordered = false
        btn.toolTip = tooltip
        btn.translatesAutoresizingMaskIntoConstraints = false
        return btn
    }

    func pinCardInner(_ inner: NSStackView, in card: NSView) {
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

    func sfSymbol(_ name: String, size: CGFloat) -> NSImage? {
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
