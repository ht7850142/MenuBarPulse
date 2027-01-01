import Accelerate
import AppKit

/// 单个状态栏槽位的纯 AppKit 位图渲染器（支持紧凑单条 / 双块 / 全独立分块，及局部脏检查）
@MainActor
enum MonitorStatusRenderer {
    /// 单个模块的强类型可见内容与风格
    enum ModuleContent: Equatable, Sendable {
        case network(style: NetworkStyle, up: String, down: String, unit: SpeedUnit)
        case disk(style: DiskStyle, read: String, write: String)
        case cpu(style: CPUStyle, usageText: String, userText: String, sysText: String, percent: Int)
        case gpu(style: GPUStyle, usageText: String, percent: Int)
        case temperature(caption: String, tempText: String)
        case memory(style: MemoryStyle, percentText: String, sizeText: String, pressureText: String, percent: Int)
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

    struct AttrCacheKey: Hashable {
        let fontID: ObjectIdentifier
        let colorID: ObjectIdentifier
    }

    struct LineKey: Hashable {
        let text: String
        let attributes: AttrCacheKey
    }

    static let barHeight: CGFloat = 22.0
    static let outerPadding: CGFloat = 1.0
    static let moduleGap: CGFloat = 5.0
    static let networkArrowWidth: CGFloat = 7.0

    static let templatePrimaryColor: NSColor = .black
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

    static let darkBatteryYellowDigitColor: NSColor = NSColor(white: 0.10, alpha: 1.0)
    static let whiteDigitColor: NSColor = .white

    private static let deviceRGBColorSpace = CGColorSpaceCreateDeviceRGB()
    private static let deviceGrayColorSpace = CGColorSpaceCreateDeviceGray()

    static var attrCache: [AttrCacheKey: [NSAttributedString.Key: Any]] = [:]
    static var measureAttrCache: [ObjectIdentifier: [NSAttributedString.Key: Any]] = [:]
    static var strokeAttrCache: [ObjectIdentifier: [NSAttributedString.Key: Any]] = [:]
    static var lineCache: [LineKey: (NSAttributedString, NSSize)] = [:]
    static var warmLineCache: [LineKey: (NSAttributedString, NSSize)] = [:]
    static let maxAttrCacheEntries = 128

