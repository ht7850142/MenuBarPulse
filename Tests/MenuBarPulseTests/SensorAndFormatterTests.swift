import AppKit
import Testing
@testable import MenuBarPulse

@Test func smcTempKeyClassificationAndEvenSampling() {
    #expect(SystemMetricsSampler.classifySMCTempKey("Te04") == .cpuECore)
    #expect(SystemMetricsSampler.classifySMCTempKey("Te0R") == .cpuECore)
    #expect(SystemMetricsSampler.classifySMCTempKey("Tp00") == .cpuPCore)
    #expect(SystemMetricsSampler.classifySMCTempKey("Tp1E") == .cpuPCore)
    #expect(SystemMetricsSampler.classifySMCTempKey("Tc0a") == .cpuPCore)
    #expect(SystemMetricsSampler.classifySMCTempKey("Tg0j") == .gpu)
    #expect(SystemMetricsSampler.classifySMCTempKey("Tg1s") == .gpu)

    // Non-core / PMIC / peripheral sensors must be rejected
    #expect(SystemMetricsSampler.classifySMCTempKey("TPD0") == nil)
    #expect(SystemMetricsSampler.classifySMCTempKey("TRD0") == nil)
    #expect(SystemMetricsSampler.classifySMCTempKey("TCHP") == nil)
    #expect(SystemMetricsSampler.classifySMCTempKey("TCMb") == nil)
    #expect(SystemMetricsSampler.classifySMCTempKey("Ts0P") == nil)
    #expect(SystemMetricsSampler.classifySMCTempKey("TG0B") == nil)
    #expect(SystemMetricsSampler.classifySMCTempKey("TH0x") == nil)
    #expect(SystemMetricsSampler.classifySMCTempKey("TB0T") == nil)
    #expect(SystemMetricsSampler.classifySMCTempKey("Tp0") == nil)

    let items = Array(0 ..< 14)
    #expect(SystemMetricsSampler.selectEvenlySpaced(items, limit: 0).isEmpty)
    #expect(SystemMetricsSampler.selectEvenlySpaced([1, 2, 3], limit: 6) == [1, 2, 3])
    #expect(SystemMetricsSampler.selectEvenlySpaced(items, limit: 6) == [0, 2, 4, 7, 9, 11])

    // Direct zero-alloc UInt32 fourCC helper must match string classification identically
    func fourCC(_ s: String) -> UInt32 { s.utf8.reduce(0) { ($0 << 8) | UInt32($1) } }
    for key in ["Te04", "Te0R", "Tp00", "Tp1E", "Tc0a", "Tg0j", "Tg1s", "TPD0", "TRD0", "TCHP", "TCMb", "Ts0P", "TG0B", "TH0x", "TB0T"] {
        #expect(SystemMetricsSampler.classifySMCTempKeyCode(fourCC(key)) == SystemMetricsSampler.classifySMCTempKey(key))
    }
}

@Test func uptimeAndStorageFormatting() {
    let prevLang = L10n.currentLanguage
    defer { L10n.setLanguage(prevLang) }
    L10n.setLanguage(.en)

    #expect(MetricsFormatter.formatUptime(12) == "1m")
    #expect(MetricsFormatter.formatUptime(42 * 60) == "42m")
    #expect(MetricsFormatter.formatUptime(3 * 3600 + 18 * 60) == "3h 18m")
    #expect(MetricsFormatter.formatUptime(2 * 86_400 + 5 * 3600 + 10 * 60) == "2d 5h")

    for lang: AppLanguage in [.en, .zhHans, .zhHant, .ja] {
        L10n.setLanguage(lang)
        #expect(!MetricsFormatter.formatUptime(3 * 86_400 + 4 * 3600).isEmpty)
        #expect(!MetricsFormatter.formatUptime(5 * 3600 + 20 * 60).isEmpty)
        #expect(!MetricsFormatter.formatUptime(15 * 60).isEmpty)
    }

    #expect(MetricsFormatter.formatStorageGB(42_500_000_000) == "42.5 GB")
    #expect(MetricsFormatter.formatStorageGB(363_249_132_703) == "363 GB")
    #expect(MetricsFormatter.formatStorageGB(494_332_366_848) == "494 GB")
    #expect(MetricsFormatter.formatStorageGB(1_520_000_000_000) == "1.52 TB")
}

