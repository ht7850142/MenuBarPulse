import AppKit

/// 监控指标单元（按从右向左默认顺序排列，视觉从左到右为：网速 | 磁盘 | CPU | CPU温度 | GPU | GPU温度 | 硬盘温度 | 内存 | 电池 | 电池温度）
enum MonitorModule: String, CaseIterable, Sendable {
    case batteryTemp
    case battery
    case memory
    case ssdTemp
    case gpuTemp
    case gpu
    case cpuTemp
    case cpu
    case disk
    case network

    static let visualOrder: [MonitorModule] = [
        .network, .disk, .cpu, .cpuTemp, .gpu, .gpuTemp, .ssdTemp, .memory, .battery, .batteryTemp
    ]
}

/// 实际挂载到系统状态栏的槽位（按从右向左创建顺序排列）
enum MonitorSlot: String, CaseIterable, Sendable {
    case merged
    case battery
    case core
    case batteryTemp
    case memory
    case ssdTemp
    case gpuTemp
    case gpu
    case cpuTemp
    case cpu
    case disk
    case network

    var autosaveName: String {
        switch self {
        case .merged:
            return "io.github.ht7850142.menubar-pulse.monitor"
        case .core:
            return "io.github.ht7850142.menubar-pulse.core"
        case .battery, .batteryTemp, .memory, .ssdTemp, .gpuTemp, .gpu, .cpuTemp, .cpu, .disk, .network:
            return "io.github.ht7850142.menubar-pulse.mod.\(rawValue)"
        }
    }

    var tooltip: String {
        switch self {
        case .merged: return L10n.tr("slot.tooltip.merged")
        case .core: return L10n.tr("slot.tooltip.core")
        case .network: return L10n.tr("slot.tooltip.network")
        case .disk: return L10n.tr("slot.tooltip.disk")
        case .cpu: return L10n.tr("slot.tooltip.cpu")
        case .cpuTemp: return L10n.tr("slot.tooltip.cpu_temp")
        case .gpu: return L10n.tr("slot.tooltip.gpu")
        case .gpuTemp: return L10n.tr("slot.tooltip.gpu_temp")
        case .ssdTemp: return L10n.tr("slot.tooltip.ssd_temp")
        case .memory: return L10n.tr("slot.tooltip.memory")
        case .battery: return L10n.tr("slot.tooltip.battery")
        case .batteryTemp: return L10n.tr("slot.tooltip.battery_temp")
        }
    }

    static func forModule(_ module: MonitorModule) -> MonitorSlot {
        switch module {
        case .batteryTemp: return .batteryTemp
        case .battery: return .battery
        case .memory: return .memory
        case .ssdTemp: return .ssdTemp
        case .gpuTemp: return .gpuTemp
        case .gpu: return .gpu
        case .cpuTemp: return .cpuTemp
        case .cpu: return .cpu
        case .disk: return .disk
        case .network: return .network
        }
    }
}

/// 单个状态栏槽位的纯 AppKit 位图渲染器（支持紧凑单条 / 双块 / 全独立分块，及局部脏检查）
@MainActor
enum MonitorStatusRenderer {
    /// 单个模块的强类型可见内容与风格
    enum ModuleContent: Equatable, Sendable {
        case network(up: String, down: String, unit: SpeedUnit)
        case disk(read: String, write: String)
        case cpu(usageText: String)
        case gpu(usageText: String)
        case temperature(caption: String, tempText: String)
        case memory(style: MemoryStyle, percentText: String, sizeText: String, percent: Int)
        case battery(style: BatteryStyle, wattsText: String, percent: Int, isCharging: Bool, isExternal: Bool)
    }

    /// 单个模块的渲染描述（同时作为差异对比依据）
    struct ModuleRenderModel: Equatable, Sendable {
        let module: MonitorModule
        let content: ModuleContent
        let alertTier: Int
    }

    /// 槽位级脏检查指纹
    struct SlotRenderModel: Equatable, Sendable {
        let modules: [ModuleRenderModel]
    }