    static let speedFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium)
    static let arrowFont = NSFont.systemFont(ofSize: 8.0, weight: .semibold)
    static let captionFont = NSFont.systemFont(ofSize: 7.2, weight: .semibold)
    static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium)
    static let compactValueFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium)
    static let subValueFont = NSFont.monospacedDigitSystemFont(ofSize: 8.0, weight: .medium)
    static let subValueCompactFont = NSFont.monospacedDigitSystemFont(ofSize: 7.5, weight: .medium)
    static let subValueTinyFont = NSFont.monospacedDigitSystemFont(ofSize: 6.8, weight: .medium)
    static let cjkSubValueFont = NSFont.systemFont(ofSize: 6.8, weight: .medium)
    static let innerBatteryFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .bold)
    static let innerBatterySmallFont = NSFont.monospacedDigitSystemFont(ofSize: 7.5, weight: .bold)

    // MARK: - 模块判定、槽位规划与尺寸

    static func isModuleEnabled(_ module: MonitorModule, settings: DisplaySettings, hasBattery: Bool) -> Bool {
        module.isEnabled(settings: settings, hasBattery: hasBattery)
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
            switch settings.networkStyle {
            case .upDown:
                return settings.speedUnit == .bytes ? 36.0 : 42.0
            case .downOnly:
                return settings.speedUnit == .bytes ? 28.0 : 32.0
            }
        case .disk:
            switch settings.diskStyle {
            case .readWrite: return 37.0
            case .combined: return 29.0
            }
        case .cpu:
            switch settings.cpuStyle {
            case .compact: return 26.0
            case .barAndPercent: return 31.0
            case .userSystem: return 32.0
            }
        case .gpu:
            switch settings.gpuStyle {
            case .compact: return 26.0
            case .barAndPercent: return 31.0
            }
        case .cpuTemp, .gpuTemp, .ssdTemp, .batteryTemp:
            return 28.0
        case .memory:
            switch settings.memoryStyle {
            case .barUsageAndPressure: return 59.0
            case .barPressureAndBytes: return 36.0
            case .barPercentAndPressure: return 36.0
            case .barPercentAndBytes: return 33.0
            case .barAndPercentage: return 27.0
            case .percentage: return 26.0
            case .pressure: return 28.0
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
            let style = settings.networkStyle
            let up = snapshot.network.uploadBytesPerSec < networkNoiseFloorBytesPerSec ? 0.0 : snapshot.network.uploadBytesPerSec
            let down = snapshot.network.downloadBytesPerSec < networkNoiseFloorBytesPerSec ? 0.0 : snapshot.network.downloadBytesPerSec
            return ModuleRenderModel(
                module: .network,
                content: .network(
                    style: style,
                    up: style == .upDown ? MetricsFormatter.formatCompactSpeed(up, unit: settings.speedUnit) : "",
                    down: MetricsFormatter.formatCompactSpeed(down, unit: settings.speedUnit),
                    unit: settings.speedUnit
                ),
                alertTier: 0
            )

        case .disk:
            let style = settings.diskStyle
            if style == .combined {
                let total = snapshot.disk.readBytesPerSec + snapshot.disk.writeBytesPerSec
                return ModuleRenderModel(
                    module: .disk,
                    content: .disk(
                        style: style,
                        read: MetricsFormatter.formatCompactSpeed(total, unit: .bytes),
                        write: ""
                    ),
                    alertTier: 0
                )
            }
            return ModuleRenderModel(
                module: .disk,
                content: .disk(
                    style: style,
                    read: MetricsFormatter.formatCompactSpeed(snapshot.disk.readBytesPerSec, unit: .bytes),
                    write: MetricsFormatter.formatCompactSpeed(snapshot.disk.writeBytesPerSec, unit: .bytes)
                ),
                alertTier: 0
            )

        case .cpu:
            let style = settings.cpuStyle
            let tier = isPressure ? AlertThresholds.cpuUsage.tier(for: snapshot.cpu.totalRatio) : 0
            let totalPct = snapshot.cpu.totalPercentageInt
            return ModuleRenderModel(
                module: .cpu,
                content: .cpu(
                    style: style,
                    usageText: style == .userSystem ? "" : "\(totalPct)%",
                    userText: style == .userSystem ? "\(snapshot.cpu.userPercentageInt)%" : "",
                    sysText: style == .userSystem ? "\(snapshot.cpu.systemPercentageInt)%" : "",
                    percent: style == .barAndPercent ? totalPct : 0
                ),
                alertTier: tier
            )

        case .cpuTemp:
            let tier = isPressure ? AlertThresholds.cpuTemperature.tier(for: snapshot.cpu.temperatureCelsius) : 0
            return ModuleRenderModel(
                module: .cpuTemp,
                content: .temperature(
                    caption: "CPU T",
                    tempText: MetricsFormatter.formatCompactTemp(snapshot.cpu.temperatureCelsius, unit: settings.tempUnit)
                ),
                alertTier: tier
            )

        case .gpu:
            let style = settings.gpuStyle
            let tier = isPressure && snapshot.gpu.isAvailable ? AlertThresholds.gpuUsage.tier(for: snapshot.gpu.utilizationRatio) : 0
            let pct = snapshot.gpu.isAvailable ? snapshot.gpu.utilizationPercentageInt : 0
            let text = snapshot.gpu.isAvailable ? "\(pct)%" : "--%"
            return ModuleRenderModel(
                module: .gpu,
                content: .gpu(
                    style: style,
                    usageText: text,
                    percent: style == .barAndPercent ? pct : 0
                ),
                alertTier: tier
            )

        case .gpuTemp:
            let tier = isPressure ? AlertThresholds.gpuTemperature.tier(for: snapshot.gpu.temperatureCelsius) : 0
            return ModuleRenderModel(
                module: .gpuTemp,
                content: .temperature(
                    caption: "GPU T",
                    tempText: MetricsFormatter.formatCompactTemp(snapshot.gpu.temperatureCelsius, unit: settings.tempUnit)
                ),
                alertTier: tier
            )

        case .ssdTemp:
            let tier = isPressure ? AlertThresholds.ssdTemperature.tier(for: snapshot.disk.temperatureCelsius) : 0
            return ModuleRenderModel(
                module: .ssdTemp,
                content: .temperature(
                    caption: "SSD",
                    tempText: MetricsFormatter.formatCompactTemp(snapshot.disk.temperatureCelsius, unit: settings.tempUnit)
                ),
                alertTier: tier
            )

        case .batteryTemp:
            let tier = isPressure ? AlertThresholds.batteryTemperature.tier(for: snapshot.battery.temperatureCelsius) : 0
            return ModuleRenderModel(
                module: .batteryTemp,
                content: .temperature(
                    caption: "BAT T",
                    tempText: MetricsFormatter.formatCompactTemp(snapshot.battery.temperatureCelsius, unit: settings.tempUnit)
                ),
                alertTier: tier
            )

        case .memory:
            let tier = isPressure ? snapshot.memory.pressureAlertTier : 0
            // 模型本身就是重绘依据。隐藏的读数不参与格式化和比较，告警始终看原始值。
            let style = settings.memoryStyle
            let percent: Int
            let percentText: String
            let sizeText: String
            let pressureText: String
            switch style {
            case .barUsageAndPressure:
                percent = snapshot.memory.usedPercentageInt
                percentText = "\(percent)%"
                sizeText = MetricsFormatter.formatCompactGB(snapshot.memory.usedBytes)
                pressureText = snapshot.memory.pressureCompactText
            case .barPercentAndBytes:
                percent = snapshot.memory.usedPercentageInt
                percentText = "\(percent)%"
                sizeText = MetricsFormatter.formatCompactGB(snapshot.memory.usedBytes)
                pressureText = ""
            case .barPressureAndBytes:
                percent = snapshot.memory.pressurePercent ?? 0
                percentText = snapshot.memory.pressurePercent.map { "P\($0)%" } ?? "P--%"
                sizeText = MetricsFormatter.formatCompactGB(snapshot.memory.usedBytes)
                pressureText = ""
            case .barPercentAndPressure:
                percent = snapshot.memory.usedPercentageInt
                percentText = "\(percent)%"
                sizeText = snapshot.memory.pressurePercent.map { "P\($0)%" } ?? "P--%"
                pressureText = ""
            case .barAndPercentage, .percentage:
                percent = snapshot.memory.usedPercentageInt
                percentText = "\(percent)%"
                sizeText = ""
                pressureText = ""
            case .pressure:
                percent = snapshot.memory.pressurePercent ?? 0
                percentText = snapshot.memory.pressureCompactText
                sizeText = ""
                pressureText = ""
            case .usedBytes:
                percent = 0
                percentText = ""
                sizeText = MetricsFormatter.formatCompactGB(snapshot.memory.usedBytes)
                pressureText = ""
            }
            return ModuleRenderModel(
                module: .memory,
                content: .memory(
                    style: style,
                    percentText: percentText,
                    sizeText: sizeText,
                    pressureText: pressureText,
                    percent: percent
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
            let style = settings.batteryStyle
            let showPower = style != .iconAndPercent
            let showPercent = style != .powerOnly
            return ModuleRenderModel(
                module: .battery,
                content: .battery(
                    style: style,
                    wattsText: showPower ? MetricsFormatter.formatCompactWatts(bat, acPowerDisplay: settings.acPowerDisplay) : "",
                    percent: showPercent && bat.isPresent ? bat.capacityPercent : 0,
                    isCharging: bat.isPresent && bat.isCharging,
                    isExternal: showPower && bat.isPresent && bat.externalConnected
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
        return drawingImage(modules: modules, model: model, settings: settings, appearance: appearance, canvas: nil)
    }

    private enum Palette {
        case template, dark, light

        @MainActor static var current: Self {
            NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
        }
    }

    private static func drawingImage(
        modules: [MonitorModule], model: SlotRenderModel, settings: DisplaySettings,
        appearance: NSAppearance?, canvas: SlotCanvas?
    ) -> NSImage {
        let width = max(1.0, slotWidth(modules: modules, settings: settings))
        let size = NSSize(width: width, height: barHeight)
        let useDynamicColor = model.modules.contains { $0.alertTier != 0 }
        let explicitAppearance = appearance?.bestMatch(from: [.darkAqua, .aqua]).flatMap { NSAppearance(named: $0) }

        let image = NSImage(size: size, flipped: false) { _ in
            MainActor.assumeIsolated {
                let drawBody: @MainActor () -> Void = {
                    if let canvas, let target = NSGraphicsContext.current?.cgContext,
                       canvas.drawColor(model: model, settings: settings, into: target) { return }
                    draw(model: model, settings: settings, palette: useDynamicColor ? .current : .template)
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

    /// 每个槽位只保留一个画布。告警色由 AppKit 在每次绘制时按实际外观解析。
    @MainActor
    final class SlotRenderer {
        private let modules: [MonitorModule]
        private var lastModel: SlotRenderModel?
        private var lastScale: CGFloat?
        private var lastSettings: DisplaySettings?
        private var canvas: SlotCanvas?

        init(modules: [MonitorModule]) {
            self.modules = modules
        }

        /// 返回 nil 表示可见内容没有变化。多种屏幕比例并存时保留矢量绘制。
        func updatedImage(
            snapshot: MetricsSnapshot, settings: DisplaySettings, scale: CGFloat,
            mixedScales: Bool, force: Bool = false
        ) -> NSImage? {
            let model = makeSlotModel(modules: modules, snapshot: snapshot, settings: settings)
            let rasterScale = mixedScales ? nil : scale
            // 单个模块宽度可能变化，即使整个槽位的总宽度不变。
            if force || lastScale != rasterScale || lastSettings != settings {
                canvas = nil
                lastSettings = settings
            } else if lastModel == model {
                return nil
            }
            lastScale = rasterScale
            lastModel = model

            if let rasterScale {
                if canvas == nil {
                    let size = NSSize(width: slotWidth(modules: modules, settings: settings), height: barHeight)
                    canvas = SlotCanvas(size: size, scale: rasterScale)
                }
                if model.modules.contains(where: { $0.alertTier != 0 }) {
                    return drawingImage(modules: modules, model: model, settings: settings, appearance: nil, canvas: canvas)
                }
                if let image = canvas?.templateImage(model: model, settings: settings) { return image }
            }
            canvas = nil
            return renderSlot(modules: modules, model: model, settings: settings, scale: scale)
        }
    }

    /// 按实际像素大小复用一张 RGB 画布，保留透明度和电池镂空。
    /// 单色时只提交透明度通道，彩色时按当前外观绘制。每份快照独立于后续更新。
    @MainActor
    private final class SlotCanvas {
        private let size: NSSize
        private let graphics: NSGraphicsContext
        private var previous: SlotRenderModel?
        private var lastPalette: Palette?

        init?(size: NSSize, scale: CGFloat) {
            guard size.width > 0, scale == 1 || scale == 2 || scale == 3,
                  let rgb = CGContext(
                    data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                    bitsPerComponent: 8, bytesPerRow: 0, space: deviceRGBColorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
                  ) else { return nil }
            self.size = size
            rgb.scaleBy(x: scale, y: scale)
            graphics = NSGraphicsContext(cgContext: rgb, flipped: false)
        }

        private func update(model: SlotRenderModel, settings: DisplaySettings, palette: Palette) {
            if palette != lastPalette {
                graphics.cgContext.clear(CGRect(origin: .zero, size: size))
                previous = nil
                lastPalette = palette
            }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphics
            draw(model: model, settings: settings, palette: palette, previous: previous)
            NSGraphicsContext.restoreGraphicsState()
            previous = model
        }

        func drawColor(model: SlotRenderModel, settings: DisplaySettings, into target: CGContext) -> Bool {
            let rgb = graphics.cgContext
            guard target.width == rgb.width, target.height == rgb.height else { return false }
            update(model: model, settings: settings, palette: .current)
            guard let frame = rgb.makeImage() else { return false }
            target.draw(frame, in: CGRect(origin: .zero, size: size))
            return true
        }

        func templateImage(model: SlotRenderModel, settings: DisplaySettings) -> NSImage? {
            update(model: model, settings: settings, palette: .template)

            let rgb = graphics.cgContext
            guard let pixels = rgb.data else { return nil }
            let width = rgb.width
            let height = rgb.height
            let h = vImagePixelCount(height), w = vImagePixelCount(width)
            // 每帧独立分配不可变像素缓冲，避免共享可变缓冲覆盖此前已返回的 NSImage 帧。
            var alphaData = Data(count: width * height)
            let status = alphaData.withUnsafeMutableBytes { outBuf -> vImage_Error in
                guard let output = outBuf.baseAddress else { return kvImageMemoryAllocationError }
                // 上面的 little-endian premultipliedFirst 以 BGRA 存放，直接抽取第 4 字节。
                var source = vImage_Buffer(data: pixels, height: h, width: w, rowBytes: rgb.bytesPerRow)
                var result = vImage_Buffer(data: output, height: h, width: w, rowBytes: width)
                return vImageExtractChannel_ARGB8888(&source, &result, 3, vImage_Flags(kvImageDoNotTile))
            }
            guard status == kvImageNoError,
                  let provider = CGDataProvider(data: alphaData as CFData),
                  let alpha = CGImage(
                    width: width, height: height,
                    bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                    space: deviceGrayColorSpace,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.alphaOnly.rawValue),
                    provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
                  ) else { return nil }
            let image = NSImage(cgImage: alpha, size: size)
            image.isTemplate = true
            return image
        }
    }

    private static func draw(
        model: SlotRenderModel, settings: DisplaySettings,
        palette: Palette, previous: SlotRenderModel? = nil
    ) {
        let isDark = palette == .dark
        let useDynamicColor = palette != .template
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
            x += w + moduleGap
            if let previous {
                // 同一帧的菜单栏副本可能使用不同的系统强调色。告警项需重新解析颜色。
                guard modModel.alertTier != 0 || previous.modules[index] != modModel else { continue }
                // 静态标题和箭头只画一次。配色、模块宽度或布局变化时会整体重建。
                let dirty: NSRect
                var drawStatic = false
                switch modModel.content {
                case .cpu(style: .compact, _, _, _, _),
                     .gpu(style: .compact, _, _),
                     .temperature,
                     .network(style: .downOnly, _, _, _),
                     .disk(style: .combined, _, _):
                    dirty = rect.divided(atDistance: barHeight / 2, from: .minYEdge).slice
                case .network(style: .upDown, _, _, _):
                    dirty = rect.divided(atDistance: networkArrowWidth, from: .minXEdge).remainder
                default:
                    // 两侧多擦除 1pt，覆盖电池外框与竖条边缘。
                    dirty = rect.insetBy(dx: -1, dy: 0)
                    drawStatic = true
                }
                NSGraphicsContext.current?.cgContext.clear(dirty)
                let accentColor = accentColor(for: modModel.alertTier, fallback: primaryColor)
                drawModuleContent(
                    modModel,
                    in: rect,
                    drawStatic: drawStatic,
                    useDynamicColor: useDynamicColor,
                    isDark: isDark,
                    primaryColor: primaryColor,
                    secondaryColor: secondaryColor,
                    trackColor: trackColor,
                    accentColor: accentColor
                )
            } else {
                let accentColor = accentColor(for: modModel.alertTier, fallback: primaryColor)
                drawModuleContent(
                    modModel,
                    in: rect,
                    drawStatic: true,
                    useDynamicColor: useDynamicColor,
                    isDark: isDark,
                    primaryColor: primaryColor,
                    secondaryColor: secondaryColor,
                    trackColor: trackColor,
                    accentColor: accentColor
                )
            }

            if previous == nil && index < model.modules.count - 1 {
                let dividerW: CGFloat = 0.75
                let dividerX = rect.maxX + (moduleGap - dividerW) / 2.0
                dividerColor.setFill()
                NSBezierPath(rect: NSRect(x: dividerX, y: 4.5, width: dividerW, height: 13.0)).fill()
            }
        }
    }

    private static func drawModuleContent(
        _ modModel: ModuleRenderModel,
        in rect: NSRect,
        drawStatic: Bool,
        useDynamicColor: Bool,
        isDark: Bool,
        primaryColor: NSColor,
        secondaryColor: NSColor,
        trackColor: NSColor,
        accentColor: NSColor
    ) {
        switch modModel.content {
        case let .network(style, up, down, _):
            switch style {
            case .upDown:
                drawDualSpeedBlock(
                    in: rect,
                    topLabel: "↑", topValue: up,
                    bottomLabel: "↓", bottomValue: down,
                    labelFont: arrowFont, labelWidth: networkArrowWidth, drawLabels: drawStatic,
                    primaryColor: primaryColor, labelColor: secondaryColor
                )
            case .downOnly:
                if drawStatic {
                    drawLine("NET", font: captionFont, color: secondaryColor,
                             in: NSRect(x: rect.minX, y: 11.4, width: rect.width, height: 9.0), align: .center)
                }
                drawLine(down, font: speedFont, color: primaryColor,
                         in: NSRect(x: rect.minX, y: 1.0, width: rect.width, height: 10.5), align: .center)
            }

        case let .disk(style, read, write):
            switch style {
            case .readWrite:
                drawDualSpeedBlock(
                    in: rect,
                    topLabel: "R", topValue: read,
                    bottomLabel: "W", bottomValue: write,
                    labelFont: captionFont, labelWidth: 7.5, drawLabels: drawStatic,
                    primaryColor: primaryColor, labelColor: secondaryColor
                )
            case .combined:
                if drawStatic {
                    drawLine("DISK", font: captionFont, color: secondaryColor,
                             in: NSRect(x: rect.minX, y: 11.4, width: rect.width, height: 9.0), align: .center)
                }
                drawLine(read, font: speedFont, color: primaryColor,
                         in: NSRect(x: rect.minX, y: 1.0, width: rect.width, height: 10.5), align: .center)
            }

        case let .cpu(style, usageText, userText, sysText, percent):
            drawCPUBlock(
                in: rect,
                style: style,
                usageText: usageText,
                userText: userText,
                sysText: sysText,
                percent: percent,
                drawStatic: drawStatic,
                captionColor: secondaryColor,
                trackColor: trackColor,
                accentColor: accentColor
            )

        case let .gpu(style, usageText, percent):
            drawGPUBlock(
                in: rect,
                style: style,
                usageText: usageText,
                percent: percent,
                drawStatic: drawStatic,
                captionColor: secondaryColor,
                trackColor: trackColor,
                accentColor: accentColor
            )

        case let .temperature(caption, tempText):
            if drawStatic {
                drawLine(caption, font: captionFont, color: secondaryColor,
                         in: NSRect(x: rect.minX, y: 11.4, width: rect.width, height: 9.0), align: .center)
            }
            drawLine(tempText, font: valueFont, color: accentColor,
                     in: NSRect(x: rect.minX, y: 1.0, width: rect.width, height: 10.5), align: .center)

        case let .memory(style, percentText, sizeText, pressureText, percent):
            drawMemoryBlock(
                in: rect,
                style: style,
                percentText: percentText,
                sizeText: sizeText,
                pressureText: pressureText,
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
    }

    // MARK: - 颜色与文本缓存

    static func accentColor(for alertTier: Int, fallback: NSColor) -> NSColor {
        switch alertTier {
        case 4: return .systemGreen
        case 3: return .systemRed
        case 2: return .systemOrange
        case 1: return amberWarningColor
        default: return fallback
        }
    }

    static func textAttributes(font: NSFont, color: NSColor) -> [NSAttributedString.Key: Any] {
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

    static func measureAttributes(font: NSFont) -> [NSAttributedString.Key: Any] {
        let key = ObjectIdentifier(font)
        if let cached = measureAttrCache[key] {
            return cached
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        measureAttrCache[key] = attrs
        return attrs
    }

    static func strokeAttributes(font: NSFont) -> [NSAttributedString.Key: Any] {
        let key = ObjectIdentifier(font)
        if let cached = strokeAttrCache[key] {
            return cached
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .strokeColor: NSColor.black,
            .strokeWidth: 16.0
        ]
        strokeAttrCache[key] = attrs
        return attrs
    }
}