@Test func desktopBatterySnapshotPreservesSystemWatts() {
    let desktop = BatterySnapshot(
        isPresent: false,
        watts: 0,
        systemWatts: 18.5,
        isCharging: false,
        externalConnected: false,
        fullyCharged: false,
        capacityPercent: 0,
        timeRemainingMinutes: nil,
        cycleCount: 0,
        adapterWatts: 0
    )
    #expect(!desktop.isPresent)
    #expect(desktop.systemWatts == 18.5)
}

@Test func cpuPerCoreRatiosSkippedWhenDetailsDisabledAndReadyImmediatelyOnOpen() {
    let sampler = SystemMetricsSampler()
    let t1 = sampler.sampleCPU(includeLoad: true, includeTemp: false, includeDetails: false, forceSlow: false, now: 1.0)
    #expect(t1.perCoreRatios.isEmpty)

    let t2 = sampler.sampleCPU(includeLoad: true, includeTemp: false, includeDetails: false, forceSlow: false, now: 2.0)
    #expect(t2.perCoreRatios.isEmpty)

    let t3 = sampler.sampleCPU(includeLoad: true, includeTemp: false, includeDetails: true, forceSlow: false, now: 3.0)
    #expect(!t3.perCoreRatios.isEmpty)
    #expect(t3.perCoreRatios.allSatisfy { $0.isFinite && (0.0...1.0).contains($0) })

    let t4 = sampler.sampleCPU(includeLoad: false, includeTemp: false, includeDetails: true, forceSlow: false, now: 4.0)
    #expect(t4.perCoreRatios.isEmpty)
}

@Test @MainActor func lineCacheGenerationRotationKeepsHotEntries() throws {
    let savedLine = MonitorStatusRenderer.lineCache
    let savedWarm = MonitorStatusRenderer.warmLineCache
    let savedStroke = MonitorStatusRenderer.strokeAttrCache
    defer {
        MonitorStatusRenderer.lineCache = savedLine
        MonitorStatusRenderer.warmLineCache = savedWarm
        MonitorStatusRenderer.strokeAttrCache = savedStroke
    }

    MonitorStatusRenderer.lineCache.removeAll()
    MonitorStatusRenderer.warmLineCache.removeAll()
    MonitorStatusRenderer.strokeAttrCache.removeAll()

    let font = MonitorStatusRenderer.captionFont
    let color = MonitorStatusRenderer.templatePrimaryColor
    let hotKey = MonitorStatusRenderer.LineKey(
        text: "CPU",
        attributes: .init(fontID: ObjectIdentifier(font), colorID: ObjectIdentifier(color))
    )
    let rect = NSRect(x: 0, y: 0, width: 40, height: 12)
    let canvas = NSImage(size: rect.size)
    canvas.lockFocus()
    MonitorStatusRenderer.drawLine("CPU", font: font, color: color, in: rect, align: .center)
    let originalEntry = try #require(MonitorStatusRenderer.lineCache[hotKey])

    let churnCount = MonitorStatusRenderer.maxAttrCacheEntries + 10
    for i in 0 ..< churnCount {
        MonitorStatusRenderer.drawLine("\(i)K", font: font, color: color, in: rect, align: .right)
        if i == MonitorStatusRenderer.maxAttrCacheEntries / 2 {
            MonitorStatusRenderer.drawLine("CPU", font: font, color: color, in: rect, align: .center)
        }
    }
    // After rotation, "CPU" survives in warmLineCache and promotes back into lineCache without rebuilding.
    #expect(MonitorStatusRenderer.lineCache[hotKey] != nil || MonitorStatusRenderer.warmLineCache[hotKey] != nil)
    MonitorStatusRenderer.drawLine("CPU", font: font, color: color, in: rect, align: .center)
    canvas.unlockFocus()

    let promotedEntry = try #require(MonitorStatusRenderer.lineCache[hotKey])
    #expect(promotedEntry.0 === originalEntry.0)
    #expect(MonitorStatusRenderer.lineCache.count <= MonitorStatusRenderer.maxAttrCacheEntries)
    #expect(MonitorStatusRenderer.warmLineCache.count <= MonitorStatusRenderer.maxAttrCacheEntries)

    let strokeFont = MonitorStatusRenderer.innerBatteryFont
    let strokeAttrs = MonitorStatusRenderer.strokeAttributes(font: strokeFont)
    #expect(MonitorStatusRenderer.strokeAttrCache.count == 1)
    #expect((strokeAttrs[.strokeWidth] as? Double) == 16.0)
    #expect((strokeAttrs[.font] as? NSFont) === strokeFont)
    let strokeAttrsAgain = MonitorStatusRenderer.strokeAttributes(font: strokeFont)
    #expect((strokeAttrsAgain[.font] as? NSFont) === strokeFont)
}

