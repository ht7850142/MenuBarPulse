import AppKit

/// 仪表盘「设置」标签页：5×2 模块开关网格、样式/单位/折叠/语言配置与动作处理
extension DashboardPopoverController {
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

    func buildSettingsView() -> NSScrollView {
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

        let pairs: [(String, String, String, String)] = [
            (L10n.tr("settings.mod.network"), "network", L10n.tr("settings.mod.disk"), "disk"),
            (L10n.tr("settings.mod.cpu"), "cpu", L10n.tr("settings.mod.cpu_temp"), "cpuTemp"),
            (L10n.tr("settings.mod.gpu"), "gpu", L10n.tr("settings.mod.gpu_temp"), "gpuTemp"),
            (L10n.tr("settings.mod.memory"), "memory", L10n.tr("settings.mod.ssd_temp"), "ssdTemp"),
            (L10n.tr("settings.mod.battery"), "battery", L10n.tr("settings.mod.battery_temp"), "batteryTemp")
        ]
        var modRows: [NSView] = [modHeader]
        for (t1, k1, t2, k2) in pairs {
            let s1 = makeSwitchRow(t1, key: k1)
            let s2 = makeSwitchRow(t2, key: k2)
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

        let stack = makeCardStack([modulesCard, styleCard, collectCard, collapseCard, generalCard, verLabel], spacing: 7)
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
        case "battery": preferences.settings.showBattery = enabled
        case "batteryTemp": preferences.settings.showBatteryTemp = enabled
        default: return
        }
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
