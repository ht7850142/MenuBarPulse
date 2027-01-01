import AppKit

/// 仪表盘「设置」标签页：5×2 模块开关网格、排布/防隐藏、分模块自定义样式、采集/单位、折叠与通用配置
extension DashboardPopoverController {
    func syncSettingsUI() {
        guard rootView != nil else { return }
        let s = preferences.settings
        let hasBattery = preferences.hasBattery
        footerCollapseButton?.isHidden = !s.collapseEnabled
        guard settingsContainer != nil else { return }

        for module in MonitorModule.allCases {
            let meta = module.spec
            monitorSwitches[module]?.state = s[keyPath: meta.visibility] ? .on : .off
            monitorSwitches[module]?.isEnabled = !meta.requiresBattery || hasBattery
        }
        restoreDefaultsButton?.isHidden = s.usesDefaultMonitors

        if let idx = BarLayoutMode.allCases.firstIndex(of: s.barLayoutMode) {
            layoutSegment?.selectedSegment = idx
        }
        layoutSegment?.isEnabled = s.antiHideMode != .alwaysFloat
        if let idx = AntiHideMode.allCases.firstIndex(of: s.antiHideMode) {
            antiHideSegment?.selectedSegment = idx
        }
        resetFloatButton?.isHidden = s.antiHideMode == .off
        if let idx = AppearanceStyle.allCases.firstIndex(of: s.appearanceStyle) {
            appearanceSegment?.selectedSegment = idx
        }

        if let idx = BatteryStyle.allCases.firstIndex(of: s.batteryStyle) {
            batteryStylePopUp?.selectItem(at: idx)
        }
        batteryStylePopUp?.isEnabled = s.showBattery && hasBattery
        if let idx = ACPowerDisplay.allCases.firstIndex(of: s.acPowerDisplay) {
            acPowerPopUp?.selectItem(at: idx)
        }
        acPowerPopUp?.isEnabled = s.showBattery && hasBattery && s.batteryStyle != .iconAndPercent
        if let idx = MemoryStyle.allCases.firstIndex(of: s.memoryStyle) {
            memoryStylePopUp?.selectItem(at: idx)
        }
        memoryStylePopUp?.isEnabled = s.showMemory
        if let idx = CPUStyle.allCases.firstIndex(of: s.cpuStyle) {
            cpuStylePopUp?.selectItem(at: idx)
        }
        cpuStylePopUp?.isEnabled = s.showCPU
        if let idx = GPUStyle.allCases.firstIndex(of: s.gpuStyle) {
            gpuStylePopUp?.selectItem(at: idx)
        }
        gpuStylePopUp?.isEnabled = s.showGPU
        if let idx = NetworkStyle.allCases.firstIndex(of: s.networkStyle) {
            netStyleSegment?.selectedSegment = idx
        }
        netStyleSegment?.isEnabled = s.showNetwork
        if let idx = DiskStyle.allCases.firstIndex(of: s.diskStyle) {
            diskStyleSegment?.selectedSegment = idx
        }
        diskStyleSegment?.isEnabled = s.showDiskIO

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
        tempUnitSegment?.isEnabled = s.hasAnyTempVisible && (s.showCPUTemp || s.showGPUTemp || s.showSSDTemp || hasBattery)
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

    func buildSettingsView() -> NSScrollView {
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let doc = FlippedView(frame: NSRect(x: 0, y: 0, width: Self.popoverWidth, height: 760))
        doc.translatesAutoresizingMaskIntoConstraints = false

        let controlFont = NSFont.systemFont(ofSize: isCJK ? 9.5 : 10.0, weight: .regular)

        // Card 1: Menu Bar Modules (data-driven 5×2 native NSSwitch grid)
        let modulesCard = DashboardCardView()
        let modTitle = makeCardTitle(L10n.tr("settings.modules"), symbol: "slider.horizontal.3")
        let restoreBtn = NSButton(title: L10n.tr("common.reset"), target: self, action: #selector(restoreDefaultsAction))
        restoreBtn.isBordered = false
        restoreBtn.font = .systemFont(ofSize: isCJK ? 9.5 : 10.0, weight: .medium)
        restoreBtn.contentTintColor = .controlAccentColor
        restoreDefaultsButton = restoreBtn
        let modHeader = makeRow([modTitle, makeSpacer(), restoreBtn], spacing: 4)

        let pairs: [(MonitorModule, MonitorModule)] = [
            (.network, .disk),
            (.cpu, .cpuTemp),
            (.gpu, .gpuTemp),
            (.memory, .ssdTemp),
            (.battery, .batteryTemp)
        ]
        var modRows: [NSView] = [modHeader]
        for (m1, m2) in pairs {
            let s1 = makeSwitchRow(m1)
            let s2 = makeSwitchRow(m2)
            let midSep = HairlineView(axis: .vertical)
            midSep.heightAnchor.constraint(equalToConstant: 14).isActive = true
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

        // Card 2: Layout & Anti-Hide
        let layoutCard = DashboardCardView()
        let layoutSeg = NSSegmentedControl(
            labels: BarLayoutMode.allCases.map(\.shortTitle),
            trackingMode: .selectOne,
            target: self,
            action: #selector(layoutChanged(_:))
        )
        layoutSeg.controlSize = .small
        layoutSeg.font = controlFont
        layoutSegment = layoutSeg

        let antiHideSeg = NSSegmentedControl(
            labels: AntiHideMode.allCases.map(\.shortTitle),
            trackingMode: .selectOne,
            target: self,
            action: #selector(antiHideChanged(_:))
        )
        antiHideSeg.controlSize = .small
        antiHideSeg.font = controlFont
        antiHideSeg.toolTip = L10n.tr("settings.antihide.tooltip")
        antiHideSegment = antiHideSeg

        let resetFloatBtn = NSButton(
            title: L10n.tr("settings.btn.reset_float"),
            target: self,
            action: #selector(resetFloatingPositionAction)
        )
        resetFloatBtn.isBordered = false
        resetFloatBtn.font = .systemFont(ofSize: isCJK ? 9.5 : 10.0, weight: .medium)
        resetFloatBtn.contentTintColor = .controlAccentColor
        resetFloatButton = resetFloatBtn
        let layoutHeader = makeRow([
            makeCardTitle(L10n.tr("settings.layout_style"), symbol: "rectangle.grid.1x2"),
            makeSpacer(),
            resetFloatBtn
        ], spacing: 4)

        let appSeg = NSSegmentedControl(
            labels: AppearanceStyle.allCases.map(\.shortTitle),
            trackingMode: .selectOne,
            target: self,
            action: #selector(appearanceChanged(_:))
        )
        appSeg.controlSize = .small
        appSeg.font = controlFont
        appearanceSegment = appSeg

        let layoutInner = makeCardStack([
            layoutHeader,
            makeLabeledRow(L10n.tr("settings.row.layout"), layoutSeg),
            makeLabeledRow(L10n.tr("settings.row.antihide"), antiHideSeg),
            makeLabeledRow(L10n.tr("settings.row.appearance"), appSeg)
        ], spacing: 6)
        layoutCard.addSubview(layoutInner)
        pinCardInner(layoutInner, in: layoutCard)

        // Card 3: Per-Module Styles
        let moduleStylesCard = DashboardCardView()

        let batPop = NSPopUpButton()
        batPop.controlSize = .small
        batPop.font = controlFont
        for style in BatteryStyle.allCases { batPop.addItem(withTitle: style.title) }
        batPop.target = self
        batPop.action = #selector(batteryStyleChanged(_:))
        batteryStylePopUp = batPop

        let acPop = NSPopUpButton()
        acPop.controlSize = .small
        acPop.font = controlFont
        for mode in ACPowerDisplay.allCases { acPop.addItem(withTitle: mode.title) }
        acPop.target = self
        acPop.action = #selector(acPowerDisplayChanged(_:))
        acPowerPopUp = acPop

        let memPop = NSPopUpButton()
        memPop.controlSize = .small
        memPop.font = controlFont
        for style in MemoryStyle.allCases { memPop.addItem(withTitle: style.title) }
        memPop.target = self
        memPop.action = #selector(memoryStyleChanged(_:))
        memoryStylePopUp = memPop

        let cpuPop = NSPopUpButton()
        cpuPop.controlSize = .small
        cpuPop.font = controlFont
        for style in CPUStyle.allCases { cpuPop.addItem(withTitle: style.title) }
        cpuPop.target = self
        cpuPop.action = #selector(cpuStyleChanged(_:))
        cpuStylePopUp = cpuPop

        let gpuPop = NSPopUpButton()
        gpuPop.controlSize = .small
        gpuPop.font = controlFont
        for style in GPUStyle.allCases { gpuPop.addItem(withTitle: style.title) }
        gpuPop.target = self
        gpuPop.action = #selector(gpuStyleChanged(_:))
        gpuStylePopUp = gpuPop

        let netSeg = NSSegmentedControl(
            labels: NetworkStyle.allCases.map(\.shortTitle),
            trackingMode: .selectOne,
            target: self,
            action: #selector(networkStyleChanged(_:))
        )
        netSeg.controlSize = .small
        netSeg.font = controlFont
        netStyleSegment = netSeg

        let diskSeg = NSSegmentedControl(
            labels: DiskStyle.allCases.map(\.shortTitle),
            trackingMode: .selectOne,
            target: self,
            action: #selector(diskStyleChanged(_:))
        )
        diskSeg.controlSize = .small
        diskSeg.font = controlFont
        diskStyleSegment = diskSeg

        let moduleStylesInner = makeCardStack([
            makeCardTitle(L10n.tr("settings.module_styles"), symbol: "paintpalette"),
            makeLabeledRow(L10n.tr("settings.row.bat_style"), batPop),
            makeLabeledRow(L10n.tr("settings.row.ac_power"), acPop),
            makeLabeledRow(L10n.tr("settings.row.mem_style"), memPop),
            makeLabeledRow(L10n.tr("settings.row.cpu_style"), cpuPop),
            makeLabeledRow(L10n.tr("settings.row.gpu_style"), gpuPop),
            makeLabeledRow(L10n.tr("settings.row.net_style"), netSeg),
            makeLabeledRow(L10n.tr("settings.row.disk_style"), diskSeg)
        ], spacing: 6)
        moduleStylesCard.addSubview(moduleStylesInner)
        pinCardInner(moduleStylesInner, in: moduleStylesCard)

        // Card 4: Sampling & Units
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

        // Card 5: Icon Collapsing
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

        // Card 6: General (Language + Launch at Login + Version)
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

        let stack = makeCardStack([modulesCard, layoutCard, moduleStylesCard, collectCard, collapseCard, generalCard, verLabel], spacing: 7)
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

    // MARK: - Settings Actions

    @objc func toggleMonitorSwitch(_ sender: NSSwitch) {
        guard let raw = sender.identifier?.rawValue,
              let module = MonitorModule(rawValue: raw) else { return }
        preferences.settings[keyPath: module.spec.visibility] = (sender.state == .on)
        preferences.settings.ensureMenuAccess(hasBattery: preferences.hasBattery)
        preferences.save()
        syncSettingsUI()
        onRequestSettingsUpdate?(true)
    }

    @objc func restoreDefaultsAction() {
        preferences.settings.restoreDefaultMonitors()
        preferences.save()
        syncSettingsUI()
        onRequestSettingsUpdate?(true)
    }

    @objc func layoutChanged(_ sender: NSSegmentedControl) {
        let modes = BarLayoutMode.allCases
        guard modes.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.barLayoutMode = modes[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc func antiHideChanged(_ sender: NSSegmentedControl) {
        let modes = AntiHideMode.allCases
        guard modes.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.antiHideMode = modes[sender.selectedSegment]
        preferences.save()
        syncSettingsUI()
        onRequestSettingsUpdate?(false)
    }

    @objc func resetFloatingPositionAction() {
        onResetFloatingPosition?()
    }

    @objc func memoryStyleChanged(_ sender: NSPopUpButton) {
        let styles = MemoryStyle.allCases
        guard styles.indices.contains(sender.indexOfSelectedItem) else { return }
        preferences.settings.memoryStyle = styles[sender.indexOfSelectedItem]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc func batteryStyleChanged(_ sender: NSPopUpButton) {
        let styles = BatteryStyle.allCases
        guard styles.indices.contains(sender.indexOfSelectedItem) else { return }
        preferences.settings.batteryStyle = styles[sender.indexOfSelectedItem]
        preferences.save()
        syncSettingsUI()
        onRequestSettingsUpdate?(false)
    }

    @objc func acPowerDisplayChanged(_ sender: NSPopUpButton) {
        let modes = ACPowerDisplay.allCases
        guard modes.indices.contains(sender.indexOfSelectedItem) else { return }
        preferences.settings.acPowerDisplay = modes[sender.indexOfSelectedItem]
        preferences.save()
        onRequestSettingsUpdate?(true)
    }

    @objc func cpuStyleChanged(_ sender: NSPopUpButton) {
        let styles = CPUStyle.allCases
        guard styles.indices.contains(sender.indexOfSelectedItem) else { return }
        preferences.settings.cpuStyle = styles[sender.indexOfSelectedItem]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc func gpuStyleChanged(_ sender: NSPopUpButton) {
        let styles = GPUStyle.allCases
        guard styles.indices.contains(sender.indexOfSelectedItem) else { return }
        preferences.settings.gpuStyle = styles[sender.indexOfSelectedItem]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc func networkStyleChanged(_ sender: NSSegmentedControl) {
        let styles = NetworkStyle.allCases
        guard styles.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.networkStyle = styles[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc func diskStyleChanged(_ sender: NSSegmentedControl) {
        let styles = DiskStyle.allCases
        guard styles.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.diskStyle = styles[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc func appearanceChanged(_ sender: NSSegmentedControl) {
        let styles = AppearanceStyle.allCases
        guard styles.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.appearanceStyle = styles[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc func networkScopeChanged(_ sender: NSSegmentedControl) {
        let scopes = NetworkScope.allCases
        guard scopes.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.networkScope = scopes[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(true)
    }

    @objc func speedUnitChanged(_ sender: NSSegmentedControl) {
        let units = SpeedUnit.allCases
        guard units.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.speedUnit = units[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc func tempUnitChanged(_ sender: NSSegmentedControl) {
        let units = TemperatureUnit.allCases
        guard units.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.tempUnit = units[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc func refreshIntervalChanged(_ sender: NSSegmentedControl) {
        let opts = PreferencesStore.refreshIntervalOptions
        guard opts.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.refreshInterval = opts[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(true)
    }

    @objc func toggleCollapseFeatureAction(_ sender: NSSwitch) {
        let next = sender.state == .on
        preferences.settings.collapseEnabled = next
        if !next && !preferences.hasVisibleMonitors {
            preferences.settings.restoreDefaultMonitors()
        }
        preferences.save()
        syncSettingsUI()
        onRequestSettingsUpdate?(true)
    }

    @objc func toggleHoverAction(_ sender: NSSwitch) {
        preferences.settings.hoverToExpand = (sender.state == .on)
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc func toggleHotkeyAction(_ sender: NSSwitch) {
        preferences.settings.hotkeyEnabled = (sender.state == .on)
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc func collapseIconChanged(_ sender: NSSegmentedControl) {
        let styles = CollapseIconStyle.allCases
        guard styles.indices.contains(sender.selectedSegment) else { return }
        preferences.settings.collapseIconStyle = styles[sender.selectedSegment]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc func autoCollapseDelayChanged(_ sender: NSPopUpButton) {
        let opts = PreferencesStore.autoCollapseOptions
        guard opts.indices.contains(sender.indexOfSelectedItem) else { return }
        preferences.settings.autoCollapseDelay = opts[sender.indexOfSelectedItem]
        preferences.save()
        onRequestSettingsUpdate?(false)
    }

    @objc func languageChanged(_ sender: NSPopUpButton) {
        let langs = AppLanguage.allCases
        guard langs.indices.contains(sender.indexOfSelectedItem) else { return }
        let chosen = langs[sender.indexOfSelectedItem]
        guard preferences.settings.language != chosen else { return }
        preferences.settings.language = chosen
        preferences.save()
        L10n.setLanguage(chosen)
        onLanguageChanged?()
    }

    @objc func resetPositionsAction() {
        close()
        onResetPositions?()
    }

    @objc func showHelpAction() {
        onShowCollapseHelp?()
    }

    @objc func openSysMenuBarAction() {
        onOpenSystemMenuBarSettings?()
    }

    @objc func toggleLaunchAtLoginAction(_ sender: NSSwitch) {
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
}