@Test @MainActor func globalHotKeyDeinitSafety() {
    let hotKey = GlobalHotKey()
    #expect(!hotKey.isEnabled)
    hotKey.invalidate()
    hotKey.invalidate()
    do {
        let ephemeral = GlobalHotKey()
        #expect(!ephemeral.isEnabled)
    }
}

@Test func acIdleCompactWattsShowsSystemPowerWithFallbacks() {
    func bat(
        watts: Double = 0,
        systemWatts: Double? = nil,
        dcInWatts: Double? = nil,
        isCharging: Bool = false,
        external: Bool = true,
        full: Bool = false
    ) -> BatterySnapshot {
        BatterySnapshot(
            isPresent: true,
            watts: watts,
            systemWatts: systemWatts,
            isCharging: isCharging,
            externalConnected: external,
            fullyCharged: full,
            capacityPercent: full ? 100 : 80,
            timeRemainingMinutes: nil,
            cycleCount: 3,
            adapterWatts: external ? 60 : 0,
            dcInWatts: dcInWatts
        )
    }

    #expect(MetricsFormatter.formatCompactWatts(bat(systemWatts: 6.36, dcInWatts: 10.12)) == "6.4W")
    #expect(MetricsFormatter.formatCompactWatts(bat(systemWatts: 14.43)) == "14W")
    #expect(MetricsFormatter.formatCompactWatts(bat(systemWatts: 9.96)) == "10W")
    #expect(MetricsFormatter.formatCompactWatts(bat(systemWatts: nil, dcInWatts: 11.58)) == "12W")
    #expect(MetricsFormatter.formatCompactWatts(bat(full: false)) == L10n.tr("battery.hold"))
    #expect(MetricsFormatter.formatCompactWatts(bat(full: true)) == L10n.tr("battery.full"))
    #expect(MetricsFormatter.formatCompactWatts(bat(watts: 38.2, systemWatts: 14.0, isCharging: true)) == "+38W")
    #expect(MetricsFormatter.formatCompactWatts(bat(watts: -8.34, systemWatts: 8.5, external: false)) == "-8.3W")
    #expect(MetricsFormatter.formatCompactWatts(bat(watts: -4.2, systemWatts: 34.0, isCharging: false, external: true)) == "-4.2W")

    // Configurable AC idle display modes
    let acBoth = bat(systemWatts: 6.36, dcInWatts: 10.12)
    #expect(MetricsFormatter.formatCompactWatts(acBoth, acPowerDisplay: .systemWatts) == "6.4W")
    #expect(MetricsFormatter.formatCompactWatts(acBoth, acPowerDisplay: .dcInWatts) == "10W")
    #expect(MetricsFormatter.formatCompactWatts(acBoth, acPowerDisplay: .statusText) == L10n.tr("battery.hold"))
    #expect(MetricsFormatter.formatCompactWatts(bat(systemWatts: 6.36, dcInWatts: 10.12, full: true), acPowerDisplay: .statusText) == L10n.tr("battery.full"))
    #expect(MetricsFormatter.formatCompactWatts(bat(systemWatts: 7.4, dcInWatts: nil), acPowerDisplay: .dcInWatts) == "7.4W")
}

@Test @MainActor func monitorModuleSpecCompletenessAndDefaults() throws {
    let prefKeys = MonitorModule.allCases.map(\.spec.prefKey)
    #expect(Set(prefKeys).count == MonitorModule.allCases.count)
    for module in MonitorModule.allCases {
        let meta = module.spec
        #expect(meta.module == module)
        #expect(!meta.prefKey.isEmpty)
        #expect(L10n.tr(meta.titleKey) != meta.titleKey)
    }

    let suite = "local.MenuBarPulse.spec." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = PreferencesStore(defaults: defaults, hasBattery: true)
    #expect(prefs.settings.usesDefaultMonitors)
    for module in MonitorModule.allCases {
        #expect(prefs.settings[keyPath: module.spec.visibility] == module.spec.defaultEnabled)
    }
    prefs.settings.showDiskIO = true
    prefs.settings.showGPU = true
    #expect(!prefs.settings.usesDefaultMonitors)
    prefs.settings.restoreDefaultMonitors()
    #expect(prefs.settings.usesDefaultMonitors)
}