    /// 高可读自适应琥珀黄（浅色菜单栏深琥珀金，深色菜单栏暖亮黄）
    static let amberWarningColor = NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return isDark
            ? NSColor(calibratedRed: 1.00, green: 0.84, blue: 0.04, alpha: 1.0)
            : NSColor(calibratedRed: 0.72, green: 0.49, blue: 0.00, alpha: 1.0)
    }

    static let networkNoiseFloorBytesPerSec: Double = 512.0

    private struct AttrCacheKey: Hashable {
        let fontID: ObjectIdentifier
        let colorID: ObjectIdentifier
    }

    private static let barHeight: CGFloat = 22.0
    private static let outerPadding: CGFloat = 1.0
    private static let moduleGap: CGFloat = 5.0

    private static let templatePrimaryColor: NSColor = .black
    private static let templateSecondaryColor: NSColor = NSColor.black.withAlphaComponent(0.78)
    private static let templateTrackColor: NSColor = NSColor.black.withAlphaComponent(0.22)
    private static let templateDividerColor: NSColor = NSColor.black.withAlphaComponent(0.18)

    private static let darkPrimaryColor: NSColor = NSColor(white: 1.0, alpha: 0.98)
    private static let darkSecondaryColor: NSColor = NSColor(white: 1.0, alpha: 0.80)
    private static let darkTrackColor: NSColor = NSColor(white: 1.0, alpha: 0.28)
    private static let darkDividerColor: NSColor = NSColor(white: 1.0, alpha: 0.24)

    private static let lightPrimaryColor: NSColor = NSColor(white: 0.0, alpha: 0.92)
    private static let lightSecondaryColor: NSColor = NSColor(white: 0.0, alpha: 0.74)
    private static let lightTrackColor: NSColor = NSColor(white: 0.0, alpha: 0.22)
    private static let lightDividerColor: NSColor = NSColor(white: 0.0, alpha: 0.18)

    private static let darkBatteryYellowDigitColor: NSColor = NSColor(white: 0.10, alpha: 1.0)
    private static let whiteDigitColor: NSColor = .white

    private static var attrCache: [AttrCacheKey: [NSAttributedString.Key: Any]] = [:]
    private static var measureAttrCache: [ObjectIdentifier: [NSAttributedString.Key: Any]] = [:]
    private static let maxAttrCacheEntries = 128

    private static let speedFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium)
    private static let arrowFont = NSFont.systemFont(ofSize: 8.0, weight: .semibold)
    private static let captionFont = NSFont.systemFont(ofSize: 7.2, weight: .semibold)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium)
    private static let compactValueFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium)
    private static let subValueFont = NSFont.monospacedDigitSystemFont(ofSize: 8.0, weight: .medium)
    private static let subValueCompactFont = NSFont.monospacedDigitSystemFont(ofSize: 7.5, weight: .medium)
    private static let subValueTinyFont = NSFont.monospacedDigitSystemFont(ofSize: 6.8, weight: .medium)
    private static let cjkSubValueFont = NSFont.systemFont(ofSize: 6.8, weight: .medium)
    private static let innerBatteryFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .bold)
    private static let innerBatterySmallFont = NSFont.monospacedDigitSystemFont(ofSize: 7.5, weight: .bold)

    // MARK: - 模块判定、槽位规划与尺寸

    static func isModuleEnabled(_ module: MonitorModule, settings: DisplaySettings, hasBattery: Bool) -> Bool {
        switch module {
        case .network: return settings.showNetwork
        case .disk: return settings.showDiskIO
        case .cpu: return settings.showCPU
        case .cpuTemp: return settings.showCPUTemp
        case .gpu: return settings.showGPU
        case .gpuTemp: return settings.showGPUTemp
        case .ssdTemp: return settings.showSSDTemp
        case .memory: return settings.showMemory
        case .battery: return settings.showBattery && hasBattery
        case .batteryTemp: return settings.showBatteryTemp && hasBattery
        }
    }

    /// 按从右到左创建顺序返回当前应该显示的状态栏槽位及其包含的模块（模块列表为从左到右视觉顺序）
    static func activeSlots(
        settings: DisplaySettings,
        hasBattery: Bool
    ) -> [(slot: MonitorSlot, modules: [MonitorModule])] {
        let enabledVisual = MonitorModule.visualOrder.filter {
            isModuleEnabled($0, settings: settings, hasBattery: hasBattery)
        }
        guard !enabledVisual.isEmpty else { return [] }

        switch settings.barLayoutMode {
        case .merged:
            return [(.merged, enabledVisual)]

        case .dual:
            var result: [(slot: MonitorSlot, modules: [MonitorModule])] = []
            if enabledVisual.contains(.battery) {
                result.append((.battery, [.battery]))
            }
            let coreModules = enabledVisual.filter { $0 != .battery }
            if !coreModules.isEmpty {
                result.append((.core, coreModules))
            }
            return result

        case .split:
            return MonitorModule.allCases.compactMap { module in
                guard isModuleEnabled(module, settings: settings, hasBattery: hasBattery) else { return nil }
                return (MonitorSlot.forModule(module), [module])
            }
        }
    }

    static func moduleContentWidth(_ module: MonitorModule, settings: DisplaySettings) -> CGFloat {
        switch module {
        case .network:
            return settings.speedUnit == .bytes ? 36.0 : 42.0
        case .disk:
            return 37.0
        case .cpu, .gpu:
            return 26.0
        case .cpuTemp, .gpuTemp, .ssdTemp, .batteryTemp:
            return 28.0
        case .memory:
            switch settings.memoryStyle {
            case .barPercentAndBytes: return 33.0
            case .barAndPercentage: return 27.0
            case .percentage: return 26.0
            case .usedBytes: return 28.0
            }
        case .battery:
            switch settings.batteryStyle {
            case .percentAndPower: return 51.0
            case .iconAndPercent: return 32.0
            case .powerOnly: return 28.0
            }
        }
    }

    static func slotWidth(modules: [MonitorModule], settings: DisplaySettings) -> CGFloat {
        guard !modules.isEmpty else { return 0.0 }
        let contentSum = modules.reduce(CGFloat(0.0)) { $0 + moduleContentWidth($1, settings: settings) }
        let gapSum = CGFloat(max(0, modules.count - 1)) * moduleGap
        return contentSum + gapSum + outerPadding * 2.0
    }

    // MARK: - 数据模型

    static func makeModuleModel(
        _ module: MonitorModule,
        snapshot: MetricsSnapshot,
        settings: DisplaySettings
    ) -> ModuleRenderModel {
        let isPressure = settings.appearanceStyle == .pressureColor

        switch module {
        case .network:
            let up = snapshot.network.uploadBytesPerSec < networkNoiseFloorBytesPerSec ? 0.0 : snapshot.network.uploadBytesPerSec
            let down = snapshot.network.downloadBytesPerSec < networkNoiseFloorBytesPerSec ? 0.0 : snapshot.network.downloadBytesPerSec
            return ModuleRenderModel(
                module: .network,
                content: .network(
                    up: MetricsFormatter.formatCompactSpeed(up, unit: settings.speedUnit),
                    down: MetricsFormatter.formatCompactSpeed(down, unit: settings.speedUnit),
                    unit: settings.speedUnit
                ),
                alertTier: 0
            )

        case .disk:
            return ModuleRenderModel(
                module: .disk,
                content: .disk(
                    read: MetricsFormatter.formatCompactSpeed(snapshot.disk.readBytesPerSec, unit: .bytes),
                    write: MetricsFormatter.formatCompactSpeed(snapshot.disk.writeBytesPerSec, unit: .bytes)
                ),
                alertTier: 0
            )

        case .cpu:
            var tier = 0
            if isPressure {
                let load = snapshot.cpu.totalRatio
                if load >= 0.90 {
                    tier = 3
                } else if load >= 0.75 {
                    tier = 2
                } else if load >= 0.50 {
                    tier = 1
                }
            }
            return ModuleRenderModel(
                module: .cpu,
                content: .cpu(usageText: "\(snapshot.cpu.totalPercentageInt)%"),
                alertTier: tier
            )

        case .cpuTemp:
            var tier = 0
            if isPressure, let temp = snapshot.cpu.temperatureCelsius {
                if temp >= 90.0 { tier = 3 }
                else if temp >= 75.0 { tier = 2 }
                else if temp >= 65.0 { tier = 1 }
            }
            return ModuleRenderModel(
                module: .cpuTemp,
                content: .temperature(
                    caption: "CPU T",
                    tempText: MetricsFormatter.formatCompactTemp(snapshot.cpu.temperatureCelsius, unit: settings.tempUnit)
                ),
                alertTier: tier
            )

        case .gpu:
            var tier = 0
            if isPressure && snapshot.gpu.isAvailable {
                if snapshot.gpu.utilizationRatio >= 0.90 {
                    tier = 3
                } else if snapshot.gpu.utilizationRatio >= 0.75 {
                    tier = 2
                } else if snapshot.gpu.utilizationRatio >= 0.50 {
                    tier = 1
                }
            }
            let text = snapshot.gpu.isAvailable ? "\(snapshot.gpu.utilizationPercentageInt)%" : "--%"
            return ModuleRenderModel(
                module: .gpu,
                content: .gpu(usageText: text),
                alertTier: tier
            )

        case .gpuTemp:
            var tier = 0
            if isPressure, let temp = snapshot.gpu.temperatureCelsius {
                if temp >= 90.0 { tier = 3 }
                else if temp >= 75.0 { tier = 2 }
                else if temp >= 65.0 { tier = 1 }
            }
            return ModuleRenderModel(
                module: .gpuTemp,
                content: .temperature(
                    caption: "GPU T",
                    tempText: MetricsFormatter.formatCompactTemp(snapshot.gpu.temperatureCelsius, unit: settings.tempUnit)
                ),
                alertTier: tier
            )

        case .ssdTemp:
            var tier = 0
            if isPressure, let temp = snapshot.disk.temperatureCelsius {
                if temp >= 70.0 { tier = 3 }
                else if temp >= 55.0 { tier = 2 }
                else if temp >= 45.0 { tier = 1 }
            }
            return ModuleRenderModel(
                module: .ssdTemp,
                content: .temperature(
                    caption: "SSD",
                    tempText: MetricsFormatter.formatCompactTemp(snapshot.disk.temperatureCelsius, unit: settings.tempUnit)
                ),
                alertTier: tier
            )

        case .batteryTemp:
            var tier = 0
            if isPressure, let temp = snapshot.battery.temperatureCelsius {
                if temp >= 45.0 { tier = 3 }
                else if temp >= 38.0 { tier = 2 }
                else if temp >= 35.0 { tier = 1 }
            }
            return ModuleRenderModel(
                module: .batteryTemp,
                content: .temperature(
                    caption: "BAT T",
                    tempText: MetricsFormatter.formatCompactTemp(snapshot.battery.temperatureCelsius, unit: settings.tempUnit)
                ),
                alertTier: tier
            )

        case .memory:
            var tier = 0
            if isPressure {
                let ratio = snapshot.memory.usedRatio
                let pressure = snapshot.memory.pressureLevel
                if ratio >= 0.88 || pressure >= 4 {
                    tier = 3
                } else if ratio >= 0.78 || pressure >= 2 {
                    tier = 2
                } else if ratio >= 0.65 {
                    tier = 1
                }
            }
            let pctText = "\(snapshot.memory.usedPercentageInt)%"
            let sizeText = MetricsFormatter.formatCompactGB(snapshot.memory.usedBytes)
            return ModuleRenderModel(
                module: .memory,
                content: .memory(
                    style: settings.memoryStyle,
                    percentText: pctText,
                    sizeText: sizeText,
                    percent: snapshot.memory.usedPercentageInt
                ),
                alertTier: tier
            )

        case .battery:
            let bat = snapshot.battery
            var tier = 0
            if isPressure && bat.isPresent {
                if bat.isCharging {
                    tier = 4
                } else if !bat.externalConnected {
                    if bat.capacityPercent <= 10 {
                        tier = 3
                    } else if bat.capacityPercent <= 20 {
                        tier = 2
                    } else if bat.capacityPercent <= 30 {
                        tier = 1
                    }
                }
            }
            return ModuleRenderModel(
                module: .battery,
                content: .battery(
                    style: settings.batteryStyle,
                    wattsText: bat.isPresent ? MetricsFormatter.formatCompactWatts(bat) : "--W",
                    percent: bat.isPresent ? bat.capacityPercent : 0,
                    isCharging: bat.isPresent && bat.isCharging,
                    isExternal: bat.isPresent && bat.externalConnected
                ),
                alertTier: tier
            )
        }
    }

    static func makeSlotModel(
        modules: [MonitorModule],
        snapshot: MetricsSnapshot,
        settings: DisplaySettings
    ) -> SlotRenderModel {
        SlotRenderModel(modules: modules.map { makeModuleModel($0, snapshot: snapshot, settings: settings) })
    }

    // MARK: - 槽位位图渲染

    static func renderSlot(
        modules: [MonitorModule],
        model: SlotRenderModel,
        settings: DisplaySettings,
        appearance: NSAppearance? = nil,
        scale: CGFloat
    ) -> NSImage {
        _ = scale
        let width = max(1.0, slotWidth(modules: modules, settings: settings))
        let size = NSSize(width: width, height: barHeight)
        let useDynamicColor = model.modules.contains { $0.alertTier != 0 }
        let explicitAppearance = appearance?.bestMatch(from: [.darkAqua, .aqua]).flatMap { NSAppearance(named: $0) }

        let image = NSImage(size: size, flipped: false) { _ in
            MainActor.assumeIsolated {
                let drawBody: @MainActor () -> Void = {
                    let isDark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                    let primaryColor: NSColor = useDynamicColor
                        ? (isDark ? darkPrimaryColor : lightPrimaryColor)
                        : templatePrimaryColor
                    let secondaryColor: NSColor = useDynamicColor
                        ? (isDark ? darkSecondaryColor : lightSecondaryColor)
                        : templateSecondaryColor
                    let trackColor: NSColor = useDynamicColor
                        ? (isDark ? darkTrackColor : lightTrackColor)
                        : templateTrackColor
                    let dividerColor: NSColor = useDynamicColor
                        ? (isDark ? darkDividerColor : lightDividerColor)
                        : templateDividerColor

                    var x = outerPadding
                    for (index, modModel) in model.modules.enumerated() {
                        let w = moduleContentWidth(modModel.module, settings: settings)
                        let rect = NSRect(x: x, y: 0, width: w, height: barHeight)
                        let accentColor = accentColor(for: modModel.alertTier, fallback: primaryColor)

                        switch modModel.content {
                        case let .network(up, down, _):
                            drawDualSpeedBlock(
                                in: rect,
                                topLabel: "↑", topValue: up,
                                bottomLabel: "↓", bottomValue: down,
                                labelFont: arrowFont, labelWidth: 7.0,
                                primaryColor: primaryColor, labelColor: secondaryColor
                            )

                        case let .disk(read, write):
                            drawDualSpeedBlock(
                                in: rect,
                                topLabel: "R", topValue: read,
                                bottomLabel: "W", bottomValue: write,
                                labelFont: captionFont, labelWidth: 7.5,
                                primaryColor: primaryColor, labelColor: secondaryColor
                            )

                        case let .cpu(usageText):
                            drawLine("CPU", font: captionFont, color: secondaryColor,
                                     in: NSRect(x: rect.minX, y: 11.4, width: rect.width, height: 9.0), align: .center)
                            drawLine(usageText, font: valueFont, color: accentColor,
                                     in: NSRect(x: rect.minX, y: 1.0, width: rect.width, height: 10.5), align: .center)

                        case let .gpu(usageText):
                            drawLine("GPU", font: captionFont, color: secondaryColor,
                                     in: NSRect(x: rect.minX, y: 11.4, width: rect.width, height: 9.0), align: .center)
                            drawLine(usageText, font: valueFont, color: accentColor,
                                     in: NSRect(x: rect.minX, y: 1.0, width: rect.width, height: 10.5), align: .center)

                        case let .temperature(caption, tempText):
                            drawLine(caption, font: captionFont, color: secondaryColor,
                                     in: NSRect(x: rect.minX, y: 11.4, width: rect.width, height: 9.0), align: .center)
                            drawLine(tempText, font: valueFont, color: accentColor,
                                     in: NSRect(x: rect.minX, y: 1.0, width: rect.width, height: 10.5), align: .center)

                        case let .memory(style, percentText, sizeText, percent):
                            drawMemoryBlock(
                                in: rect,
                                style: style,
                                percentText: percentText,
                                sizeText: sizeText,
                                percent: percent,
                                alertTier: modModel.alertTier,
                                primaryColor: primaryColor,
                                captionColor: secondaryColor,
                                trackColor: trackColor,
                                accentColor: accentColor
                            )

                        case let .battery(style, wattsText, percent, isCharging, isExternal):
                            drawBatteryBlock(
                                in: rect,
                                style: style,
                                wattsText: wattsText,
                                percent: percent,
                                isCharging: isCharging,
                                isExternal: isExternal,
                                isTemplate: !useDynamicColor,
                                alertTier: modModel.alertTier,
                                isDark: isDark,
                                primaryColor: primaryColor,
                                captionColor: secondaryColor,
                                trackColor: trackColor,
                                accentColor: accentColor
                            )
                        }

                        x += w
                        if index < model.modules.count - 1 {
                            let dividerW: CGFloat = 0.75
                            let dividerX = x + (moduleGap - dividerW) / 2.0
                            dividerColor.setFill()
                            NSBezierPath(rect: NSRect(x: dividerX, y: 4.5, width: dividerW, height: 13.0)).fill()
                            x += moduleGap
                        }
                    }
                }

                if useDynamicColor, let resolved = explicitAppearance {
                    resolved.performAsCurrentDrawingAppearance {
                        MainActor.assumeIsolated {
                            drawBody()
                        }
                    }
                } else {
                    drawBody()
                }
            }
            return true
        }
        image.isTemplate = !useDynamicColor
        return image
    }

    // MARK: - 文本与各模块绘制

    private static func accentColor(for alertTier: Int, fallback: NSColor) -> NSColor {
        switch alertTier {
        case 4: return .systemGreen
        case 3: return .systemRed
        case 2: return .systemOrange
        case 1: return amberWarningColor
        default: return fallback
        }
    }

    private static func textAttributes(font: NSFont, color: NSColor) -> [NSAttributedString.Key: Any] {
        let key = AttrCacheKey(fontID: ObjectIdentifier(font), colorID: ObjectIdentifier(color))
        if let cached = attrCache[key] {
            return cached
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if attrCache.count >= maxAttrCacheEntries {
            attrCache.removeAll(keepingCapacity: true)
        }
        attrCache[key] = attrs
        return attrs
    }

    private static func measureAttributes(font: NSFont) -> [NSAttributedString.Key: Any] {
        let key = ObjectIdentifier(font)
        if let cached = measureAttrCache[key] {
            return cached
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        measureAttrCache[key] = attrs
        return attrs
    }

    private static func drawLine(
        _ text: String,
        font: NSFont,
        color: NSColor,
        in rect: NSRect,
        align: NSTextAlignment
    ) {
        guard !text.isEmpty, rect.width > 0, rect.height > 0 else { return }
        let attrs = textAttributes(font: font, color: color)
        let str = text as NSString
        let size = str.size(withAttributes: attrs)
        let x: CGFloat
        switch align {
        case .right: x = rect.maxX - size.width
        case .center: x = rect.midX - size.width / 2.0
        default: x = rect.minX
        }

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: rect.minX, y: rect.minY - 1.0, width: rect.width, height: rect.height + 2.0)).addClip()
        str.draw(at: NSPoint(x: x, y: rect.maxY - size.height), withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawDualSpeedBlock(
        in rect: NSRect,
        topLabel: String,
        topValue: String,
        bottomLabel: String,
        bottomValue: String,
        labelFont: NSFont,
        labelWidth: CGFloat,
        primaryColor: NSColor,
        labelColor: NSColor
    ) {
        let valueX = rect.minX + labelWidth
        let valueW = rect.width - labelWidth
        let rowH: CGFloat = 10.2

        drawLine(topLabel, font: labelFont, color: labelColor,
                 in: NSRect(x: rect.minX, y: 10.8, width: labelWidth, height: rowH), align: .left)
        drawLine(topValue, font: speedFont, color: primaryColor,
                 in: NSRect(x: valueX, y: 10.8, width: valueW, height: rowH), align: .right)
        drawLine(bottomLabel, font: labelFont, color: labelColor,
                 in: NSRect(x: rect.minX, y: 1.0, width: labelWidth, height: rowH), align: .left)
        drawLine(bottomValue, font: speedFont, color: primaryColor,
                 in: NSRect(x: valueX, y: 1.0, width: valueW, height: rowH), align: .right)
    }

    private static func drawMemoryBlock(
        in rect: NSRect,
        style: MemoryStyle,
        percentText: String,
        sizeText: String,
        percent: Int,
        alertTier: Int,
        primaryColor: NSColor,
        captionColor: NSColor,
        trackColor: NSColor,
        accentColor: NSColor
    ) {
        switch style {
        case .barPercentAndBytes:
            let barW: CGFloat = 3.5
            let barH: CGFloat = 15.0
            let barX = rect.minX + 0.5
            let barY: CGFloat = 3.5
            let trackRect = NSRect(x: barX, y: barY, width: barW, height: barH)
            let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: barW / 2.0, yRadius: barW / 2.0)

            trackColor.setFill()
            trackPath.fill()

            let ratio = CGFloat(min(max(percent, 0), 100)) / 100.0
            let fillH = ratio > 0 ? min(barH, max(2.5, barH * ratio)) : 0
            if fillH > 0 {
                NSGraphicsContext.saveGraphicsState()
                trackPath.addClip()
                accentColor.setFill()
                NSBezierPath(rect: NSRect(x: barX, y: barY, width: barW, height: fillH)).fill()
                NSGraphicsContext.restoreGraphicsState()
            }

            let textX = rect.minX + 6.0
            let textW = rect.width - 6.0
            drawLine(percentText, font: compactValueFont, color: accentColor,
                     in: NSRect(x: textX, y: 10.8, width: textW, height: 10.2), align: .left)
            drawLine(sizeText, font: compactValueFont,
                     color: alertTier > 0 ? accentColor : primaryColor,
                     in: NSRect(x: textX, y: 1.0, width: textW, height: 10.2), align: .left)

        case .percentage, .usedBytes:
            let value = style == .usedBytes ? sizeText : percentText
            drawLine("MEM", font: captionFont, color: captionColor,
                     in: NSRect(x: rect.minX, y: 11.4, width: rect.width, height: 9.0), align: .center)
            drawLine(value, font: valueFont, color: accentColor,
                     in: NSRect(x: rect.minX, y: 1.0, width: rect.width, height: 10.5), align: .center)

        case .barAndPercentage:
            drawLine(percentText, font: compactValueFont, color: accentColor,
                     in: NSRect(x: rect.minX, y: 9.8, width: rect.width, height: 10.5), align: .center)

            let barW: CGFloat = 23.0
            let barH: CGFloat = 3.2
            let barX = rect.minX + (rect.width - barW) / 2.0
            let barY: CGFloat = 3.5
            trackColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: barX, y: barY, width: barW, height: barH),
                         xRadius: barH / 2.0, yRadius: barH / 2.0).fill()

            let ratio = CGFloat(min(max(percent, 0), 100)) / 100.0
            let fillW = min(barW, max(barH, barW * ratio))
            accentColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: barX, y: barY, width: fillW, height: barH),
                         xRadius: barH / 2.0, yRadius: barH / 2.0).fill()
        }
    }

    private static func bestWattFont(for text: String, maxWidth: CGFloat) -> NSFont {
        if text.unicodeScalars.contains(where: { !$0.isASCII }) {
            return cjkSubValueFont
        }
        for font in [subValueFont, subValueCompactFont, subValueTinyFont] {
            let width = (text as NSString).size(withAttributes: measureAttributes(font: font)).width
            if width <= maxWidth {
                return font
            }
        }
        return subValueTinyFont
    }

    private static func drawBatteryStateBadge(
        in areaX: CGFloat,
        width: CGFloat,
        isCharging: Bool,
        isExternal: Bool,
        captionColor: NSColor,
        accentColor: NSColor
    ) {
        if isCharging {
            let boltW: CGFloat = 5.5
            let boltH: CGFloat = 8.0
            drawLightningBolt(
                in: NSRect(x: areaX + (width - boltW) / 2.0, y: 11.8, width: boltW, height: boltH),
                color: accentColor
            )
        } else {
            drawLine(isExternal ? "AC" : "BAT", font: captionFont, color: captionColor,
                     in: NSRect(x: areaX, y: 11.4, width: width, height: 9.0), align: .center)
        }
    }

    private static func drawBatteryBlock(
        in rect: NSRect,
        style: BatteryStyle,
        wattsText: String,
        percent: Int,
        isCharging: Bool,
        isExternal: Bool,
        isTemplate: Bool,
        alertTier: Int,
        isDark: Bool,
        primaryColor: NSColor,
        captionColor: NSColor,
        trackColor: NSColor,
        accentColor: NSColor
    ) {
        let lowBattery = !isExternal && percent <= 30
        let useAccent = alertTier > 0 && (isCharging || lowBattery)
        let fillColor = useAccent ? accentColor : primaryColor

        let bodyW: CGFloat = 21.5
        let bodyH: CGFloat = 11.5
        let capGap: CGFloat = 0.8
        let capW: CGFloat = 1.4

        switch style {
        case .percentAndPower:
            let bodyRect = NSRect(x: rect.minX, y: (barHeight - bodyH) / 2.0, width: bodyW, height: bodyH)
            drawBatteryWithInnerPercent(
                in: bodyRect, capGap: capGap, capWidth: capW, percent: percent,
                isTemplate: isTemplate, useAccent: useAccent, alertTier: alertTier, isDark: isDark,
                outlineColor: captionColor, primaryColor: primaryColor, trackColor: trackColor, fillColor: fillColor
            )

            let rightX = bodyRect.maxX + capGap + capW + 1.3
            let rightW = rect.maxX - rightX
            drawBatteryStateBadge(
                in: rightX, width: rightW, isCharging: isCharging, isExternal: isExternal,
                captionColor: captionColor, accentColor: accentColor
            )
            let wattFont = bestWattFont(for: wattsText, maxWidth: rightW)
            drawLine(wattsText, font: wattFont,
                     color: useAccent ? accentColor : primaryColor,
                     in: NSRect(x: rightX, y: 1.0, width: rightW, height: 10.0), align: .center)

        case .iconAndPercent:
            if isCharging {
                let bodyRect = NSRect(x: rect.minX, y: (barHeight - bodyH) / 2.0, width: bodyW, height: bodyH)
                drawBatteryWithInnerPercent(
                    in: bodyRect, capGap: capGap, capWidth: capW, percent: percent,
                    isTemplate: isTemplate, useAccent: useAccent, alertTier: alertTier, isDark: isDark,
                    outlineColor: captionColor, primaryColor: primaryColor, trackColor: trackColor, fillColor: fillColor
                )
                drawLightningBolt(
                    in: NSRect(x: bodyRect.maxX + capGap + capW + 1.8, y: (barHeight - 9.2) / 2.0, width: 5.5, height: 9.2),
                    color: accentColor
                )
            } else {
                let totalW = bodyW + capGap + capW
                let bodyRect = NSRect(x: rect.minX + (rect.width - totalW) / 2.0, y: (barHeight - bodyH) / 2.0,
                                      width: bodyW, height: bodyH)
                drawBatteryWithInnerPercent(
                    in: bodyRect, capGap: capGap, capWidth: capW, percent: percent,
                    isTemplate: isTemplate, useAccent: useAccent, alertTier: alertTier, isDark: isDark,
                    outlineColor: captionColor, primaryColor: primaryColor, trackColor: trackColor, fillColor: fillColor
                )
            }

        case .powerOnly:
            drawBatteryStateBadge(
                in: rect.minX, width: rect.width, isCharging: isCharging, isExternal: isExternal,
                captionColor: captionColor, accentColor: accentColor
            )
            let wattFont = bestWattFont(for: wattsText, maxWidth: rect.width)
            drawLine(wattsText, font: wattFont, color: accentColor,
                     in: NSRect(x: rect.minX, y: 1.0, width: rect.width, height: 10.0), align: .center)
        }
    }

    private static func drawBatteryWithInnerPercent(
        in bodyRect: NSRect,
        capGap: CGFloat,
        capWidth: CGFloat,
        percent: Int,
        isTemplate: Bool,
        useAccent: Bool,
        alertTier: Int,
        isDark: Bool,
        outlineColor: NSColor,
        primaryColor: NSColor,
        trackColor: NSColor,
        fillColor: NSColor
    ) {
        // 使用独立透明图层隔离 .clear 镂空合成，避免直接挖穿菜单栏玻璃或预览背景
        let cgContext = NSGraphicsContext.current?.cgContext
        cgContext?.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { cgContext?.endTransparencyLayer() }

        let radius: CGFloat = 2.6
        let bodyPath = NSBezierPath(roundedRect: bodyRect, xRadius: radius, yRadius: radius)

        // 1. 浅色底槽
        trackColor.setFill()
        bodyPath.fill()

        // 2. 比例进度填充
        let innerRect = bodyRect.insetBy(dx: 1.4, dy: 1.4)
        let ratio = CGFloat(min(max(percent, 0), 100)) / 100.0
        let fillW = ratio > 0 ? min(innerRect.width, max(2.0, innerRect.width * ratio)) : 0
        let fillRect = NSRect(x: innerRect.minX, y: innerRect.minY, width: fillW, height: innerRect.height)

        if fillW > 0 {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: innerRect, xRadius: 1.4, yRadius: 1.4).addClip()
            fillColor.setFill()
            NSBezierPath(rect: fillRect).fill()
            NSGraphicsContext.restoreGraphicsState()
        }

        // 3. 电池内数字：按整体归属绘制；仅当底槽数字确实压到进度条边缘时才加细镂空描边
        let font = percent >= 100 ? innerBatterySmallFont : innerBatteryFont
        let text = "\(percent)" as NSString
        let textSize = text.size(withAttributes: measureAttributes(font: font))
        let origin = NSPoint(
            x: bodyRect.midX - textSize.width / 2.0,
            y: bodyRect.midY - textSize.height / 2.0 + 0.25
        )
        let chars = Array("\(percent)")
        let advance = textSize.width / CGFloat(max(1, chars.count))

        NSGraphicsContext.saveGraphicsState()
        bodyPath.addClip()
        for (index, ch) in chars.enumerated() {
            let glyph = String(ch) as NSString
            let glyphOrigin = NSPoint(x: origin.x + CGFloat(index) * advance, y: origin.y)
            let centerX = glyphOrigin.x + advance / 2.0
            let onFill = fillW > 0 && centerX <= fillRect.maxX

            if onFill {
                if isTemplate || !useAccent {
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current?.compositingOperation = .clear
                    glyph.draw(at: glyphOrigin, withAttributes: textAttributes(font: font, color: templatePrimaryColor))
                    NSGraphicsContext.restoreGraphicsState()
                } else {
                    let digitColor: NSColor = (alertTier == 1 && isDark) ? darkBatteryYellowDigitColor : whiteDigitColor
                    glyph.draw(at: glyphOrigin, withAttributes: textAttributes(font: font, color: digitColor))
                }
            } else {
                let straddlesBoundary = fillW > 0
                    && glyphOrigin.x < fillRect.maxX + 1.0
                    && (glyphOrigin.x + advance) > fillRect.maxX - 1.0
                if straddlesBoundary {
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current?.compositingOperation = .clear
                    glyph.draw(at: glyphOrigin, withAttributes: [
                        .font: font,
                        .strokeColor: NSColor.black,
                        .strokeWidth: 16.0
                    ])
                    NSGraphicsContext.restoreGraphicsState()
                }
                glyph.draw(at: glyphOrigin, withAttributes: textAttributes(font: font, color: primaryColor))
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        // 4. 外框与正极凸起
        bodyPath.lineWidth = 1.05
        outlineColor.setStroke()
        bodyPath.stroke()

        let capH: CGFloat = 4.2
        outlineColor.setFill()
        NSBezierPath(
            roundedRect: NSRect(x: bodyRect.maxX + capGap, y: bodyRect.midY - capH / 2.0, width: capWidth, height: capH),
            xRadius: 0.6, yRadius: 0.6
        ).fill()
    }

    private static func drawLightningBolt(in rect: NSRect, color: NSColor) {
        let path = NSBezierPath()
        let x0 = rect.minX
        let y0 = rect.minY
        let w = rect.width
        let h = rect.height

        path.move(to: NSPoint(x: x0 + w * 0.62, y: y0 + h))
        path.line(to: NSPoint(x: x0 + w * 0.12, y: y0 + h * 0.44))
        path.line(to: NSPoint(x: x0 + w * 0.48, y: y0 + h * 0.44))
        path.line(to: NSPoint(x: x0 + w * 0.34, y: y0))
        path.line(to: NSPoint(x: x0 + w * 0.88, y: y0 + h * 0.56))
        path.line(to: NSPoint(x: x0 + w * 0.52, y: y0 + h * 0.56))
        path.close()

        color.setFill()
        path.fill()
    }
}
