import AppKit
import Foundation

if CommandLine.arguments.contains("--probe") {
    let sampler = SystemMetricsSampler()
    let first = sampler.sample(mask: .all)
    Thread.sleep(forTimeInterval: 1.0)
    let second = sampler.sample(mask: .all)
    let top = SystemMetricsSampler.sampleTopProcesses()

    let cpu = second.cpu
    let gpu = second.gpu
    let mem = second.memory
    let net = second.network
    let disk = second.disk
    let bat = second.battery

    let avgTemp = cpu.temperatureCelsius.map { String(format: "%.1f", $0) } ?? "nil"
    let peakTemp = cpu.peakTemperatureCelsius.map { String(format: "%.1f", $0) } ?? "nil"

    print(String(
        format: "CPU: total=%d%% user=%d%% sys=%d%% cores=%d tempAvg=%@C tempPeak=%@C sensors=%d",
        cpu.totalPercentageInt,
        cpu.userPercentageInt,
        cpu.systemPercentageInt,
        cpu.perCoreRatios.count,
        avgTemp,
        peakTemp,
        cpu.sensorCount
    ))
    let gpuMemStr = gpu.inUseMemoryBytes.map(MetricsFormatter.formatCompactGB) ?? "nil"
    let gpuTempStr = gpu.temperatureCelsius.map { String(format: "%.1fC", $0) } ?? "nil"
    print(String(
        format: "GPU: avail=%@ util=%d%% renderer=%d%% tiler=%d%% temp=%@ inUse=%@ model=%@",
        gpu.isAvailable ? "true" : "false",
        gpu.utilizationPercentageInt,
        Int((gpu.rendererRatio * 100).rounded()),
        Int((gpu.tilerRatio * 100).rounded()),
        gpuTempStr,
        gpuMemStr,
        gpu.modelName ?? "nil"
    ))
    print(String(
        format: "Memory: used=%llu (%d%%) total=%llu app=%llu wired=%llu compressed=%llu cached=%llu swapUsed=%llu swapTotal=%llu pressure=%d(%@)",
        mem.usedBytes,
        mem.usedPercentageInt,
        mem.totalBytes,
        mem.appBytes,
        mem.wiredBytes,
        mem.compressedBytes,
        mem.cachedBytes,
        mem.swapUsedBytes,
        mem.swapTotalBytes,
        mem.pressureLevel,
        mem.pressureBadgeText
    ))
    print(String(
        format: "Network: primary=%@ ip=%@ interfaces=[%@] down=%.1f B/s up=%.1f B/s firstSampleInterfaces=[%@]",
        net.primaryInterface ?? "nil",
        net.localIPv4 ?? "nil",
        net.activeInterfaces.joined(separator: ","),
        net.downloadBytesPerSec,
        net.uploadBytesPerSec,
        first.network.activeInterfaces.joined(separator: ",")
    ))
    let diskTempStr = disk.temperatureCelsius.map { String(format: "%.1fC", $0) } ?? "nil"
    print(String(
        format: "DiskIO: read=%.1f B/s write=%.1f B/s temp=%@",
        disk.readBytesPerSec,
        disk.writeBytesPerSec,
        diskTempStr
    ))
    let sysWStr = bat.systemWatts.map { String(format: "%.2fW", $0) } ?? "nil"
    let healthStr = bat.healthPercent.map { "\($0)%" } ?? "nil"
    let batTempStr = bat.temperatureCelsius.map { String(format: "%.1fC", $0) } ?? "nil"
    print(String(
        format: "Battery: present=%@ cap=%d%% health=%@ temp=%@ watts=%.2fW sysW=%@ chg=%@ ext=%@ time=%@m cyc=%d",
        bat.isPresent ? "true" : "false",
        bat.capacityPercent,
        healthStr,
        batTempStr,
        bat.watts,
        sysWStr,
        bat.isCharging ? "true" : "false",
        bat.externalConnected ? "true" : "false",
        bat.timeRemainingMinutes.map(String.init) ?? "nil",
        bat.cycleCount
    ))
    let topCPUStr = top.topCPU.map { String(format: "%@(%.1f%%)", $0.name, $0.cpuPercent) }.joined(separator: ", ")
    let topMemStr = top.topMemory.map { "\($0.name)(\(MetricsFormatter.formatCompactGB($0.memoryBytes)))" }.joined(separator: ", ")
    print("TopCPU: [\(topCPUStr)]")
    print("TopMemory: [\(topMemStr)]")
    exit(0)
}