@Test @MainActor func perModuleStylesPreferencesAndIncrementalParity() throws {
    let suite = "local.MenuBarPulse.styles." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let prefs = PreferencesStore(defaults: defaults, hasBattery: true)
    #expect(prefs.settings.acPowerDisplay == .systemWatts)
    #expect(prefs.settings.cpuStyle == .compact)
    #expect(prefs.settings.gpuStyle == .compact)
    #expect(prefs.settings.networkStyle == .upDown)
    #expect(prefs.settings.diskStyle == .readWrite)
    #expect(prefs.settings.antiHideMode == .off)

    // Verify persistence and nil origin removal
    prefs.settings.acPowerDisplay = .dcInWatts
    prefs.settings.cpuStyle = .userSystem
    prefs.settings.gpuStyle = .barAndPercent
    prefs.settings.networkStyle = .downOnly
    prefs.settings.diskStyle = .combined
    prefs.settings.antiHideMode = .autoFloat
    prefs.settings.floatingOriginX = 1120.5
    prefs.settings.floatingOriginY = 890.0
    prefs.save()

    let restored = PreferencesStore(defaults: defaults, hasBattery: true)
    #expect(restored.settings.acPowerDisplay == .dcInWatts)
    #expect(restored.settings.cpuStyle == .userSystem)
    #expect(restored.settings.gpuStyle == .barAndPercent)
    #expect(restored.settings.networkStyle == .downOnly)
    #expect(restored.settings.diskStyle == .combined)
    #expect(restored.settings.antiHideMode == .autoFloat)
    #expect(restored.settings.floatingOriginX == 1120.5)
    #expect(restored.settings.floatingOriginY == 890.0)

    restored.settings.floatingOriginX = nil
    restored.settings.floatingOriginY = nil
    restored.save()
    #expect(defaults.object(forKey: "mbp.floatingOriginX") == nil)
    #expect(defaults.object(forKey: "mbp.floatingOriginY") == nil)

    // Verify v5 -> v6 migration preserves existing values
    defaults.set(5, forKey: "mbp.prefsVersion")
    defaults.set(MemoryStyle.barPercentAndBytes.rawValue, forKey: "mbp.memoryStyle")
    let migrated = PreferencesStore(defaults: defaults, hasBattery: true)
    #expect(migrated.settings.memoryStyle == .barPercentAndBytes)
    #expect(migrated.settings.cpuStyle == .userSystem)
    #expect(defaults.integer(forKey: "mbp.prefsVersion") == 6)

    // Width checks
    var s = prefs.settings
    s.appearanceStyle = .monochrome
    s.networkStyle = .downOnly
    s.diskStyle = .combined
    s.cpuStyle = .barAndPercent
    s.gpuStyle = .barAndPercent
    #expect(MonitorStatusRenderer.moduleContentWidth(.network, settings: s) == 28.0)
    #expect(MonitorStatusRenderer.moduleContentWidth(.disk, settings: s) == 29.0)
    #expect(MonitorStatusRenderer.moduleContentWidth(.cpu, settings: s) == 31.0)
    #expect(MonitorStatusRenderer.moduleContentWidth(.gpu, settings: s) == 31.0)
    s.cpuStyle = .userSystem
    #expect(MonitorStatusRenderer.moduleContentWidth(.cpu, settings: s) == 32.0)

    // Pixel-exact incremental parity across all new styles
    func pixels(_ image: NSImage, scale: CGFloat) throws -> Data {
        let w = Int(image.size.width * scale)
        let h = Int(image.size.height * scale)
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: w * 4, bitsPerPixel: 32
        ))
        rep.size = image.size
        let ctx = try #require(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = ctx
        let rect = NSRect(origin: .zero, size: image.size)
        ctx.cgContext.clear(rect)
        image.draw(in: rect)
        ctx.flushGraphics()
        return Data(bytes: try #require(rep.bitmapData), count: rep.bytesPerRow * h)
    }

    let modules: [MonitorModule] = [.network, .disk, .cpu, .gpu]
    let renderer = MonitorStatusRenderer.SlotRenderer(modules: modules)
    let styleCombos: [(NetworkStyle, DiskStyle, CPUStyle, GPUStyle)] = [
        (.downOnly, .combined, .barAndPercent, .barAndPercent),
        (.upDown, .readWrite, .userSystem, .compact)
    ]
    for (ns, ds, cs, gs) in styleCombos {
        s.networkStyle = ns
        s.diskStyle = ds
        s.cpuStyle = cs
        s.gpuStyle = gs
        for pct in [12, 85] {
            let snap = MetricsSnapshot(
                cpu: CPUSnapshot(totalRatio: Double(pct) / 100.0, userRatio: Double(pct) * 0.7 / 100.0, systemRatio: Double(pct) * 0.3 / 100.0, temperatureCelsius: 45, peakTemperatureCelsius: 50, sensorCount: 10),
                memory: .empty,
                network: NetworkSnapshot(uploadBytesPerSec: Double(pct) * 1024, downloadBytesPerSec: Double(pct) * 4096, sessionUploadBytes: 0, sessionDownloadBytes: 0, activeInterfaces: ["en0"]),
                disk: DiskIOSnapshot(readBytesPerSec: Double(pct) * 8192, writeBytesPerSec: Double(pct) * 2048, sessionReadBytes: 0, sessionWriteBytes: 0),
                battery: .empty,
                gpu: GPUSnapshot(isAvailable: true, utilizationRatio: Double(pct) / 100.0, rendererRatio: 0.2, tilerRatio: 0.1, inUseMemoryBytes: nil, modelName: "M5")
            )
            let frame = try #require(renderer.updatedImage(snapshot: snap, settings: s, scale: 2, mixedScales: false))
            let model = MonitorStatusRenderer.makeSlotModel(modules: modules, snapshot: snap, settings: s)
            let full = MonitorStatusRenderer.renderSlot(modules: modules, model: model, settings: s, scale: 2)
            #expect(try pixels(frame, scale: 2) == pixels(full, scale: 2))
        }
    }
}

