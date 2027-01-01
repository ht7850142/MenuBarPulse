import AppKit

/// 仪表盘「概览」标签页：卡片构建、实时数据绑定、进程排行刷新与 IP 复制
extension DashboardPopoverController {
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
            if let eC = cpu.eCoreTempCelsius, let pC = cpu.pCoreTempCelsius {
                cpuTempLabel?.toolTip = L10n.fmt(
                    "cpu.peak_ep_tooltip",
                    MetricsFormatter.formatDetailedTemp(eC, unit: tempUnit),
                    MetricsFormatter.formatDetailedTemp(pC, unit: tempUnit),
                    MetricsFormatter.formatDetailedTemp(peakC, unit: tempUnit),
                    cpu.sensorCount
                )
            } else {
                cpuTempLabel?.toolTip = L10n.fmt("cpu.peak_tooltip", MetricsFormatter.formatDetailedTemp(peakC, unit: tempUnit), cpu.sensorCount)
            }
        } else {
            cpuTempLabel?.toolTip = nil
        }
        setText(cpuSplitLabel, L10n.fmt("cpu.split", cpu.userPercentageInt, cpu.systemPercentageInt))
        cpuSparkline?.update(primary: history.cpu.orderedValues)
        coreBarsView?.update(ratios: cpu.perCoreRatios)

        var cpuMetaLeftParts: [String] = []
        if let peakC = cpu.peakTemperatureCelsius {
            cpuMetaLeftParts.append(L10n.fmt("cpu.meta.peak", MetricsFormatter.formatDetailedTemp(peakC, unit: tempUnit)))
        }
        if let eC = cpu.eCoreTempCelsius, let pC = cpu.pCoreTempCelsius {
            cpuMetaLeftParts.append(L10n.fmt(
                "cpu.meta.ep",
                MetricsFormatter.formatCompactTemp(eC, unit: tempUnit),
                MetricsFormatter.formatCompactTemp(pC, unit: tempUnit)
            ))
        }
        if let rpm = cpu.fanRPM, rpm > 0 {
            cpuMetaLeftParts.append(L10n.fmt("cpu.meta.fan", rpm))
        }
        if cpu.thermalState >= 2 {
            cpuMetaLeftParts.append(L10n.tr("cpu.thermal.serious"))
        }
        let cpuMetaLeft = cpuMetaLeftParts.joined(separator: " · ")
        setText(cpuPeakMetaLabel, cpuMetaLeft.isEmpty ? "—" : cpuMetaLeft)
        cpuPeakMetaLabel?.textColor = cpu.thermalState >= 2 ? .systemOrange : .secondaryLabelColor

        let cpuLoadText: String
        if let l1 = cpu.loadAverage1m, let l5 = cpu.loadAverage5m, let l15 = cpu.loadAverage15m {
            cpuLoadText = L10n.fmt("cpu.meta.load", String(format: "%.2f %.2f %.2f", l1, l5, l15))
        } else {
            cpuLoadText = ""
        }
        setText(cpuLoadLabel, cpuLoadText)

        let showGPURow = snapshot.gpu.isAvailable || s.showGPU || s.showGPUTemp
        gpuDivider?.isHidden = !showGPURow
        gpuSectionView?.isHidden = !showGPURow
        gpuDetailRow?.isHidden = !showGPURow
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
            if gpu.isAvailable {
                setText(gpuStageLabel, L10n.fmt(
                    "gpu.stages",
                    Int((gpu.rendererRatio * 100).rounded()),
                    Int((gpu.tilerRatio * 100).rounded())
                ))
            } else {
                setText(gpuStageLabel, L10n.tr("gpu.unavailable"))
            }
            if let inUse = gpu.inUseMemoryBytes, inUse > 0 {
                if let alloc = gpu.allocatedMemoryBytes, alloc > 0 {
                    setText(gpuMemDetailLabel, L10n.fmt(
                        "gpu.mem_alloc",
                        MetricsFormatter.formatCompactGB(inUse),
                        MetricsFormatter.formatCompactGB(alloc)
                    ))
                } else {
                    setText(gpuMemDetailLabel, L10n.fmt("gpu.mem", MetricsFormatter.formatCompactGB(inUse)))
                }
            } else {
                setText(gpuMemDetailLabel, "")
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
        setText(memCacheLabel, L10n.fmt("mem.cached", MetricsFormatter.formatCompactGB(mem.cachedBytes)))
        let freeMarginText = mem.pressurePercent.map { L10n.fmt("mem.free_margin", 100 - $0) } ?? ""
        setText(memFreeMarginLabel, freeMarginText)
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
        if let avail = disk.availableCapacityBytes, let diskTotalBytes = disk.totalCapacityBytes, diskTotalBytes > 0 {
            setText(diskSpaceLabel, L10n.fmt(
                "disk.space",
                MetricsFormatter.formatStorageGB(avail),
                MetricsFormatter.formatStorageGB(diskTotalBytes)
            ))
            let usedPct = Int((min(max(Double(diskTotalBytes - min(avail, diskTotalBytes)) / Double(diskTotalBytes), 0), 1) * 100).rounded())
            setText(diskUsedPctLabel, L10n.fmt("disk.used_pct", usedPct))
        } else {
            setText(diskSpaceLabel, L10n.fmt("disk.space", "--", "--"))
            setText(diskUsedPctLabel, "")
        }

        // 4. Battery & System Uptime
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
            setText(batteryWattsLabel, MetricsFormatter.formatCompactWatts(bat, acPowerDisplay: s.acPowerDisplay))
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

        var capParts: [String] = []
        if bat.isPresent, let nom = bat.nominalCapacityMAh, let des = bat.designCapacityMAh {
            capParts.append("\(nom) / \(des) mAh")
        }
        if let dcIn = bat.dcInWatts {
            capParts.append(L10n.fmt("bat.dcin", dcIn))
        }
        if !bat.isPresent, let sysW = bat.systemWatts {
            capParts.append(L10n.fmt("bat.sys_watts", sysW))
        }
        setText(batteryCapLabel, capParts.joined(separator: " · "))
        setText(uptimeLabel, L10n.fmt("sys.uptime", MetricsFormatter.formatUptime(ProcessInfo.processInfo.systemUptime)))

        updateRankingStatus()
    }

    func updateRankingStatus() {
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

    func rebuildTopProcessesUI() {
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

    func buildOverviewView() -> NSView {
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
        stack.spacing = 6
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
        spark.heightAnchor.constraint(equalToConstant: 26).isActive = true
        cpuSparkline = spark

        let cores = CoreBarsView()
        cores.translatesAutoresizingMaskIntoConstraints = false
        cores.heightAnchor.constraint(equalToConstant: 12).isActive = true
        coreBarsView = cores

        let metaFontSize: CGFloat = isCJK ? 8.8 : 9.2
        let peakMeta = makeMutedLabel("", size: metaFontSize)
        peakMeta.lineBreakMode = .byTruncatingTail
        peakMeta.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cpuPeakMetaLabel = peakMeta
        let loadLabel = makeMonoValueLabel("", size: metaFontSize, weight: .regular, color: .secondaryLabelColor)
        loadLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        cpuLoadLabel = loadLabel
        let metaRow = makeRow([peakMeta, makeSpacer(), loadLabel], spacing: 6)
        cpuMetaRow = metaRow

        let div = HairlineView()
        gpuDivider = div

        let gpuBadge = makeCardTitle(L10n.tr("card.gpu"), symbol: "square.stack.3d.up")
        let gPct = makeMonoValueLabel("--%", size: 11.0, weight: .semibold)
        gPct.toolTip = L10n.tr("gpu.util_tooltip")
        gpuPercentLabel = gPct
        let gTemp = makeMonoValueLabel("", size: isCJK ? 9.0 : 9.5, weight: .medium, color: .secondaryLabelColor)
        gTemp.isHidden = true
        gpuTempLabel = gTemp
        let gSpark = SparklineView(primaryColor: .systemTeal, fixedMax: 1.0, capacity: 60, showGridline: false)
        gSpark.hoverFormatter = { val, _, ago in
            let time = ago == 0 ? L10n.tr("spark.ago_now") : L10n.fmt("spark.ago_sec", ago)
            return "\(Int((val * 100).rounded()))% · \(time)"
        }
        gSpark.translatesAutoresizingMaskIntoConstraints = false
        gSpark.widthAnchor.constraint(equalToConstant: 132).isActive = true
        gSpark.heightAnchor.constraint(equalToConstant: 18).isActive = true
        gpuSparkline = gSpark

        let gpuRow = makeRow([gpuBadge, gPct, gTemp, makeSpacer(), gSpark], spacing: 5)
        gpuSectionView = gpuRow

        let gStage = makeMutedLabel("", size: metaFontSize)
        gStage.lineBreakMode = .byTruncatingTail
        gStage.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        gpuStageLabel = gStage
        let gMemDetail = makeMonoValueLabel("", size: metaFontSize, weight: .regular, color: .secondaryLabelColor)
        gMemDetail.setContentCompressionResistancePriority(.required, for: .horizontal)
        gpuMemDetailLabel = gMemDetail
        let gDetailRow = makeRow([gStage, makeSpacer(), gMemDetail], spacing: 6)
        gpuDetailRow = gDetailRow

        let inner = makeCardStack([cpuTop, spark, cores, metaRow, div, gpuRow, gDetailRow], spacing: 3.5)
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

        let metaFontSize: CGFloat = isCJK ? 8.8 : 9.2
        let breakdown = makeMutedLabel(L10n.fmt("mem.breakdown", "--", "--", "--"), size: metaFontSize)
        breakdown.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        memBreakdownLabel = breakdown
        let swap = makeMonoValueLabel(L10n.fmt("mem.swap", "0M"), size: metaFontSize, weight: .medium, color: .secondaryLabelColor)
        swap.setContentCompressionResistancePriority(.required, for: .horizontal)
        memSwapLabel = swap
        let detailRow = makeRow([breakdown, makeSpacer(), swap], spacing: 8)

        let cache = makeMutedLabel(L10n.fmt("mem.cached", "--"), size: metaFontSize)
        memCacheLabel = cache
        let freeMargin = makeMonoValueLabel("", size: metaFontSize, weight: .regular, color: .secondaryLabelColor)
        memFreeMarginLabel = freeMargin
        let cacheRow = makeRow([cache, makeSpacer(), freeMargin], spacing: 8)
        memCacheRow = cacheRow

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
        spark.heightAnchor.constraint(equalToConstant: 18).isActive = true
        memSparkline = spark

        let inner = makeCardStack([topRow, segBar, detailRow, cacheRow, spark], spacing: 3.5)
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
        spark.heightAnchor.constraint(equalToConstant: 22).isActive = true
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

        let metaFontSize: CGFloat = isCJK ? 8.8 : 9.2
        let spaceLabel = makeMutedLabel("", size: metaFontSize)
        diskSpaceLabel = spaceLabel
        let usedPctLabel = makeMonoValueLabel("", size: metaFontSize, weight: .regular, color: .secondaryLabelColor)
        diskUsedPctLabel = usedPctLabel
        let spaceRow = makeRow([spaceLabel, makeSpacer(), usedPctLabel], spacing: 6)
        spaceLabel.stringValue = L10n.fmt("disk.space", "--", "--")
        diskSpaceRow = spaceRow

        let inner = makeCardStack([topRow, speedRow, spark, div, diskRow, spaceRow], spacing: 3.5)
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

        let metaFontSize: CGFloat = isCJK ? 8.8 : 9.2
        let capLabel = makeMutedLabel("", size: metaFontSize)
        capLabel.lineBreakMode = .byTruncatingTail
        capLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        batteryCapLabel = capLabel
        let upLabel = makeMonoValueLabel("", size: metaFontSize, weight: .regular, color: .secondaryLabelColor)
        upLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        uptimeLabel = upLabel
        let metaRow = makeRow([capLabel, makeSpacer(), upLabel], spacing: 6)
        batteryMetaRow = metaRow

        let inner = makeCardStack([topRow, detail, metaRow], spacing: 3.0)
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

        let inner = makeCardStack([topRow, status, cols], spacing: 4)
        card.addSubview(inner)
        pinCardInner(inner, in: card)
        return card
    }

    @objc func copyIPAddress() {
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

    @objc func refreshRankingAction() {
        refreshTopProcessesNow()
    }

    @objc func openActivityMonitorAction() {
        close()
        onOpenActivityMonitor?()
    }
}