#if DEBUG
if let flagIndex = CommandLine.arguments.firstIndex(of: "--render-png") {
    let outPath = CommandLine.arguments.count > flagIndex + 1
        ? CommandLine.arguments[flagIndex + 1]
        : "menubar-preview.png"

    MainActor.assumeIsolated {
        let prefs = PreferencesStore()
        let sampler = SystemMetricsSampler()
        _ = sampler.sample(mask: .all)
        Thread.sleep(forTimeInterval: 1.0)
        let live = sampler.sample(mask: .all)

        func makeSnap(
            cpuPct: Double = live.cpu.totalRatio,
            tempC: Double? = live.cpu.temperatureCelsius,
            memPct: Double = live.memory.usedRatio,
            pressureLevel: Int = 1,
            pressurePercent: Int? = live.memory.pressurePercent,
            memBytes: UInt64 = live.memory.usedBytes,
            up: Double = live.network.uploadBytesPerSec,
            down: Double = live.network.downloadBytesPerSec,
            batPct: Int,
            watts: Double,
            charging: Bool,
            external: Bool,
            full: Bool = false
        ) -> MetricsSnapshot {
            let cpuSnap = CPUSnapshot(
                totalRatio: cpuPct,
                userRatio: cpuPct * 0.7,
                systemRatio: cpuPct * 0.3,
                temperatureCelsius: tempC,
                peakTemperatureCelsius: tempC,
                sensorCount: live.cpu.sensorCount
            )
            let memTotal = memPct > 0
                ? max(memBytes, UInt64(Double(memBytes) / memPct))
                : max(live.memory.totalBytes, memBytes)
            let memSnap = MemorySnapshot(
                totalBytes: memTotal,
                appBytes: live.memory.appBytes,
                wiredBytes: live.memory.wiredBytes,
                compressedBytes: live.memory.compressedBytes,
                cachedBytes: live.memory.cachedBytes,
                usedBytes: memBytes,
                pressureLevel: pressureLevel,
                pressurePercent: pressurePercent
            )
            let netSnap = NetworkSnapshot(
                uploadBytesPerSec: up,
                downloadBytesPerSec: down,
                sessionUploadBytes: live.network.sessionUploadBytes,
                sessionDownloadBytes: live.network.sessionDownloadBytes,
                activeInterfaces: live.network.activeInterfaces
            )
            let batSnap = BatterySnapshot(
                isPresent: true,
                watts: watts,
                systemWatts: nil,
                isCharging: charging,
                externalConnected: external,
                fullyCharged: full,
                capacityPercent: batPct,
                timeRemainingMinutes: nil,
                cycleCount: 0,
                adapterWatts: 0
            )
            return MetricsSnapshot(cpu: cpuSnap, memory: memSnap, network: netSnap, disk: live.disk, battery: batSnap)
        }

        let stressSnap = makeSnap(
            cpuPct: 1.0,
            tempC: 100.0,
            memPct: 0.99,
            pressurePercent: 100,
            memBytes: UInt64(99.9 * 1_073_741_824.0),
            up: 99.9 * 1024.0 * 1024.0,
            down: 99.9 * 1024.0 * 1024.0,
            batPct: 100,
            watts: 100.0,
            charging: true,
            external: true
        )

        let scenarios: [(MetricsSnapshot, AppearanceStyle, String)] = [
            (live, .pressureColor, "live"),
            (makeSnap(cpuPct: 0.62, tempC: 68.0, memPct: 0.70, pressureLevel: 2, pressurePercent: 72, batPct: 25, watts: -7.8, charging: false, external: false), .pressureColor, "yellow-25%"),
            (makeSnap(cpuPct: 0.82, tempC: 84.0, memPct: 0.80, batPct: 15, watts: -12.4, charging: false, external: false), .pressureColor, "orange-15%"),
            (makeSnap(cpuPct: 0.95, tempC: 94.0, memPct: 0.92, pressureLevel: 4, pressurePercent: 89, batPct: 8, watts: -16.2, charging: false, external: false), .pressureColor, "red-8%"),
            (makeSnap(batPct: 62, watts: 38.2, charging: true, external: true), .pressureColor, "chg62%"),
            (stressSnap, .pressureColor, "stress")
        ]

        struct PreviewRow {
            let images: [NSImage]
            let gap: CGFloat
            let dark: Bool
            let label: String
            var bgColor: NSColor? = nil
        }

        let scale: CGFloat = 2.0
        var rows: [PreviewRow] = []

        let baseSettings = prefs.settings
        func makeBaseSettings(layout: BarLayoutMode, memStyle: MemoryStyle, batStyle: BatteryStyle, appearanceStyle: AppearanceStyle) -> DisplaySettings {
            var s = baseSettings
            s.barLayoutMode = layout
            s.memoryStyle = memStyle
            s.batteryStyle = batStyle
            s.appearanceStyle = appearanceStyle
            s.showNetwork = true
            s.showDiskIO = false
            s.showCPU = true
            s.showCPUTemp = true
            s.showMemory = true
            s.showBattery = true
            return s
        }

        for memStyle in MemoryStyle.allCases {
            for (index, item) in scenarios.enumerated() {
                let s = makeBaseSettings(layout: .merged, memStyle: memStyle, batStyle: .percentAndPower, appearanceStyle: item.1)
                let slots = MonitorStatusRenderer.activeSlots(settings: s, hasBattery: true)
                let dark = (index % 2 == 1)
                let app = NSAppearance(named: dark ? .darkAqua : .aqua)
                let imgs = slots.reversed().map { slotInfo in
                    let model = MonitorStatusRenderer.makeSlotModel(modules: slotInfo.modules, snapshot: item.0, settings: s)
                    return MonitorStatusRenderer.renderSlot(modules: slotInfo.modules, model: model, settings: s, appearance: app, scale: scale)
                }
                rows.append(PreviewRow(images: imgs, gap: 0, dark: dark, label: "merged-\(memStyle.rawValue)-\(item.2)"))
            }
        }

        for batStyle in BatteryStyle.allCases {
            for (index, item) in scenarios.prefix(4).enumerated() {
                let s = makeBaseSettings(layout: .dual, memStyle: .barPercentAndBytes, batStyle: batStyle, appearanceStyle: item.1)
                let slots = MonitorStatusRenderer.activeSlots(settings: s, hasBattery: true)
                let dark = (index % 2 == 1)
                let app = NSAppearance(named: dark ? .darkAqua : .aqua)
                let imgs = slots.reversed().map { slotInfo in
                    let model = MonitorStatusRenderer.makeSlotModel(modules: slotInfo.modules, snapshot: item.0, settings: s)
                    return MonitorStatusRenderer.renderSlot(modules: slotInfo.modules, model: model, settings: s, appearance: app, scale: scale)
                }
                rows.append(PreviewRow(images: imgs, gap: 16.0, dark: dark, label: "dual-\(batStyle.rawValue)-\(item.2)"))
            }
        }

        let mergedW = MonitorStatusRenderer.slotWidth(modules: [.network, .cpu, .cpuTemp, .memory, .battery], settings: makeBaseSettings(layout: .merged, memStyle: .barUsageAndPressure, batStyle: .percentAndPower, appearanceStyle: .monochrome))
        let mergedWithDiskW = MonitorStatusRenderer.slotWidth(modules: [.network, .disk, .cpu, .cpuTemp, .memory, .battery], settings: makeBaseSettings(layout: .merged, memStyle: .barUsageAndPressure, batStyle: .percentAndPower, appearanceStyle: .monochrome))
        let mergedWithGPUW = MonitorStatusRenderer.slotWidth(modules: [.network, .cpu, .cpuTemp, .gpu, .memory, .battery], settings: makeBaseSettings(layout: .merged, memStyle: .barUsageAndPressure, batStyle: .percentAndPower, appearanceStyle: .monochrome))
        print(String(format: "merged(default)=%.1fpt merged(+disk)=%.1fpt merged(+gpu)=%.1fpt", mergedW, mergedWithDiskW, mergedWithGPUW))

        for (dark, gpuPct, style, label) in [(false, 0.24, AppearanceStyle.monochrome, "all-temps-light"), (true, 0.86, AppearanceStyle.pressureColor, "all-temps-alert")] {
            var s = makeBaseSettings(layout: .merged, memStyle: .barPercentAndBytes, batStyle: .percentAndPower, appearanceStyle: style)
            s.showGPU = true
            s.showGPUTemp = true
            s.showSSDTemp = true
            s.showBatteryTemp = true
            let gpuSnap = GPUSnapshot(isAvailable: true, utilizationRatio: gpuPct, rendererRatio: gpuPct, tilerRatio: gpuPct * 0.5, inUseMemoryBytes: 1_500_000_000, modelName: "Apple M5", temperatureCelsius: dark ? 84.0 : 31.2)
            let diskSnap = DiskIOSnapshot(readBytesPerSec: live.disk.readBytesPerSec, writeBytesPerSec: live.disk.writeBytesPerSec, sessionReadBytes: live.disk.sessionReadBytes, sessionWriteBytes: live.disk.sessionWriteBytes, temperatureCelsius: dark ? 64.0 : 29.0)
            let batSnap = BatterySnapshot(isPresent: true, watts: live.battery.watts, systemWatts: live.battery.systemWatts, isCharging: live.battery.isCharging, externalConnected: live.battery.externalConnected, fullyCharged: live.battery.fullyCharged, capacityPercent: live.battery.capacityPercent, timeRemainingMinutes: live.battery.timeRemainingMinutes, cycleCount: live.battery.cycleCount, adapterWatts: live.battery.adapterWatts, healthPercent: live.battery.healthPercent, temperatureCelsius: dark ? 41.0 : 21.7)
            let snap = MetricsSnapshot(cpu: live.cpu, memory: live.memory, network: live.network, disk: diskSnap, battery: batSnap, gpu: gpuSnap)
            let slots = MonitorStatusRenderer.activeSlots(settings: s, hasBattery: true)
            let app = NSAppearance(named: dark ? .darkAqua : .aqua)
            let imgs = slots.reversed().map { slotInfo in
                let model = MonitorStatusRenderer.makeSlotModel(modules: slotInfo.modules, snapshot: snap, settings: s)
                return MonitorStatusRenderer.renderSlot(modules: slotInfo.modules, model: model, settings: s, appearance: app, scale: scale)
            }
            rows.append(PreviewRow(images: imgs, gap: 0, dark: dark, label: label))
        }

        // Dark blue-gray menu bar with normal SSD and 80% AC battery
        do {
            var s = makeBaseSettings(layout: .merged, memStyle: .barPercentAndBytes, batStyle: .percentAndPower, appearanceStyle: .pressureColor)
            s.showGPU = true
            s.showSSDTemp = true
            s.showBatteryTemp = true
            let snap = MetricsSnapshot(
                cpu: CPUSnapshot(totalRatio: 0.14, userRatio: 0.10, systemRatio: 0.04, temperatureCelsius: 50.0, peakTemperatureCelsius: 52.0, sensorCount: 6),
                memory: MemorySnapshot(totalBytes: 24_000_000_000, appBytes: 6_000_000_000, wiredBytes: 2_300_000_000, compressedBytes: 2_000_000_000, cachedBytes: 4_000_000_000, usedBytes: 10_300_000_000, pressureLevel: 1),
                network: NetworkSnapshot(uploadBytesPerSec: 464 * 1024, downloadBytesPerSec: 10 * 1024, sessionUploadBytes: 0, sessionDownloadBytes: 0, activeInterfaces: ["en0"]),
                disk: DiskIOSnapshot(readBytesPerSec: 0, writeBytesPerSec: 0, sessionReadBytes: 0, sessionWriteBytes: 0, temperatureCelsius: 46.0),
                battery: BatterySnapshot(isPresent: true, watts: 0.0, systemWatts: nil, isCharging: false, externalConnected: true, fullyCharged: false, capacityPercent: 80, timeRemainingMinutes: nil, cycleCount: 2, adapterWatts: 70, temperatureCelsius: 26.0),
                gpu: GPUSnapshot(isAvailable: true, utilizationRatio: 0.36, rendererRatio: 0.36, tilerRatio: 0.18, inUseMemoryBytes: nil, modelName: "Apple M5")
            )
            let slots = MonitorStatusRenderer.activeSlots(settings: s, hasBattery: true)
            let app = NSAppearance(named: .darkAqua)
            let imgs = slots.reversed().map { slotInfo in
                let model = MonitorStatusRenderer.makeSlotModel(modules: slotInfo.modules, snapshot: snap, settings: s)
                return MonitorStatusRenderer.renderSlot(modules: slotInfo.modules, model: model, settings: s, appearance: app, scale: scale)
            }
            rows.append(PreviewRow(
                images: imgs,
                gap: 0,
                dark: true,
                label: "repro-bluegray-ssd46-bat80",
                bgColor: NSColor(calibratedRed: 77.0 / 255.0, green: 96.0 / 255.0, blue: 124.0 / 255.0, alpha: 1.0)
            ))
        }

        // English compact battery words ("Hold" / "Full") fit verification
        let prevLang = L10n.currentLanguage
        L10n.setLanguage(.en)
        for (dark, isFull, label) in [(false, false, "en-hold"), (true, true, "en-full")] {
            let s = makeBaseSettings(layout: .merged, memStyle: .barPercentAndBytes, batStyle: .percentAndPower, appearanceStyle: .monochrome)
            let snap = makeSnap(batPct: isFull ? 100 : 80, watts: 0, charging: false, external: true, full: isFull)
            let slots = MonitorStatusRenderer.activeSlots(settings: s, hasBattery: true)
            let app = NSAppearance(named: dark ? .darkAqua : .aqua)
            let imgs = slots.reversed().map { slotInfo in
                let model = MonitorStatusRenderer.makeSlotModel(modules: slotInfo.modules, snapshot: snap, settings: s)
                return MonitorStatusRenderer.renderSlot(modules: slotInfo.modules, model: model, settings: s, appearance: app, scale: scale)
            }
            rows.append(PreviewRow(images: imgs, gap: 0, dark: dark, label: label))
        }

        // Same menu bar at the SSD warning threshold
        do {
            var s = makeBaseSettings(layout: .merged, memStyle: .barPercentAndBytes, batStyle: .percentAndPower, appearanceStyle: .pressureColor)
            s.showGPU = true
            s.showSSDTemp = true
            s.showBatteryTemp = true
            let snap = MetricsSnapshot(
                cpu: CPUSnapshot(totalRatio: 0.14, userRatio: 0.10, systemRatio: 0.04, temperatureCelsius: 50.0, peakTemperatureCelsius: 52.0, sensorCount: 6),
                memory: MemorySnapshot(totalBytes: 24_000_000_000, appBytes: 6_000_000_000, wiredBytes: 2_300_000_000, compressedBytes: 2_000_000_000, cachedBytes: 4_000_000_000, usedBytes: 10_300_000_000, pressureLevel: 1, pressurePercent: 18),
                network: NetworkSnapshot(uploadBytesPerSec: 464 * 1024, downloadBytesPerSec: 10 * 1024, sessionUploadBytes: 0, sessionDownloadBytes: 0, activeInterfaces: ["en0"]),
                disk: DiskIOSnapshot(readBytesPerSec: 0, writeBytesPerSec: 0, sessionReadBytes: 0, sessionWriteBytes: 0, temperatureCelsius: 60.0),
                battery: BatterySnapshot(isPresent: true, watts: 0.0, systemWatts: nil, isCharging: false, externalConnected: true, fullyCharged: false, capacityPercent: 80, timeRemainingMinutes: nil, cycleCount: 2, adapterWatts: 70, temperatureCelsius: 26.0),
                gpu: GPUSnapshot(isAvailable: true, utilizationRatio: 0.36, rendererRatio: 0.36, tilerRatio: 0.18, inUseMemoryBytes: nil, modelName: "Apple M5")
            )
            let slots = MonitorStatusRenderer.activeSlots(settings: s, hasBattery: true)
            let app = NSAppearance(named: .darkAqua)
            let imgs = slots.reversed().map { slotInfo in
                let model = MonitorStatusRenderer.makeSlotModel(modules: slotInfo.modules, snapshot: snap, settings: s)
                return MonitorStatusRenderer.renderSlot(modules: slotInfo.modules, model: model, settings: s, appearance: app, scale: scale)
            }
            rows.append(PreviewRow(
                images: imgs,
                gap: 0,
                dark: true,
                label: "repro-bluegray-ssd60-bat80",
                bgColor: NSColor(calibratedRed: 77.0 / 255.0, green: 96.0 / 255.0, blue: 124.0 / 255.0, alpha: 1.0)
            ))
        }

        // Merged 3-in-1 barUsageAndPressure + barPercentAndPressure verification
        for (dark, style, level, pct, usedPct, usedBytes, label) in [
            (false, MemoryStyle.barUsageAndPressure, 1, 18, 43, UInt64(10.3 * 1_073_741_824.0), "mem-3in1-normal"),
            (true, MemoryStyle.barUsageAndPressure, 2, 72, 70, UInt64(16.8 * 1_073_741_824.0), "mem-3in1-warn"),
            (true, MemoryStyle.barUsageAndPressure, 4, 89, 92, UInt64(22.1 * 1_073_741_824.0), "mem-3in1-crit"),
            (true, MemoryStyle.barUsageAndPressure, 4, 100, 99, UInt64(99.9 * 1_073_741_824.0), "mem-3in1-stress"),
            (false, MemoryStyle.barPercentAndPressure, 1, 18, 43, UInt64(10.3 * 1_073_741_824.0), "mem-pct-p-normal")
        ] {
            let s = makeBaseSettings(layout: .merged, memStyle: style, batStyle: .percentAndPower, appearanceStyle: .pressureColor)
            let totalBytes = max(usedBytes, UInt64(Double(usedBytes) / (Double(usedPct) / 100.0)))
            let snap = MetricsSnapshot(
                cpu: live.cpu,
                memory: MemorySnapshot(totalBytes: totalBytes, appBytes: usedBytes, wiredBytes: 0, compressedBytes: 0, cachedBytes: 0, usedBytes: usedBytes, pressureLevel: level, pressurePercent: pct),
                network: live.network,
                disk: live.disk,
                battery: BatterySnapshot(isPresent: true, watts: 0.0, systemWatts: nil, isCharging: false, externalConnected: true, fullyCharged: false, capacityPercent: 80, timeRemainingMinutes: nil, cycleCount: 2, adapterWatts: 70),
                gpu: live.gpu
            )
            let slots = MonitorStatusRenderer.activeSlots(settings: s, hasBattery: true)
            let app = NSAppearance(named: dark ? .darkAqua : .aqua)
            let imgs = slots.reversed().map { slotInfo in
                let model = MonitorStatusRenderer.makeSlotModel(modules: slotInfo.modules, snapshot: snap, settings: s)
                return MonitorStatusRenderer.renderSlot(modules: slotInfo.modules, model: model, settings: s, appearance: app, scale: scale)
            }
            rows.append(PreviewRow(images: imgs, gap: 0, dark: dark, label: label))
        }
        L10n.setLanguage(prevLang)

        let rowH: CGFloat = 26
        let maxRowW = rows.map { row in
            row.images.reduce(0) { $0 + $1.size.width } + CGFloat(max(0, row.images.count - 1)) * row.gap
        }.max() ?? 200
        let canvasW = maxRowW + 24
        let canvasH = CGFloat(rows.count) * rowH + 8
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(canvasW * 3), pixelsHigh: Int(canvasH * 3),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { exit(1) }
        rep.size = NSSize(width: canvasW, height: canvasH)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (i, row) in rows.enumerated() {
            let y = canvasH - 4 - CGFloat(i + 1) * rowH + 2
            (row.bgColor ?? (row.dark ? NSColor(white: 0.14, alpha: 1) : NSColor(white: 0.93, alpha: 1))).setFill()
            NSRect(x: 0, y: y - 2, width: canvasW, height: rowH).fill()
            var x: CGFloat = 12
            for img in row.images {
                if img.isTemplate {
                    let tinted = NSImage(size: img.size)
                    tinted.lockFocus()
                    img.draw(in: NSRect(origin: .zero, size: img.size))
                    (row.dark ? NSColor.white : NSColor.black).setFill()
                    NSRect(origin: .zero, size: img.size).fill(using: .sourceAtop)
                    tinted.unlockFocus()
                    tinted.draw(in: NSRect(x: x, y: y, width: img.size.width, height: img.size.height))
                } else {
                    img.draw(in: NSRect(x: x, y: y, width: img.size.width, height: img.size.height))
                }
                x += img.size.width + row.gap
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: outPath))
            print("wrote \(outPath) rows=\(rows.count)")
        }
    }
    exit(0)
}

