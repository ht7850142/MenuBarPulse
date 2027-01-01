import AppKit
import Foundation

/// 命令行探针（`--probe`）与仅 Debug 可用的无头预览快照导出工具
enum DebugCLI {
    static func handleIfRequested() {
        if CommandLine.arguments.contains("--probe") {
            runProbe()
            exit(0)
        }

        #if DEBUG
        if let flagIndex = CommandLine.arguments.firstIndex(of: "--render-png") {
            let outPath = CommandLine.arguments.count > flagIndex + 1
                ? CommandLine.arguments[flagIndex + 1]
                : "menubar-preview.png"
            renderMenuBarPreview(to: outPath)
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
            renderPopoverPreview(to: outPath, language: chosenLang)
            exit(0)
        }

        if let flagIndex = CommandLine.arguments.firstIndex(of: "--render-showcase-png") {
            let outPath = CommandLine.arguments.count > flagIndex + 1
                ? CommandLine.arguments[flagIndex + 1]
                : "menubar-showcase.png"
            renderShowcasePreview(to: outPath)
            exit(0)
        }
        #endif
    }

    private static func runProbe() {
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
        let eTemp = cpu.eCoreTempCelsius.map { String(format: "%.1fC", $0) } ?? "nil"
        let pTemp = cpu.pCoreTempCelsius.map { String(format: "%.1fC", $0) } ?? "nil"
        let loadStr: String
        if let l1 = cpu.loadAverage1m, let l5 = cpu.loadAverage5m, let l15 = cpu.loadAverage15m {
            loadStr = String(format: "%.2f/%.2f/%.2f", l1, l5, l15)
        } else {
            loadStr = "nil"
        }
        let fanStr = cpu.fanRPM.map { "\($0)RPM" } ?? "nil"

        print(String(
            format: "CPU: total=%d%% user=%d%% sys=%d%% cores=%d tempAvg=%@C tempE=%@ tempP=%@ tempPeak=%@C sensors=%d load=%@ fan=%@ thermal=%d",
            cpu.totalPercentageInt,
            cpu.userPercentageInt,
            cpu.systemPercentageInt,
            cpu.perCoreRatios.count,
            avgTemp,
            eTemp,
            pTemp,
            peakTemp,
            cpu.sensorCount,
            loadStr,
            fanStr,
            cpu.thermalState
        ))
        let gpuMemStr = gpu.inUseMemoryBytes.map(MetricsFormatter.formatCompactGB) ?? "nil"
        let gpuAllocStr = gpu.allocatedMemoryBytes.map(MetricsFormatter.formatCompactGB) ?? "nil"
        let gpuTempStr = gpu.temperatureCelsius.map { String(format: "%.1fC", $0) } ?? "nil"
        print(String(
            format: "GPU: avail=%@ util=%d%% renderer=%d%% tiler=%d%% temp=%@ inUse=%@ alloc=%@ model=%@",
            gpu.isAvailable ? "true" : "false",
            gpu.utilizationPercentageInt,
            Int((gpu.rendererRatio * 100).rounded()),
            Int((gpu.tilerRatio * 100).rounded()),
            gpuTempStr,
            gpuMemStr,
            gpuAllocStr,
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
        let diskFreeStr = disk.availableCapacityBytes.map(MetricsFormatter.formatStorageGB) ?? "nil"
        let diskTotalStr = disk.totalCapacityBytes.map(MetricsFormatter.formatStorageGB) ?? "nil"
        print(String(
            format: "DiskIO: read=%.1f B/s write=%.1f B/s temp=%@ free=%@ total=%@",
            disk.readBytesPerSec,
            disk.writeBytesPerSec,
            diskTempStr,
            diskFreeStr,
            diskTotalStr
        ))
        let sysWStr = bat.systemWatts.map { String(format: "%.2fW", $0) } ?? "nil"
        let dcInStr = bat.dcInWatts.map { String(format: "%.2fW", $0) } ?? "nil"
        let healthStr = bat.healthPercent.map { "\($0)%" } ?? "nil"
        let batTempStr = bat.temperatureCelsius.map { String(format: "%.1fC", $0) } ?? "nil"
        let capStr = (bat.nominalCapacityMAh != nil && bat.designCapacityMAh != nil)
            ? "\(bat.nominalCapacityMAh!)/\(bat.designCapacityMAh!)mAh"
            : "nil"
        print(String(
            format: "Battery: present=%@ cap=%d%% health=%@ mAh=%@ temp=%@ watts=%.2fW sysW=%@ dcInW=%@ chg=%@ ext=%@ time=%@m cyc=%d",
            bat.isPresent ? "true" : "false",
            bat.capacityPercent,
            healthStr,
            capStr,
            batTempStr,
            bat.watts,
            sysWStr,
            dcInStr,
            bat.isCharging ? "true" : "false",
            bat.externalConnected ? "true" : "false",
            bat.timeRemainingMinutes.map(String.init) ?? "nil",
            bat.cycleCount
        ))
        let topCPUStr = top.topCPU.map { String(format: "%@(%.1f%%)", $0.name, $0.cpuPercent) }.joined(separator: ", ")
        let topMemStr = top.topMemory.map { "\($0.name)(\(MetricsFormatter.formatCompactGB($0.memoryBytes)))" }.joined(separator: ", ")
        print("TopCPU: [\(topCPUStr)]")
        print("TopMemory: [\(topMemStr)]")
    }

    #if DEBUG
    private static func renderMenuBarPreview(to outPath: String) {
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
    }

    private static func renderPopoverPreview(to outPath: String, language chosenLang: AppLanguage) {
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
                    cpu: CPUSnapshot(totalRatio: cpuVal, userRatio: cpuVal * 0.7, systemRatio: cpuVal * 0.3, temperatureCelsius: 52.6, peakTemperatureCelsius: 59.1, sensorCount: 10, perCoreRatios: [0.48, 0.36, 0.82, 0.21, 0.15, 0.11, 0.09, 0.06, 0.12, 0.08]),
                    memory: MemorySnapshot(totalBytes: memTotal, appBytes: 11_489_037_516, wiredBytes: 2_362_232_012, compressedBytes: 858_993_459, cachedBytes: 8_589_934_592, usedBytes: memUsed, swapUsedBytes: 811_794_432, swapTotalBytes: 2_147_483_648, pressureLevel: 1, pressurePercent: pressPct),
                    network: NetworkSnapshot(uploadBytesPerSec: upVal, downloadBytesPerSec: downVal, sessionUploadBytes: 312_000_000, sessionDownloadBytes: 1_840_000_000, activeInterfaces: ["en0"], primaryInterface: "en0", localIPv4: "192.168.100.31"),
                    disk: DiskIOSnapshot(readBytesPerSec: 12_500_000, writeBytesPerSec: 4_200_000, sessionReadBytes: 8_420_000_000, sessionWriteBytes: 3_190_000_000),
                    battery: BatterySnapshot(isPresent: true, watts: 0.0, systemWatts: 6.4, isCharging: false, externalConnected: true, fullyCharged: false, capacityPercent: 80, timeRemainingMinutes: nil, cycleCount: 3, adapterWatts: 60, healthPercent: 100),
                    gpu: GPUSnapshot(isAvailable: true, utilizationRatio: gpuVal, rendererRatio: gpuVal, tilerRatio: gpuVal * 0.5, inUseMemoryBytes: 1_273_102_336, modelName: "Apple M5")
                )
                history.record(s, mask: .all, at: Double(i))
            }

            let liveSnap = MetricsSnapshot(
                cpu: CPUSnapshot(
                    totalRatio: 0.34,
                    userRatio: 0.24,
                    systemRatio: 0.10,
                    temperatureCelsius: 52.6,
                    peakTemperatureCelsius: 59.1,
                    sensorCount: 10,
                    perCoreRatios: [0.54, 0.42, 0.78, 0.26, 0.18, 0.12, 0.08, 0.05, 0.14, 0.09],
                    eCoreTempCelsius: 48.2,
                    pCoreTempCelsius: 55.6,
                    loadAverage1m: 2.84,
                    loadAverage5m: 3.12,
                    loadAverage15m: 2.95,
                    thermalState: 0,
                    fanRPM: nil
                ),
                memory: MemorySnapshot(
                    totalBytes: 25_769_803_776,
                    appBytes: 11_489_037_516,
                    wiredBytes: 2_362_232_012,
                    compressedBytes: 858_993_459,
                    cachedBytes: 6_308_462_592,
                    usedBytes: 14_710_262_987,
                    swapUsedBytes: 811_794_432,
                    swapTotalBytes: 2_147_483_648,
                    pressureLevel: 1,
                    pressurePercent: 18
                ),
                network: NetworkSnapshot(
                    uploadBytesPerSec: 184_000,
                    downloadBytesPerSec: 892_000,
                    sessionUploadBytes: 312_000_000,
                    sessionDownloadBytes: 1_840_000_000,
                    activeInterfaces: ["en0"],
                    primaryInterface: "en0",
                    localIPv4: "192.168.100.31"
                ),
                disk: DiskIOSnapshot(
                    readBytesPerSec: 12_500_000,
                    writeBytesPerSec: 4_200_000,
                    sessionReadBytes: 8_420_000_000,
                    sessionWriteBytes: 3_190_000_000,
                    temperatureCelsius: 31.2,
                    totalCapacityBytes: 494_332_366_848,
                    availableCapacityBytes: 363_249_132_703
                ),
                battery: BatterySnapshot(
                    isPresent: true,
                    watts: 0.0,
                    systemWatts: 6.4,
                    isCharging: false,
                    externalConnected: true,
                    fullyCharged: false,
                    capacityPercent: 80,
                    timeRemainingMinutes: nil,
                    cycleCount: 3,
                    adapterWatts: 60,
                    healthPercent: 100,
                    temperatureCelsius: 22.1,
                    dcInWatts: 8.9,
                    nominalCapacityMAh: 4657,
                    designCapacityMAh: 4629
                ),
                gpu: GPUSnapshot(
                    isAvailable: true,
                    utilizationRatio: 0.24,
                    rendererRatio: 0.22,
                    tilerRatio: 0.11,
                    inUseMemoryBytes: 1_273_102_336,
                    modelName: "Apple M5",
                    temperatureCelsius: 46.8,
                    allocatedMemoryBytes: 2_970_337_280
                )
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
    }

    private static func renderShowcasePreview(to outPath: String) {
        MainActor.assumeIsolated {
            let prevLang = L10n.currentLanguage
            defer { L10n.setLanguage(prevLang) }

            let baseSettings = PreferencesStore().settings
            func makeSettings(
                memStyle: MemoryStyle = .barUsageAndPressure,
                gpu: Bool = false,
                temps: Bool = false
            ) -> DisplaySettings {
                var s = baseSettings
                s.barLayoutMode = .merged
                s.memoryStyle = memStyle
                s.batteryStyle = .percentAndPower
                s.appearanceStyle = .pressureColor
                s.showNetwork = true
                s.showDiskIO = false
                s.showCPU = true
                s.showCPUTemp = true
                s.showGPU = gpu
                s.showGPUTemp = temps
                s.showSSDTemp = temps
                s.showMemory = true
                s.showBattery = true
                s.showBatteryTemp = temps
                return s
            }

            func makeSnap(
                cpu: Double,
                cpuTemp: Double,
                gpu: Double = 0.24,
                gpuTemp: Double? = nil,
                ssdTemp: Double? = nil,
                batTemp: Double? = nil,
                memUsedGB: Double,
                memTotalGB: Double = 24.0,
                pressureLevel: Int,
                pressurePct: Int,
                batPct: Int,
                watts: Double,
                systemWatts: Double? = nil,
                charging: Bool = false,
                external: Bool = false,
                full: Bool = false
            ) -> MetricsSnapshot {
                let total = UInt64(memTotalGB * 1_073_741_824.0)
                let used = UInt64(memUsedGB * 1_073_741_824.0)
                return MetricsSnapshot(
                    cpu: CPUSnapshot(totalRatio: cpu, userRatio: cpu * 0.7, systemRatio: cpu * 0.3, temperatureCelsius: cpuTemp, peakTemperatureCelsius: cpuTemp + 3, sensorCount: 10),
                    memory: MemorySnapshot(totalBytes: total, appBytes: used, wiredBytes: 0, compressedBytes: 0, cachedBytes: 0, usedBytes: used, pressureLevel: pressureLevel, pressurePercent: pressurePct),
                    network: NetworkSnapshot(uploadBytesPerSec: 2048, downloadBytesPerSec: 3994, sessionUploadBytes: 0, sessionDownloadBytes: 0, activeInterfaces: ["en0"]),
                    disk: DiskIOSnapshot(readBytesPerSec: 0, writeBytesPerSec: 0, sessionReadBytes: 0, sessionWriteBytes: 0, temperatureCelsius: ssdTemp),
                    battery: BatterySnapshot(isPresent: true, watts: watts, systemWatts: systemWatts, isCharging: charging, externalConnected: external, fullyCharged: full, capacityPercent: batPct, timeRemainingMinutes: nil, cycleCount: 3, adapterWatts: external ? 60 : 0, temperatureCelsius: batTemp),
                    gpu: GPUSnapshot(isAvailable: true, utilizationRatio: gpu, rendererRatio: gpu, tilerRatio: gpu * 0.5, inUseMemoryBytes: nil, modelName: "Apple M5", temperatureCelsius: gpuTemp)
                )
            }

            let showcaseRows: [(AppLanguage, Bool, DisplaySettings, MetricsSnapshot)] = [
                (.zhHans, false, makeSettings(), makeSnap(cpu: 0.14, cpuTemp: 46, memUsedGB: 10.3, pressureLevel: 1, pressurePct: 18, batPct: 80, watts: 0, systemWatts: 8.6, external: true)),
                (.zhHans, true, makeSettings(), makeSnap(cpu: 0.62, cpuTemp: 68, memUsedGB: 16.8, pressureLevel: 2, pressurePct: 72, batPct: 25, watts: -7.8)),
                (.zhHans, false, makeSettings(), makeSnap(cpu: 0.82, cpuTemp: 84, memUsedGB: 19.2, pressureLevel: 2, pressurePct: 64, batPct: 15, watts: -12.4)),
                (.zhHans, true, makeSettings(), makeSnap(cpu: 0.95, cpuTemp: 94, memUsedGB: 22.1, pressureLevel: 4, pressurePct: 89, batPct: 8, watts: -16.2)),
                (.zhHans, false, makeSettings(), makeSnap(cpu: 0.18, cpuTemp: 48, memUsedGB: 12.5, pressureLevel: 1, pressurePct: 21, batPct: 62, watts: 38.2, charging: true, external: true)),
                (.zhHans, false, makeSettings(gpu: true, temps: true), makeSnap(cpu: 0.14, cpuTemp: 46, gpu: 0.24, gpuTemp: 42, ssdTemp: 31, batTemp: 22, memUsedGB: 10.3, pressureLevel: 1, pressurePct: 18, batPct: 80, watts: 0, systemWatts: 8.6, external: true)),
                (.zhHans, true, makeSettings(gpu: true, temps: true), makeSnap(cpu: 0.14, cpuTemp: 46, gpu: 0.86, gpuTemp: 84, ssdTemp: 64, batTemp: 41, memUsedGB: 10.3, pressureLevel: 1, pressurePct: 18, batPct: 80, watts: 0, systemWatts: 8.6, external: true)),
                (.en, false, makeSettings(memStyle: .barPercentAndBytes), makeSnap(cpu: 0.14, cpuTemp: 46, memUsedGB: 10.3, pressureLevel: 1, pressurePct: 18, batPct: 80, watts: 0, systemWatts: 8.6, external: true))
            ]

            let scale: CGFloat = 2.0
            let rowImages: [(NSImage, Bool)] = showcaseRows.map { lang, dark, s, snap in
                L10n.setLanguage(lang)
                let slots = MonitorStatusRenderer.activeSlots(settings: s, hasBattery: true)
                let app = NSAppearance(named: dark ? .darkAqua : .aqua)
                let slot = slots[0]
                let model = MonitorStatusRenderer.makeSlotModel(modules: slot.modules, snapshot: snap, settings: s)
                return (MonitorStatusRenderer.renderSlot(modules: slot.modules, model: model, settings: s, appearance: app, scale: scale), dark)
            }

            let maxW = rowImages.map { $0.0.size.width }.max() ?? 300
            let padX: CGFloat = 8
            let padY: CGFloat = 4
            let gapY: CGFloat = 6
            let cardH: CGFloat = 28
            let canvasW = maxW + padX * 2 + 12
            let canvasH = CGFloat(rowImages.count) * cardH + CGFloat(rowImages.count - 1) * gapY + padY * 2

            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(canvasW * scale), pixelsHigh: Int(canvasH * scale),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ) else { exit(1) }
            rep.size = NSSize(width: canvasW, height: canvasH)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSColor.clear.setFill()
            NSRect(x: 0, y: 0, width: canvasW, height: canvasH).fill()

            for (i, pair) in rowImages.enumerated() {
                let (img, dark) = pair
                let y = canvasH - padY - CGFloat(i + 1) * cardH - CGFloat(i) * gapY
                let cardRect = NSRect(x: 0, y: y, width: canvasW, height: cardH)
                let bg = dark
                    ? NSColor(calibratedRed: 0.14, green: 0.14, blue: 0.15, alpha: 1.0)
                    : NSColor(calibratedRed: 0.94, green: 0.94, blue: 0.95, alpha: 1.0)
                bg.setFill()
                NSBezierPath(roundedRect: cardRect, xRadius: 7, yRadius: 7).fill()

                let drawRect = NSRect(x: padX, y: y + (cardH - img.size.height) / 2.0, width: img.size.width, height: img.size.height)
                if img.isTemplate {
                    let tinted = NSImage(size: img.size)
                    tinted.lockFocus()
                    img.draw(in: NSRect(origin: .zero, size: img.size))
                    (dark ? NSColor.white : NSColor(white: 0.08, alpha: 1.0)).setFill()
                    NSRect(origin: .zero, size: img.size).fill(using: .sourceAtop)
                    tinted.unlockFocus()
                    tinted.draw(in: drawRect)
                } else {
                    img.draw(in: drawRect)
                }
            }
            NSGraphicsContext.restoreGraphicsState()

            if let data = rep.representation(using: .png, properties: [:]) {
                try? data.write(to: URL(fileURLWithPath: outPath))
                print("wrote \(outPath) size=\(Int(canvasW))x\(Int(canvasH)) rows=\(rowImages.count)")
            }
        }
    }
    #endif
}