@Test func statusItemClippingAndFloatingClamp() {
    let screen = NSRect(x: 0, y: 0, width: 1470, height: 956)
    let auxRight = NSRect(x: 824.5, y: 924, width: 645.5, height: 32)

    // Visible inside auxiliaryTopRightArea -> not clipped
    #expect(!MonitorBarController.isStatusItemClipped(
        frame: NSRect(x: 1100, y: 924, width: 222, height: 32),
        isVisible: true, isOccluded: false, screenFrame: screen, auxiliaryTopRight: auxRight
    ))
    // Hidden / occluded / zero-width / offscreen -> clipped
    #expect(MonitorBarController.isStatusItemClipped(
        frame: NSRect(x: 1100, y: 924, width: 222, height: 32),
        isVisible: false, isOccluded: false, screenFrame: screen, auxiliaryTopRight: auxRight
    ))
    #expect(MonitorBarController.isStatusItemClipped(
        frame: NSRect(x: 1100, y: 924, width: 222, height: 32),
        isVisible: true, isOccluded: true, screenFrame: screen, auxiliaryTopRight: auxRight
    ))
    #expect(MonitorBarController.isStatusItemClipped(
        frame: NSRect(x: 1100, y: 924, width: 0, height: 32),
        isVisible: true, isOccluded: false, screenFrame: screen, auxiliaryTopRight: auxRight
    ))
    #expect(MonitorBarController.isStatusItemClipped(
        frame: NSRect(x: 2000, y: 924, width: 222, height: 32),
        isVisible: true, isOccluded: false, screenFrame: screen, auxiliaryTopRight: auxRight
    ))
    // Pushed behind notch -> clipped
    #expect(MonitorBarController.isStatusItemClipped(
        frame: NSRect(x: 780, y: 924, width: 222, height: 32),
        isVisible: true, isOccluded: false, screenFrame: screen, auxiliaryTopRight: auxRight
    ))
    // Non-notched display -> not clipped if visible on screen
    #expect(!MonitorBarController.isStatusItemClipped(
        frame: NSRect(x: 780, y: 924, width: 222, height: 32),
        isVisible: true, isOccluded: false, screenFrame: screen, auxiliaryTopRight: nil
    ))

    // Floating origin clamping
    let size = NSSize(width: 234, height: 26)
    #expect(FloatingMonitorPanelController.clampedOrigin(CGPoint(x: -50, y: 2000), size: size, in: screen) == CGPoint(x: 0, y: 930))
    #expect(FloatingMonitorPanelController.clampedOrigin(CGPoint(x: 2000, y: -10), size: size, in: screen) == CGPoint(x: 1236, y: 0))
    #expect(FloatingMonitorPanelController.clampedOrigin(CGPoint(x: 500, y: 500), size: size, in: screen) == CGPoint(x: 500, y: 500))
}