if let flagIndex = CommandLine.arguments.firstIndex(of: "--render-popover-png") {
    let outPath = CommandLine.arguments.count > flagIndex + 1
        ? CommandLine.arguments[flagIndex + 1]
        : "popover-preview.png"
    let chosenLang: AppLanguage
    if let langIdx = CommandLine.arguments.firstIndex(of: "--lang"),
       CommandLine.arguments.count > langIdx + 1,
       let parsed = AppLanguage(rawValue: CommandLine.arguments[langIdx + 1]) {
        chosenLang = parsed
    } else {
        chosenLang = .system
    }

    MainActor.assumeIsolated {
        L10n.setLanguage(chosenLang)
        let suite = "local.MenuBarPulse.preview." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = PreferencesStore(defaults: defaults, hasBattery: true)
        prefs.settings.language = chosenLang

        var history = MetricsHistory()
        for i in 0..<60 {
            let t = Double(i)
            let cpuVal = min(1.0, max(0.08, 0.28 + 0.18 * sin(t * 0.25) + 0.08 * cos(t * 0.7)))
            let gpuVal = min(1.0, max(0.04, 0.20 + 0.16 * cos(t * 0.18)))
            let memVal = min(1.0, max(0.45, 0.56 + 0.06 * sin(t * 0.14)))
            let pressPct = min(100, max(8, Int((18.0 + 10.0 * sin(t * 0.18) + 4.0 * cos(t * 0.45)).rounded())))
            let memTotal: UInt64 = 25_769_803_776
            let memUsed = UInt64(Double(memTotal) * memVal)
            let downVal = max(10_000, 450_000 + 380_000 * abs(sin(t * 0.22)))
            let upVal = max(5_000, 120_000 + 95_000 * abs(cos(t * 0.31)))
            let s = MetricsSnapshot(
                cpu: CPUSnapshot(totalRatio: cpuVal, userRatio: cpuVal * 0.7, systemRatio: cpuVal * 0.3, temperatureCelsius: 36.4, peakTemperatureCelsius: 42.1, sensorCount: 6, perCoreRatios: [0.48, 0.36, 0.82, 0.21, 0.15, 0.11, 0.09, 0.06, 0.12, 0.08]),
                memory: MemorySnapshot(totalBytes: memTotal, appBytes: 11_489_037_516, wiredBytes: 2_362_232_012, compressedBytes: 858_993_459, cachedBytes: 8_589_934_592, usedBytes: memUsed, swapUsedBytes: 811_794_432, swapTotalBytes: 2_147_483_648, pressureLevel: 1, pressurePercent: pressPct),
                network: NetworkSnapshot(uploadBytesPerSec: upVal, downloadBytesPerSec: downVal, sessionUploadBytes: 312_000_000, sessionDownloadBytes: 1_840_000_000, activeInterfaces: ["en0"], primaryInterface: "en0", localIPv4: "192.168.100.31"),
                disk: DiskIOSnapshot(readBytesPerSec: 12_500_000, writeBytesPerSec: 4_200_000, sessionReadBytes: 8_420_000_000, sessionWriteBytes: 3_190_000_000),
                battery: BatterySnapshot(isPresent: true, watts: 0.0, systemWatts: 6.4, isCharging: false, externalConnected: true, fullyCharged: false, capacityPercent: 80, timeRemainingMinutes: nil, cycleCount: 2, adapterWatts: 70, healthPercent: 100),
                gpu: GPUSnapshot(isAvailable: true, utilizationRatio: gpuVal, rendererRatio: gpuVal, tilerRatio: gpuVal * 0.5, inUseMemoryBytes: 1_273_102_336, modelName: "Apple M5")
            )
            history.record(s, mask: .all, at: Double(i))
        }

        let liveSnap = MetricsSnapshot(
            cpu: CPUSnapshot(totalRatio: 0.34, userRatio: 0.24, systemRatio: 0.10, temperatureCelsius: 36.4, peakTemperatureCelsius: 42.1, sensorCount: 6, perCoreRatios: [0.54, 0.42, 0.78, 0.26, 0.18, 0.12, 0.08, 0.05, 0.14, 0.09]),
            memory: MemorySnapshot(totalBytes: 25_769_803_776, appBytes: 11_489_037_516, wiredBytes: 2_362_232_012, compressedBytes: 858_993_459, cachedBytes: 8_589_934_592, usedBytes: 14_710_262_987, swapUsedBytes: 811_794_432, swapTotalBytes: 2_147_483_648, pressureLevel: 1, pressurePercent: 18),
            network: NetworkSnapshot(uploadBytesPerSec: 184_000, downloadBytesPerSec: 892_000, sessionUploadBytes: 312_000_000, sessionDownloadBytes: 1_840_000_000, activeInterfaces: ["en0"], primaryInterface: "en0", localIPv4: "192.168.100.31"),
            disk: DiskIOSnapshot(readBytesPerSec: 12_500_000, writeBytesPerSec: 4_200_000, sessionReadBytes: 8_420_000_000, sessionWriteBytes: 3_190_000_000, temperatureCelsius: 29.2),
            battery: BatterySnapshot(isPresent: true, watts: 0.0, systemWatts: 6.4, isCharging: false, externalConnected: true, fullyCharged: false, capacityPercent: 80, timeRemainingMinutes: nil, cycleCount: 2, adapterWatts: 70, healthPercent: 100, temperatureCelsius: 22.1),
            gpu: GPUSnapshot(isAvailable: true, utilizationRatio: 0.24, rendererRatio: 0.22, tilerRatio: 0.11, inUseMemoryBytes: 1_273_102_336, modelName: "Apple M5", temperatureCelsius: 31.4)
        )
        let top = TopProcessesSnapshot(
            topCPU: [
                .init(name: "Xcode", cpuPercent: 42.3, memoryBytes: 0),
                .init(name: "ego lite", cpuPercent: 18.6, memoryBytes: 0),
                .init(name: "WindowServer", cpuPercent: 11.2, memoryBytes: 0)
            ],
            topMemory: [
                .init(name: "Xcode", cpuPercent: 0, memoryBytes: 2_684_354_560),
                .init(name: "WeChat", cpuPercent: 0, memoryBytes: 1_760_936_591),
                .init(name: "ChatGPT", cpuPercent: 0, memoryBytes: 1_449_551_462)
            ]
        )

        let controller = DashboardPopoverController(preferences: prefs)
        let panels: [(Int, NSAppearance.Name, NSColor)] = [
            (0, .aqua, NSColor(calibratedWhite: 0.94, alpha: 1)),
            (0, .darkAqua, NSColor(calibratedWhite: 0.16, alpha: 1)),
            (1, .aqua, NSColor(calibratedWhite: 0.94, alpha: 1)),
            (1, .darkAqua, NSColor(calibratedWhite: 0.16, alpha: 1))
        ]
        let pw = DashboardPopoverController.popoverWidth
        let ph = DashboardPopoverController.popoverHeight
        let gap: CGFloat = 16
        let canvasW = pw * 4 + gap * 5
        let canvasH = ph + gap * 2
        let scale: CGFloat = 2.0

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(canvasW * scale), pixelsHigh: Int(canvasH * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { exit(1) }
        rep.size = NSSize(width: canvasW, height: canvasH)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(calibratedWhite: 0.52, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: canvasW, height: canvasH).fill()

        for (i, panel) in panels.enumerated() {
            let app = NSAppearance(named: panel.1)!
            let x = gap + CGFloat(i) * (pw + gap)
            let y = gap
            let cardRect = NSRect(x: x, y: y, width: pw, height: ph)
            panel.2.setFill()
            NSBezierPath(roundedRect: cardRect, xRadius: 12, yRadius: 12).fill()

            let view = controller.makeSnapshotView(tab: panel.0, snapshot: liveSnap, history: history, top: top, appearance: app)
            let subRep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            app.performAsCurrentDrawingAppearance {
                view.cacheDisplay(in: view.bounds, to: subRep)
            }
            if let cg = subRep.cgImage {
                let img = NSImage(cgImage: cg, size: view.bounds.size)
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(roundedRect: cardRect, xRadius: 12, yRadius: 12).addClip()
                img.draw(in: cardRect)
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: outPath))
            print("wrote \(outPath) size=\(Int(canvasW))x\(Int(canvasH))")
        }
    }
    exit(0)
}
#endif

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
