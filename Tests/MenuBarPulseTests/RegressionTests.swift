import AppKit
import Testing
@testable import MenuBarPulse

typealias Sampler = SystemMetricsSampler

@Test func seventhGroupCannotWinWithRawSum() {
    var groups: [Sampler.ProcessGroup] = []
    for n in 1...8 {
        let bound: UInt64 = n == 8 ? 900 : UInt64(1600 - n * 50)
        let pair: [pid_t] = [Int32(n), Int32(n + 10)]
        groups.append(.init(name: String(n), cpu: Double(n), upperBound: bound, pids: pair))
    }
    var measured: [Int32] = []
    let result = Sampler.rank(groups) { ids in
        measured.append(ids[0])
        return ids[0] == 7 ? 650 : UInt64(1110 - 10 * ids[0])
    }
    #expect(result.topMemory.map(\.name) == ["1","2","3"])
    #expect(measured == [1,2,3,4,5,6,7])
    #expect(result.topCPU.map(\.name) == ["8","7","6"])
    #expect(!result.incomplete)
    let other = Sampler.rank(groups) { $0[0] == 7 ? 1200 : 950 }
    #expect(other.topMemory.first?.name == "7")
}

@Test func omitUnverifiedMemoryAndRetainCPU() {
    let result = Sampler.rank([
        .init(name: "private", cpu: 3, upperBound: 1000, pids: [1], readable: false),
        .init(name: "timeout", cpu: 2, upperBound: 900, pids: [2,3]),
        .init(name: "single", cpu: 1, upperBound: 800, pids: [4])
    ]) { ids in
        #expect(ids == [2,3])
        return nil
    }
    #expect(result.topCPU.count == 3)
    #expect(result.topMemory.map(\.name) == ["single"])
    #expect(result.incomplete)
}

@Test func footprintRequiresCompletePIDSetAndBytes() {
    let one = "WeChat [52]: 64-bit    Footprint: 900 B (16384 bytes per page)\n    phys_footprint: 900 B\n"
    let two = "Helper (GPU) [53]: 64-bit    Footprint: 300 B (16384 bytes per page)\n"
    let end = "Summary Footprint: 1000 B\n"
    let ids: [pid_t] = [52,53]
    #expect(Sampler.parseFootprint(two + one + end, expected: ids) == 1000)
    #expect(Sampler.parseFootprint(one, expected: ids) == nil)
    #expect(Sampler.parseFootprint(one + end, expected: ids) == nil)
    #expect(Sampler.parseFootprint(one + two + "Summary Footprint: 1 GB", expected: ids) == nil)
    #expect(Sampler.parseFootprint(one + one + end, expected: ids) == nil)
}

@Test func childTimeoutAndRecovery() {
    let start = DispatchTime.now()
    let slow = Sampler.commandOutput("/bin/sleep", ["4"], deadline: start + .milliseconds(100))
    #expect(slow == nil)
    #expect(DispatchTime.now() < start + .seconds(2))
    #expect(Sampler.commandOutput("/usr/bin/false", [], deadline: .now() + .seconds(1)) == nil)
    #expect(Sampler.commandOutput("/bin/echo", ["ok"], deadline: .now() + .seconds(1)) == "ok\n")
    let large = Sampler.commandOutput("/usr/bin/jot", ["40000"], deadline: .now() + .seconds(2))
    #expect(large?.hasSuffix("40000\n") == true)
}

@Test func rankingCacheAndRetry() {
    var cache = RankingCache()
    func start(_ time: TimeInterval) -> Bool { cache.begin(at: time) }
    #expect(start(0))
    #expect(!start(1))
    cache.finish(.empty, at: 2)
    #expect(!start(16.9))
    #expect(start(17))
    cache.finish(.init(topCPU: [], topMemory: [], incomplete: true), at: 18)
    #expect(!start(19))
    #expect(start(20))
}

@Test func overlappingPauseReasonsResetHistoryOnlyAfterSleep() {
    let orders: [[SamplingPauseState.Reason]] = [
        [.system, .screen, .lock], [.screen, .system, .lock], [.lock, .screen, .system]
    ]
    for order in orders {
        var state = SamplingPauseState()
        func change(_ paused: Bool, _ reason: SamplingPauseState.Reason) -> SamplingPauseState.Change {
            state.set(paused, reason: reason)
        }
        #expect(change(true, .screen) == .pause)
        #expect(change(true, .lock) == .none)
        #expect(change(true, .system) == .none)
        #expect(change(false, order[0]) == .none)
        #expect(change(false, order[1]) == .none)
        #expect(state.isPaused)
        #expect(change(false, order[2]) == .resume(clearHistory: true))
        #expect(!state.isPaused)
        #expect(change(false, .system) == .none)
        #expect(change(true, .session) == .pause)
        #expect(change(false, .session) == .resume(clearHistory: false))
    }
}

@Test func batteryServiceBackoffAndPowerReadCadence() {
    var polling = BatteryPolling()
    func read(_ time: Double, power: Bool = true, offline: Bool = false, force: Bool = false) -> Bool {
        polling.begin(at: time, force: force, includeSystemPower: power, unavailable: offline)
    }
    #expect(read(0))
    #expect(!read(1, offline: true))
    #expect(!read(29.9, offline: true, force: true))
    #expect(read(30, offline: true))
    #expect(!read(31))
    #expect(read(32, power: false))
    #expect(read(32.1))
    #expect(!read(33))
    #expect(read(34.1))
    #expect(read(34.2, force: true))
    polling = BatteryPolling()
    #expect(read(35, offline: true))
}

@Test @MainActor func cancelledRankingCanReopenOrRefreshImmediately() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let controller = DashboardPopoverController(preferences: PreferencesStore(defaults: defaults, hasBattery: false))
    var requests = 0
    controller.onRequestTopProcesses = { requests += 1 }
    controller.triggerRankingIfNeeded(deferred: true)
    #expect(requests == 0)
    controller.popoverWillClose(Notification(name: NSPopover.willCloseNotification))
    controller.triggerRankingIfNeeded()
    #expect(requests == 1)
    controller.setTopProcesses(.empty)
    controller.triggerRankingIfNeeded(deferred: true)
    #expect(requests == 1)
    controller.refreshTopProcessesNow()
    #expect(requests == 2)
}

@Test func simultaneousTrafficAndDeviceChanges() {
    var d = DeviceCounters()
    d.record(1, input: 100_000_000, output: 0)
    _ = d.finish(at: 1)
    d.record(1, input: 100_001_000, output: 500)
    d.record(2, input: 550_000_000, output: 80)
    let first = d.finish(at: 2)
    #expect(first.input == 1000 && first.output == 500)
    d.record(1, input: 0, output: 600)
    d.record(2, input: 550_000_300, output: 110)
    let second = d.finish(at: 3)
    #expect(second.input == 300 && second.output == 130)
    d.record(1, input: 100_002_000, output: 620)
    let third = d.finish(at: 4)
    #expect(third.input == 0 && third.output == 20)
    #expect(d.totalIn == 1300 && d.totalOut == 650)
    _ = d.finish(at: 5)
    d.record(1, input: 200_003_000, output: 5000)
    #expect(d.finish(at: 6).input == 0)
    d.resetBaseline()
    d.record(1, input: 200_004_000, output: 6000)
    #expect(d.finish(at: 7).output == 0)
    #expect(d.totalIn == 1300 && d.totalOut == 650)
}

@Test @MainActor func visibilityAndDefaultSettings() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = PreferencesStore(defaults: defaults, hasBattery: false)
    prefs.settings.showDiskIO = true
    #expect(!prefs.settings.usesDefaultMonitors)
    prefs.settings.restoreDefaultMonitors()
    #expect(prefs.settings.usesDefaultMonitors && !prefs.settings.showDiskIO)
    prefs.settings.showNetwork = false
    prefs.settings.showCPU = false
    prefs.settings.showCPUTemp = false
    prefs.settings.showMemory = false
    prefs.settings.collapseEnabled = false
    #expect(!prefs.hasVisibleMonitors)
    #expect(prefs.settings.hasAnyMonitorVisible(hasBattery: true))
    prefs.save()
    let restored = PreferencesStore(defaults: defaults, hasBattery: false)
    #expect(restored.settings.collapseEnabled)
}

@Test @MainActor func popoverLazyRankingAndReopen() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let controller = DashboardPopoverController(preferences: PreferencesStore(defaults: defaults, hasBattery: true))
    var requests = 0
    controller.onRequestTopProcesses = { requests += 1 }
    controller.triggerRankingIfNeeded()
    #expect(requests == 1)
    controller.setTopProcesses(.init(topCPU: [], topMemory: [.init(name: "验证", cpuPercent: 0, memoryBytes: 1_073_741_824)]))
    controller.triggerRankingIfNeeded()
    #expect(requests == 1)
    controller.refreshTopProcessesNow()
    #expect(requests == 2)
}

@Test func interfaceNamesAndTruncatedMessages() {
    let header = MemoryLayout<if_msghdr2>.size
    let addrSize = MemoryLayout<sockaddr_dl>.size
    var iface = if_msghdr2()
    iface.ifm_msglen = UInt16(header + addrSize)
    iface.ifm_type = UInt8(RTM_IFINFO2)
    iface.ifm_flags = IFF_UP | IFF_RUNNING
    iface.ifm_index = 8
    iface.ifm_addrs = RTA_IFP
    var link = sockaddr_dl()
    link.sdl_family = UInt8(AF_LINK)
    link.sdl_len = UInt8(addrSize)
    link.sdl_index = 8
    link.sdl_nlen = 3
    link.sdl_data.0 = 101
    link.sdl_data.1 = 110
    link.sdl_data.2 = 48
    var meter = DeviceCounters()
    func parse(_ bytes: [UInt8]) -> [String] {
        bytes.withUnsafeBytes { Sampler.collectInterfaces($0, counters: &meter, collectNames: true) }
    }
    let bytes = withUnsafeBytes(of: iface) { Array($0) } + withUnsafeBytes(of: link) { Array($0) }
    #expect(parse(bytes) == ["en0"])
    #expect(parse([0,0,1,2]) == [])
    #expect(parse(Array(bytes.dropLast())) == [])
    link.sdl_nlen = 250
    let bad = withUnsafeBytes(of: iface) { Array($0) } + withUnsafeBytes(of: link) { Array($0) }
    #expect(parse(bad) == [])
}

@Test func repeatedZeroReadingsDoNotInflateTraffic() {
    var d = DeviceCounters()
    d.record(2, input: 299, output: 20)
    _ = d.finish(at: 0)
    d.record(2, input: 0, output: 21)
    _ = d.finish(at: 1)
    d.record(2, input: 0, output: 22)
    _ = d.finish(at: 2)
    d.record(2, input: 500_000, output: 25)
    let restored = d.finish(at: 3)
    #expect(restored.input == 0 && restored.output == 3)
    d.record(2, input: 500_200, output: 50)
    let next = d.finish(at: 5)
    #expect(next.input == 100 && d.totalIn == 200 && d.totalOut == 30)
}

@Test func rankingCacheInvalidateAllowsImmediateRefresh() {
    var cache = RankingCache()
    func start(_ time: TimeInterval) -> Bool { cache.begin(at: time) }
    #expect(start(0))
    cache.finish(.empty, at: 1)
    #expect(!start(5))
    #expect(cache.ageSeconds(at: 6) == 5)
    cache.invalidate()
    #expect(cache.ageSeconds(at: 6) == nil)
    #expect(start(6))
}

@Test func collectInterfacesSkipsNamesWhenDisabled() {
    let header = MemoryLayout<if_msghdr2>.size
    let addrSize = MemoryLayout<sockaddr_dl>.size
    var iface = if_msghdr2()
    iface.ifm_msglen = UInt16(header + addrSize)
    iface.ifm_type = UInt8(RTM_IFINFO2)
    iface.ifm_flags = IFF_UP | IFF_RUNNING
    iface.ifm_index = 9
    iface.ifm_addrs = RTA_IFP
    iface.ifm_data.ifi_ibytes = 4096
    iface.ifm_data.ifi_obytes = 2048
    var link = sockaddr_dl()
    link.sdl_family = UInt8(AF_LINK)
    link.sdl_len = UInt8(addrSize)
    link.sdl_index = 9
    link.sdl_nlen = 3
    link.sdl_data.0 = 101 // 'e'
    link.sdl_data.1 = 110 // 'n'
    link.sdl_data.2 = 48  // '0'
    var meter = DeviceCounters()
    let bytes = withUnsafeBytes(of: iface) { Array($0) } + withUnsafeBytes(of: link) { Array($0) }
    let names = bytes.withUnsafeBytes { Sampler.collectInterfaces($0, counters: &meter, collectNames: false) }
    #expect(names.isEmpty)
    _ = meter.finish(at: 1)
    iface.ifm_data.ifi_ibytes = 8192
    let bytes2 = withUnsafeBytes(of: iface) { Array($0) } + withUnsafeBytes(of: link) { Array($0) }
    _ = bytes2.withUnsafeBytes { Sampler.collectInterfaces($0, counters: &meter, collectNames: false) }
    #expect(meter.finish(at: 2).input == 4096)
}

@Test @MainActor func networkNoiseFloorZeroesTinyBackgroundTraffic() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = PreferencesStore(defaults: defaults, hasBattery: true).settings
    let lowNet = NetworkSnapshot(uploadBytesPerSec: 120, downloadBytesPerSec: 511, sessionUploadBytes: 0, sessionDownloadBytes: 0, activeInterfaces: [])
    let lowSnap = MetricsSnapshot(cpu: .empty, memory: .empty, network: lowNet, disk: .empty, battery: .empty)
    let lowModel = MonitorStatusRenderer.makeModuleModel(.network, snapshot: lowSnap, settings: settings)
    #expect(lowModel.content == .network(style: .upDown, up: "0 B", down: "0 B", unit: .bytes))
    let realNet = NetworkSnapshot(uploadBytesPerSec: 512, downloadBytesPerSec: 2048, sessionUploadBytes: 0, sessionDownloadBytes: 0, activeInterfaces: [])
    let realSnap = MetricsSnapshot(cpu: .empty, memory: .empty, network: realNet, disk: .empty, battery: .empty)
    let realModel = MonitorStatusRenderer.makeModuleModel(.network, snapshot: realSnap, settings: settings)
    #expect(realModel.content == .network(style: .upDown, up: "512B", down: "2.0K", unit: .bytes))
}

@Test func metricsHistoryRingBufferAndDedup() {
    var ring = RingBuffer<Int>(capacity: 3)
    ring.append(1)
    ring.append(2)
    ring.append(3)
    ring.append(4)
    #expect(ring.orderedValues == [2, 3, 4])
    #expect(ring.latest == 4)
    ring.clear()
    #expect(ring.isEmpty && ring.latest == nil)

    var history = MetricsHistory()
    let gpu = GPUSnapshot(isAvailable: true, utilizationRatio: 0.42, rendererRatio: 0.4, tilerRatio: 0.2, inUseMemoryBytes: 512, modelName: "M5")
    let snap = MetricsSnapshot(
        cpu: CPUSnapshot(totalRatio: 0.5, userRatio: 0.3, systemRatio: 0.2, temperatureCelsius: 40, peakTemperatureCelsius: 45, sensorCount: 6),
        memory: MemorySnapshot(totalBytes: 100, appBytes: 30, wiredBytes: 10, compressedBytes: 5, cachedBytes: 10, usedBytes: 45),
        network: NetworkSnapshot(uploadBytesPerSec: 100, downloadBytesPerSec: 500, sessionUploadBytes: 0, sessionDownloadBytes: 0, activeInterfaces: ["en0"]),
        disk: .empty,
        battery: .empty,
        gpu: gpu
    )
    let onlyCPU = SampleMask(includeCPU: true, includeCPUTemp: false, includeMemory: false, includeNetwork: false, includeDiskIO: false, includeBattery: false, includeInterfaceNames: false, forceSlowSensors: false)
    history.record(snap, mask: onlyCPU, at: 10.0)
    history.record(snap, mask: .all, at: 10.5) // 去重间隔内跳过
    #expect(history.cpu.count == 1)
    #expect(history.gpu.isEmpty && history.memory.isEmpty && history.netDown.isEmpty)
    history.record(snap, mask: .all, at: 11.0)
    #expect(history.cpu.count == 2 && history.gpu.count == 1 && history.memory.count == 1 && history.netDown.count == 1)
    history.clear()
    #expect(history.cpu.isEmpty && history.gpu.isEmpty)
}

@Test func collectInterfacesFiltersToPrimaryIndex() {
    func makeFrame(index: UInt16, n2: UInt8, inBytes: UInt64, outBytes: UInt64) -> [UInt8] {
        let header = MemoryLayout<if_msghdr2>.size
        let addrSize = MemoryLayout<sockaddr_dl>.size
        var iface = if_msghdr2()
        iface.ifm_msglen = UInt16(header + addrSize)
        iface.ifm_type = UInt8(RTM_IFINFO2)
        iface.ifm_flags = IFF_UP | IFF_RUNNING
        iface.ifm_index = index
        iface.ifm_addrs = RTA_IFP
        iface.ifm_data.ifi_ibytes = inBytes
        iface.ifm_data.ifi_obytes = outBytes
        var link = sockaddr_dl()
        link.sdl_family = UInt8(AF_LINK)
        link.sdl_len = UInt8(addrSize)
        link.sdl_index = index
        link.sdl_nlen = 3
        link.sdl_data.0 = 101 // 'e'
        link.sdl_data.1 = 110 // 'n'
        link.sdl_data.2 = Int8(n2)
        return withUnsafeBytes(of: iface) { Array($0) } + withUnsafeBytes(of: link) { Array($0) }
    }

    let first = makeFrame(index: 8, n2: 48, inBytes: 1000, outBytes: 100) + makeFrame(index: 9, n2: 49, inBytes: 2000, outBytes: 200)
    let second = makeFrame(index: 8, n2: 48, inBytes: 1500, outBytes: 200) + makeFrame(index: 9, n2: 49, inBytes: 5000, outBytes: 900)

    var primaryMeter = DeviceCounters()
    let names1 = first.withUnsafeBytes { Sampler.collectInterfaces($0, counters: &primaryMeter, collectNames: true, filterIndex: 8) }
    _ = primaryMeter.finish(at: 1)
    _ = second.withUnsafeBytes { Sampler.collectInterfaces($0, counters: &primaryMeter, collectNames: true, filterIndex: 8) }
    let primaryRate = primaryMeter.finish(at: 2)
    #expect(names1 == ["en0"])
    #expect(primaryRate.input == 500 && primaryRate.output == 100)

    var allMeter = DeviceCounters()
    let namesAll = first.withUnsafeBytes { Sampler.collectInterfaces($0, counters: &allMeter, collectNames: true, filterIndex: nil) }
    _ = allMeter.finish(at: 1)
    _ = second.withUnsafeBytes { Sampler.collectInterfaces($0, counters: &allMeter, collectNames: true, filterIndex: nil) }
    let allRate = allMeter.finish(at: 2)
    #expect(namesAll == ["en0", "en1"])
    #expect(allRate.input == 3500 && allRate.output == 800)
}

@Test func batteryHealthComputationClamping() {
    #expect(Sampler.computeBatteryHealthPercent(nominalOrMaxMAh: 4810, designMAh: 4629) == 100)
    #expect(Sampler.computeBatteryHealthPercent(nominalOrMaxMAh: 3980, designMAh: 4629) == 86)
    #expect(Sampler.computeBatteryHealthPercent(nominalOrMaxMAh: 0, designMAh: 4629) == nil)
    #expect(Sampler.computeBatteryHealthPercent(nominalOrMaxMAh: 4000, designMAh: 0) == nil)
}

@Test @MainActor func gpuStatusBarRenderingAndDefaultWidthPreserved() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var settings = PreferencesStore(defaults: defaults, hasBattery: true).settings
    #expect(!settings.showGPU)
    #expect(!settings.showGPUTemp)
    #expect(!settings.showSSDTemp)
    #expect(!settings.showBatteryTemp)

    // Split CPU (26pt) matches GPU (26pt); CPU Temp is its own independent tile (28pt)
    #expect(MonitorStatusRenderer.moduleContentWidth(.cpu, settings: settings) == 26.0)
    #expect(MonitorStatusRenderer.moduleContentWidth(.gpu, settings: settings) == 26.0)
    #expect(MonitorStatusRenderer.moduleContentWidth(.cpuTemp, settings: settings) == 28.0)
    #expect(MonitorStatusRenderer.moduleContentWidth(.gpuTemp, settings: settings) == 28.0)
    #expect(MonitorStatusRenderer.moduleContentWidth(.ssdTemp, settings: settings) == 28.0)
    #expect(MonitorStatusRenderer.moduleContentWidth(.batteryTemp, settings: settings) == 28.0)

    let defaultWidth = MonitorStatusRenderer.slotWidth(modules: [.network, .cpu, .cpuTemp, .memory, .battery], settings: settings)
    #expect(defaultWidth == 222.0)

    var compactSettings = settings
    compactSettings.memoryStyle = .barPercentAndBytes
    #expect(MonitorStatusRenderer.slotWidth(modules: [.network, .cpu, .cpuTemp, .memory, .battery], settings: compactSettings) == 196.0)

    settings.showGPU = true
    settings.appearanceStyle = .pressureColor
    let gpuWidth = MonitorStatusRenderer.slotWidth(modules: [.network, .cpu, .cpuTemp, .gpu, .memory, .battery], settings: settings)
    #expect(gpuWidth == 253.0)

    let normalSnap = MetricsSnapshot(
        cpu: CPUSnapshot(totalRatio: 0.22, userRatio: 0.15, systemRatio: 0.07, temperatureCelsius: 38.0, peakTemperatureCelsius: 42.0, sensorCount: 6),
        memory: MemorySnapshot(totalBytes: 100, appBytes: 30, wiredBytes: 10, compressedBytes: 10, cachedBytes: 10, usedBytes: 50, pressureLevel: 1),
        network: .empty,
        disk: DiskIOSnapshot(readBytesPerSec: 0, writeBytesPerSec: 0, sessionReadBytes: 0, sessionWriteBytes: 0, temperatureCelsius: 32.0),
        battery: BatterySnapshot(isPresent: true, watts: -4.0, systemWatts: nil, isCharging: false, externalConnected: false, fullyCharged: false, capacityPercent: 78, timeRemainingMinutes: nil, cycleCount: 2, adapterWatts: 0, temperatureCelsius: 26.0),
        gpu: GPUSnapshot(isAvailable: true, utilizationRatio: 0.20, rendererRatio: 0.20, tilerRatio: 0.1, inUseMemoryBytes: nil, modelName: nil, temperatureCelsius: 36.0)
    )
    #expect(MonitorStatusRenderer.makeModuleModel(.cpu, snapshot: normalSnap, settings: settings).alertTier == 0)
    #expect(MonitorStatusRenderer.makeModuleModel(.gpu, snapshot: normalSnap, settings: settings).alertTier == 0)
    #expect(MonitorStatusRenderer.makeModuleModel(.memory, snapshot: normalSnap, settings: settings).alertTier == 0)
    #expect(MonitorStatusRenderer.makeModuleModel(.battery, snapshot: normalSnap, settings: settings).alertTier == 0)

    let yellowSnap = MetricsSnapshot(
        cpu: CPUSnapshot(totalRatio: 0.62, userRatio: 0.4, systemRatio: 0.22, temperatureCelsius: 68.0, peakTemperatureCelsius: 72.0, sensorCount: 6),
        memory: MemorySnapshot(totalBytes: 100, appBytes: 40, wiredBytes: 15, compressedBytes: 15, cachedBytes: 10, usedBytes: 70, pressureLevel: 1),
        network: .empty,
        disk: DiskIOSnapshot(readBytesPerSec: 0, writeBytesPerSec: 0, sessionReadBytes: 0, sessionWriteBytes: 0, temperatureCelsius: 48.0),
        battery: BatterySnapshot(isPresent: true, watts: -6.0, systemWatts: nil, isCharging: false, externalConnected: false, fullyCharged: false, capacityPercent: 25, timeRemainingMinutes: nil, cycleCount: 2, adapterWatts: 0, temperatureCelsius: 36.0),
        gpu: GPUSnapshot(isAvailable: true, utilizationRatio: 0.58, rendererRatio: 0.58, tilerRatio: 0.3, inUseMemoryBytes: nil, modelName: nil, temperatureCelsius: 68.0)
    )
    #expect(MonitorStatusRenderer.makeModuleModel(.cpu, snapshot: yellowSnap, settings: settings).alertTier == 1)
    #expect(MonitorStatusRenderer.makeModuleModel(.cpuTemp, snapshot: yellowSnap, settings: settings).alertTier == 1)
    #expect(MonitorStatusRenderer.makeModuleModel(.gpu, snapshot: yellowSnap, settings: settings).alertTier == 1)
    #expect(MonitorStatusRenderer.makeModuleModel(.gpuTemp, snapshot: yellowSnap, settings: settings).alertTier == 1)
    #expect(MonitorStatusRenderer.makeModuleModel(.memory, snapshot: yellowSnap, settings: settings).alertTier == 0)
    #expect(MonitorStatusRenderer.makeModuleModel(.ssdTemp, snapshot: yellowSnap, settings: settings).alertTier == 0)
    #expect(MonitorStatusRenderer.makeModuleModel(.battery, snapshot: yellowSnap, settings: settings).alertTier == 1)
    #expect(MonitorStatusRenderer.makeModuleModel(.batteryTemp, snapshot: yellowSnap, settings: settings).alertTier == 1)

    let orangeSnap = MetricsSnapshot(
        cpu: CPUSnapshot(totalRatio: 0.80, userRatio: 0.6, systemRatio: 0.2, temperatureCelsius: 80.0, peakTemperatureCelsius: 84.0, sensorCount: 6),
        memory: MemorySnapshot(totalBytes: 100, appBytes: 30, wiredBytes: 10, compressedBytes: 10, cachedBytes: 10, usedBytes: 50, pressureLevel: 2),
        network: .empty,
        disk: DiskIOSnapshot(readBytesPerSec: 0, writeBytesPerSec: 0, sessionReadBytes: 0, sessionWriteBytes: 0, temperatureCelsius: 58.0),
        battery: BatterySnapshot(isPresent: true, watts: -8.0, systemWatts: nil, isCharging: false, externalConnected: false, fullyCharged: false, capacityPercent: 15, timeRemainingMinutes: nil, cycleCount: 2, adapterWatts: 0, temperatureCelsius: 40.0),
        gpu: GPUSnapshot(isAvailable: true, utilizationRatio: 0.78, rendererRatio: 0.78, tilerRatio: 0.4, inUseMemoryBytes: nil, modelName: nil, temperatureCelsius: 78.0)
    )
    let warnModel = MonitorStatusRenderer.makeModuleModel(.gpu, snapshot: orangeSnap, settings: settings)
    #expect(warnModel.alertTier == 2)
    #expect(warnModel.content == .gpu(style: .compact, usageText: "78%", percent: 0))
    #expect(MonitorStatusRenderer.makeModuleModel(.cpuTemp, snapshot: orangeSnap, settings: settings).alertTier == 3)
    #expect(MonitorStatusRenderer.makeModuleModel(.memory, snapshot: orangeSnap, settings: settings).alertTier == 1)
    #expect(MonitorStatusRenderer.makeModuleModel(.gpuTemp, snapshot: orangeSnap, settings: settings).alertTier == 2)
    #expect(MonitorStatusRenderer.makeModuleModel(.ssdTemp, snapshot: orangeSnap, settings: settings).alertTier == 0)
    #expect(MonitorStatusRenderer.makeModuleModel(.battery, snapshot: orangeSnap, settings: settings).alertTier == 2)
    #expect(MonitorStatusRenderer.makeModuleModel(.batteryTemp, snapshot: orangeSnap, settings: settings).alertTier == 2)

    let critSnap = MetricsSnapshot(
        cpu: CPUSnapshot(totalRatio: 0.91, userRatio: 0.7, systemRatio: 0.21, temperatureCelsius: 92.0, peakTemperatureCelsius: 95.0, sensorCount: 6),
        memory: MemorySnapshot(totalBytes: 100, appBytes: 50, wiredBytes: 25, compressedBytes: 15, cachedBytes: 5, usedBytes: 90, pressureLevel: 4),
        network: .empty,
        disk: DiskIOSnapshot(readBytesPerSec: 0, writeBytesPerSec: 0, sessionReadBytes: 0, sessionWriteBytes: 0, temperatureCelsius: 72.0),
        battery: BatterySnapshot(isPresent: true, watts: 32.0, systemWatts: nil, isCharging: true, externalConnected: true, fullyCharged: false, capacityPercent: 60, timeRemainingMinutes: nil, cycleCount: 2, adapterWatts: 70, temperatureCelsius: 46.0),
        gpu: GPUSnapshot(isAvailable: true, utilizationRatio: 0.92, rendererRatio: 0.92, tilerRatio: 0.5, inUseMemoryBytes: nil, modelName: nil, temperatureCelsius: 91.0)
    )
    #expect(MonitorStatusRenderer.makeModuleModel(.cpu, snapshot: critSnap, settings: settings).alertTier == 3)
    #expect(MonitorStatusRenderer.makeModuleModel(.cpuTemp, snapshot: critSnap, settings: settings).alertTier == 3)
    #expect(MonitorStatusRenderer.makeModuleModel(.gpu, snapshot: critSnap, settings: settings).alertTier == 3)
    #expect(MonitorStatusRenderer.makeModuleModel(.gpuTemp, snapshot: critSnap, settings: settings).alertTier == 3)
    #expect(MonitorStatusRenderer.makeModuleModel(.memory, snapshot: critSnap, settings: settings).alertTier == 3)
    #expect(MonitorStatusRenderer.makeModuleModel(.ssdTemp, snapshot: critSnap, settings: settings).alertTier == 3)
    #expect(MonitorStatusRenderer.makeModuleModel(.battery, snapshot: critSnap, settings: settings).alertTier == 4)
    #expect(MonitorStatusRenderer.makeModuleModel(.batteryTemp, snapshot: critSnap, settings: settings).alertTier == 3)
}

@Test func loadAndTemperatureBoundaries() {
    let cpu = AlertThresholds.cpuUsage
    #expect(cpu.tier(for: 0.5999) == 0)
    #expect(cpu.tier(for: 0.60) == 1)
    #expect(cpu.tier(for: 0.75) == 2)
    #expect(cpu.tier(for: 0.90) == 3)
    let die = AlertThresholds.cpuTemperature
    #expect(die.tier(for: 64.99) == 0)
    #expect(die.tier(for: 65) == 1)
    #expect(die.tier(for: 79.99) == 1)
    #expect(die.tier(for: 80) == 3)
    let ssd = AlertThresholds.ssdTemperature
    #expect(ssd.tier(for: nil) == 0)
    #expect(ssd.tier(for: 59.99) == 0)
    #expect(ssd.tier(for: 60) == 1)
    #expect(ssd.tier(for: 69.99) == 1)
    #expect(ssd.tier(for: 70) == 3)
}

@Test @MainActor func memoryAlertsFollowSystemPressureAtAnyUsage() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var settings = PreferencesStore(defaults: defaults, hasBattery: false).settings
    for (level, expectedTier) in [(0, 0), (1, 0), (2, 1), (4, 3), (99, 0)] {
        for used: UInt64 in [20, 70, 95] {
            let memory = MemorySnapshot(totalBytes: 100, appBytes: used, wiredBytes: 0, compressedBytes: 0,
                                        cachedBytes: 0, usedBytes: used, pressureLevel: level)
            let snapshot = MetricsSnapshot(cpu: .empty, memory: memory, network: .empty, disk: .empty, battery: .empty)
            settings.appearanceStyle = .pressureColor
            let model = MonitorStatusRenderer.makeModuleModel(.memory, snapshot: snapshot, settings: settings)
            #expect(model.alertTier == expectedTier)
            #expect(memory.usedPercentageInt == Int(used))
            if level == 0 || level == 99 { #expect(memory.pressureLabel == "—") }
            settings.appearanceStyle = .monochrome
            #expect(MonitorStatusRenderer.makeModuleModel(.memory, snapshot: snapshot, settings: settings).alertTier == 0)
        }
    }
}

@Test @MainActor func preferencesPersistExtraTempModulesAndRestore() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = PreferencesStore(defaults: defaults, hasBattery: true)
    prefs.settings.showGPUTemp = true
    prefs.settings.showSSDTemp = true
    prefs.settings.showBatteryTemp = true
    prefs.save()
    let restored = PreferencesStore(defaults: defaults, hasBattery: true)
    #expect(restored.settings.showGPUTemp)
    #expect(restored.settings.showSSDTemp)
    #expect(restored.settings.showBatteryTemp)
    #expect(!restored.settings.usesDefaultMonitors)
    restored.settings.restoreDefaultMonitors()
    #expect(restored.settings.usesDefaultMonitors)
    #expect(!restored.settings.showGPUTemp && !restored.settings.showSSDTemp && !restored.settings.showBatteryTemp)
}

@Test @MainActor func popoverLazyRankingAndInPlaceRefresh() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let controller = DashboardPopoverController(preferences: PreferencesStore(defaults: defaults, hasBattery: true))
    var requests = 0
    controller.onRequestTopProcesses = { requests += 1 }
    controller.triggerRankingIfNeeded()
    #expect(requests == 1)
    controller.setTopProcesses(.init(topCPU: [], topMemory: [.init(name: "Test", cpuPercent: 0, memoryBytes: 1024)]))
    controller.triggerRankingIfNeeded()
    #expect(requests == 1)
    controller.refreshTopProcessesNow()
    #expect(requests == 2)
}

@Test @MainActor func preferencesPersistGPUAndNetworkScope() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = PreferencesStore(defaults: defaults, hasBattery: true)
    #expect(!prefs.settings.showGPU)
    #expect(prefs.settings.networkScope == .primary)
    prefs.settings.showGPU = true
    prefs.settings.networkScope = .allPhysical
    prefs.save()
    let restored = PreferencesStore(defaults: defaults, hasBattery: true)
    #expect(restored.settings.showGPU)
    #expect(restored.settings.networkScope == .allPhysical)
}

@Test func allLocalizationFilesHaveMatchingKeys() {
    let codes = ["en", "zh-Hans", "zh-Hant", "ja"]
    let en = L10n.loadStrings(for: "en")
    #expect(en.count > 100)
    let expectedKeys = Set(en.keys)
    for code in codes {
        let table = L10n.loadStrings(for: code)
        let keys = Set(table.keys)
        let missing = expectedKeys.subtracting(keys)
        let extra = keys.subtracting(expectedKeys)
        let empty = table.filter { $0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map(\.key)
        #expect(missing.isEmpty, "Missing keys in \(code): \(missing.sorted())")
        #expect(extra.isEmpty, "Extra keys in \(code): \(extra.sorted())")
        #expect(empty.isEmpty, "Empty values in \(code): \(empty.sorted())")
    }
}

@Test func systemLanguageResolutionMapping() {
    #expect(L10n.resolveSystemCode(preferredLanguages: ["zh-Hans-CN"]) == "zh-Hans")
    #expect(L10n.resolveSystemCode(preferredLanguages: ["zh-Hant-TW"]) == "zh-Hant")
    #expect(L10n.resolveSystemCode(preferredLanguages: ["zh-HK"]) == "zh-Hant")
    #expect(L10n.resolveSystemCode(preferredLanguages: ["ja-JP"]) == "ja")
    #expect(L10n.resolveSystemCode(preferredLanguages: ["en-US"]) == "en")
    #expect(L10n.resolveSystemCode(preferredLanguages: ["fr-FR"]) == "en")
}

@Test @MainActor func preferencesPersistAppLanguage() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = PreferencesStore(defaults: defaults, hasBattery: true)
    #expect(prefs.settings.language == .system)
    prefs.settings.language = .ja
    prefs.save()
    let restored = PreferencesStore(defaults: defaults, hasBattery: true)
    #expect(restored.settings.language == .ja)
}

@Test func localizedCompactBatteryWordsFitAllLanguages() {
    for lang: AppLanguage in [.en, .zhHans, .zhHant, .ja] {
        let full = L10n.tr("battery.full", language: lang)
        let hold = L10n.tr("battery.hold", language: lang)
        #expect(!full.isEmpty && full.count <= 6)
        #expect(!hold.isEmpty && hold.count <= 6)
    }
}

@Test @MainActor func dynamicColorSlotAdaptsToLightAndDarkWithoutRebuildingImage() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var settings = PreferencesStore(defaults: defaults, hasBattery: true).settings
    settings.appearanceStyle = .pressureColor
    let modules: [MonitorModule] = [.network, .cpu, .memory, .battery]
    let snap = MetricsSnapshot(
        cpu: CPUSnapshot(totalRatio: 0.62, userRatio: 0.40, systemRatio: 0.22, temperatureCelsius: 55.0, peakTemperatureCelsius: 60.0, sensorCount: 4),
        memory: MemorySnapshot(totalBytes: 100, appBytes: 40, wiredBytes: 15, compressedBytes: 15, cachedBytes: 10, usedBytes: 70, pressureLevel: 1),
        network: .empty,
        disk: .empty,
        battery: BatterySnapshot(isPresent: true, watts: -6.0, systemWatts: nil, isCharging: false, externalConnected: false, fullyCharged: false, capacityPercent: 25, timeRemainingMinutes: nil, cycleCount: 2, adapterWatts: 0, temperatureCelsius: 30.0),
        gpu: .empty
    )
    let renderer = MonitorStatusRenderer.SlotRenderer(modules: modules)
    let image = try #require(renderer.updatedImage(
        snapshot: snap, settings: settings, scale: 2, mixedScales: false
    ))
    #expect(!image.isTemplate)

    func renderBytes(_ appearanceName: NSAppearance.Name) throws -> (Data, Int) {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int((image.size.width * 2).rounded()),
            pixelsHigh: Int((image.size.height * 2).rounded()),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        rep.size = image.size
        let ctx = try #require(NSGraphicsContext(bitmapImageRep: rep))
        let appearance = try #require(NSAppearance(named: appearanceName))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        appearance.performAsCurrentDrawingAppearance {
            image.draw(in: NSRect(origin: .zero, size: image.size), from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        ctx.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        let ptr = try #require(rep.bitmapData)
        let length = rep.bytesPerRow * rep.pixelsHigh
        let data = Data(bytes: ptr, count: length)
        var nonZeroAlpha = 0
        var i = 3
        while i < length {
            if ptr[i] > 0 { nonZeroAlpha += 1 }
            i += 4
        }
        return (data, nonZeroAlpha)
    }

    let (lightData, lightAlpha) = try renderBytes(.aqua)
    let (darkData, darkAlpha) = try renderBytes(.darkAqua)
    #expect(lightAlpha > 0)
    #expect(darkAlpha > 0)
    #expect(lightData != darkData)
    let (lightAgain, _) = try renderBytes(.aqua)
    #expect(lightAgain == lightData)
}

@MainActor
private func renderedPixels(_ image: NSImage, scale: CGFloat) throws -> Data {
    let width = Int(image.size.width * scale)
    let height = Int(image.size.height * scale)
    let rep = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: width * 4, bitsPerPixel: 32
    ))
    rep.size = image.size
    let context = try #require(NSGraphicsContext(bitmapImageRep: rep))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    let rect = NSRect(origin: .zero, size: image.size)
    context.cgContext.clear(rect)
    image.draw(in: rect)
    context.flushGraphics()
    return Data(bytes: try #require(rep.bitmapData), count: rep.bytesPerRow * height)
}

@Test @MainActor func incrementalTemplatesMatchFullRedrawAndKeepPriorFrames() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var settings = PreferencesStore(defaults: defaults, hasBattery: true).settings
    settings.appearanceStyle = .monochrome
    let modules = MonitorModule.visualOrder
    let renderer = MonitorStatusRenderer.SlotRenderer(modules: modules)
    for scale: CGFloat in [1, 2, 3] {
        var first: (NSImage, Data)?
        for percent in [100, 9, 83, 0, 100] {
            let load = Double(percent) / 100
            let snap = MetricsSnapshot(
                cpu: CPUSnapshot(
                    totalRatio: load, userRatio: load, systemRatio: 0,
                    temperatureCelsius: Double(percent), peakTemperatureCelsius: nil, sensorCount: 1
                ),
                memory: .empty,
                network: NetworkSnapshot(
                    uploadBytesPerSec: Double(percent) * 100_000, downloadBytesPerSec: 905,
                    sessionUploadBytes: 0, sessionDownloadBytes: 0, activeInterfaces: []
                ),
                disk: .empty,
                battery: BatterySnapshot(
                    isPresent: true, watts: -8.3, systemWatts: nil, isCharging: percent == 9,
                    externalConnected: percent == 9, fullyCharged: false, capacityPercent: percent,
                    timeRemainingMinutes: nil, cycleCount: 2, adapterWatts: 0
                ),
                gpu: GPUSnapshot(
                    isAvailable: true, utilizationRatio: 1 - load, rendererRatio: 0, tilerRatio: 0,
                    inUseMemoryBytes: nil, modelName: nil, temperatureCelsius: 100 - Double(percent)
                )
            )
            let frame = try #require(renderer.updatedImage(
                snapshot: snap, settings: settings, scale: scale, mixedScales: false
            ))
            #expect(frame.isTemplate)
            #expect(renderer.updatedImage(snapshot: snap, settings: settings, scale: scale, mixedScales: false) == nil)
            let model = MonitorStatusRenderer.makeSlotModel(modules: modules, snapshot: snap, settings: settings)
            let full = MonitorStatusRenderer.renderSlot(modules: modules, model: model, settings: settings, scale: scale)
            let actual = try renderedPixels(frame, scale: scale)
            let expected = try renderedPixels(full, scale: scale)
            #expect(actual == expected)
            #expect(actual.contains(where: { $0 != 0 }))
            if first == nil {
                first = (frame, actual)
            } else if percent != 100 {
                #expect(actual != first?.1)
            }
        }
        let (original, saved) = try #require(first)
        let redrawn = try renderedPixels(original, scale: scale)
        #expect(redrawn == saved)
    }
}

@Test @MainActor func statusRendererHandlesPressureChangesAndMixedScales() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var settings = PreferencesStore(defaults: defaults, hasBattery: true).settings
    settings.appearanceStyle = .pressureColor
    let renderer = MonitorStatusRenderer.SlotRenderer(modules: [.cpu, .memory])
    func frame(pressure: Int, mixed: Bool = false, force: Bool = false) -> NSImage? {
        let memory = MemorySnapshot(totalBytes: 100, appBytes: 40, wiredBytes: 10, compressedBytes: 5,
                                    cachedBytes: 5, usedBytes: 55, pressureLevel: pressure)
        let snap = MetricsSnapshot(cpu: .empty, memory: memory, network: .empty, disk: .empty, battery: .empty)
        return renderer.updatedImage(snapshot: snap, settings: settings, scale: 2, mixedScales: mixed, force: force)
    }
    let normal = try #require(frame(pressure: 1))
    #expect(normal.isTemplate)
    #expect(frame(pressure: 1) == nil)
    let yellow = try #require(frame(pressure: 2))
    #expect(!yellow.isTemplate)
    let warning = try renderedPixels(yellow, scale: 2)
    let red = try #require(frame(pressure: 4))
    #expect(!red.isTemplate)
    let critical = try renderedPixels(red, scale: 2)
    #expect(warning != critical)
    let restored = try #require(frame(pressure: 1))
    #expect(restored.isTemplate)
    let oldWarning = try renderedPixels(yellow, scale: 2)
    #expect(oldWarning == warning)
    let vector = try #require(frame(pressure: 1, mixed: true))
    let expected = try renderedPixels(vector, scale: 2)
    let actual = try renderedPixels(restored, scale: 2)
    #expect(actual == expected)
    #expect(frame(pressure: 1) != nil)
    #expect(frame(pressure: 1, force: true) != nil)
}

#if DEBUG
@Test @MainActor func popoverLazySettingsAndIdleUnload() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let controller = DashboardPopoverController(preferences: PreferencesStore(defaults: defaults, hasBattery: true))
    let aqua = try #require(NSAppearance(named: .aqua))

    #expect(!controller.isShown)
    #expect(!controller.isPopoverLoadedForTesting)
    _ = controller.makeSnapshotView(tab: 0, snapshot: .empty, history: MetricsHistory(), top: .empty, appearance: aqua)
    #expect(controller.isViewLoadedForTesting)
    #expect(controller.isOverviewLoadedForTesting)
    #expect(!controller.isSettingsLoadedForTesting)

    _ = controller.makeSnapshotView(tab: 1, snapshot: .empty, history: MetricsHistory(), top: .empty, appearance: aqua)
    #expect(controller.isViewLoadedForTesting)
    #expect(!controller.isOverviewLoadedForTesting)
    #expect(controller.isSettingsLoadedForTesting)
    controller.reloadLocalization()
    #expect(!controller.isOverviewLoadedForTesting)
    #expect(controller.isSettingsLoadedForTesting)

    controller.unloadViewsIfClosed()
    #expect(!controller.isPopoverLoadedForTesting)
    #expect(!controller.isViewLoadedForTesting)
    #expect(!controller.isSettingsLoadedForTesting)

    // Safe no-ops after unload
    controller.update(snapshot: .empty, history: MetricsHistory(), isCollapsed: false)
    controller.syncSettingsUI()
    controller.setTopProcesses(.empty)
    #expect(!controller.isPopoverLoadedForTesting)

    _ = controller.makeSnapshotView(tab: 0, snapshot: .empty, history: MetricsHistory(), top: .empty, appearance: aqua)
    #expect(controller.isOverviewLoadedForTesting)
    #expect(controller.isPopoverLoadedForTesting)
    controller.unloadViewsIfClosed()
}
#endif

@Test @MainActor func coloredAlertKeepsCaptionsCrispAndBatteryDigitsVisible() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var settings = PreferencesStore(defaults: defaults, hasBattery: true).settings
    settings.appearanceStyle = .pressureColor
    settings.memoryStyle = .barPercentAndBytes
    settings.showNetwork = true
    settings.showCPU = true
    settings.showCPUTemp = true
    settings.showGPU = true
    settings.showSSDTemp = true
    settings.showMemory = true
    settings.showBattery = true
    settings.showBatteryTemp = true

    let modules: [MonitorModule] = [.network, .cpu, .cpuTemp, .gpu, .ssdTemp, .memory, .battery, .batteryTemp]
    let snap = MetricsSnapshot(
        cpu: CPUSnapshot(totalRatio: 0.14, userRatio: 0.10, systemRatio: 0.04, temperatureCelsius: 50.0, peakTemperatureCelsius: 52.0, sensorCount: 6),
        memory: MemorySnapshot(totalBytes: 24_000_000_000, appBytes: 6_000_000_000, wiredBytes: 2_300_000_000, compressedBytes: 2_000_000_000, cachedBytes: 4_000_000_000, usedBytes: 10_300_000_000, pressureLevel: 1),
        network: NetworkSnapshot(uploadBytesPerSec: 464 * 1024, downloadBytesPerSec: 10 * 1024, sessionUploadBytes: 0, sessionDownloadBytes: 0, activeInterfaces: ["en0"]),
        disk: DiskIOSnapshot(readBytesPerSec: 0, writeBytesPerSec: 0, sessionReadBytes: 0, sessionWriteBytes: 0, temperatureCelsius: 60.0),
        battery: BatterySnapshot(isPresent: true, watts: 0.0, systemWatts: nil, isCharging: false, externalConnected: true, fullyCharged: false, capacityPercent: 80, timeRemainingMinutes: nil, cycleCount: 2, adapterWatts: 70, temperatureCelsius: 26.0),
        gpu: GPUSnapshot(isAvailable: true, utilizationRatio: 0.36, rendererRatio: 0.36, tilerRatio: 0.18, inUseMemoryBytes: nil, modelName: "Apple M5")
    )
    let model = MonitorStatusRenderer.makeSlotModel(modules: modules, snapshot: snap, settings: settings)
    let dark = try #require(NSAppearance(named: .darkAqua))
    let image = MonitorStatusRenderer.renderSlot(modules: modules, model: model, settings: settings, appearance: dark, scale: 2.0)
    #expect(!image.isTemplate)

    let scale = 2
    let w = Int(image.size.width.rounded()) * scale
    let h = Int(image.size.height.rounded()) * scale
    let rep = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: w,
        pixelsHigh: h,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ))
    rep.size = image.size
    let ctx = try #require(NSGraphicsContext(bitmapImageRep: rep))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    // Dark blue-gray translucent menu bar background (#4d607c)
    NSColor(calibratedRed: 77.0 / 255.0, green: 96.0 / 255.0, blue: 124.0 / 255.0, alpha: 1.0).setFill()
    NSRect(origin: .zero, size: image.size).fill()
    dark.performAsCurrentDrawingAppearance {
        image.draw(in: NSRect(origin: .zero, size: image.size), from: .zero, operation: .sourceOver, fraction: 1.0)
    }
    ctx.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()

    let ptr = try #require(rep.bitmapData)
    let bpr = rep.bytesPerRow
    func pixel(_ px: Int, _ pyFromTop: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
        let off = pyFromTop * bpr + px * 4
        return (ptr[off], ptr[off + 1], ptr[off + 2])
    }

    // 1. Caption band for CPU / CPU T / GPU / SSD (x=42..165pt, y_top=2..10pt)
    var maxCaptionLuma = 0
    for py in (2 * scale)..<(10 * scale) {
        for px in (42 * scale)..<(165 * scale) {
            let p = pixel(px, py)
            let minChannel = min(Int(p.r), min(Int(p.g), Int(p.b)))
            if minChannel > maxCaptionLuma { maxCaptionLuma = minChannel }
        }
    }
    #expect(maxCaptionLuma >= 195, "Expected crisp bright captions on dark menu bar, got min-channel peak \(maxCaptionLuma)")

    // 2. Battery inner fill area (x=211..225pt, y_top=8..14pt) must contain BOTH white fill AND dark cutout digits
    var brightFillCount = 0
    var darkCutoutCount = 0
    for py in (8 * scale)..<(14 * scale) {
        for px in (211 * scale)..<(225 * scale) {
            let p = pixel(px, py)
            if p.r > 230 && p.g > 230 && p.b > 230 {
                brightFillCount += 1
            } else if p.r < 150 && p.g < 160 && p.b < 180 {
                darkCutoutCount += 1
            }
        }
    }
    #expect(brightFillCount > 20, "Expected white battery fill pixels, got \(brightFillCount)")
    #expect(darkCutoutCount > 15, "Expected transparent cutout pixels for battery digits '80', got \(darkCutoutCount)")
}

@Test func memoryPressurePercentComputationAndFormatting() {
    #expect(Sampler.computeMemoryPressurePercent(freeLevelPercent: 0) == 100)
    #expect(Sampler.computeMemoryPressurePercent(freeLevelPercent: 82) == 18)
    #expect(Sampler.computeMemoryPressurePercent(freeLevelPercent: 100) == 0)
    #expect(Sampler.computeMemoryPressurePercent(freeLevelPercent: -1) == nil)
    #expect(Sampler.computeMemoryPressurePercent(freeLevelPercent: 101) == nil)

    let normal = MemorySnapshot(totalBytes: 100, appBytes: 30, wiredBytes: 10, compressedBytes: 10, cachedBytes: 10, usedBytes: 50, pressureLevel: 1, pressurePercent: 18)
    let warn = MemorySnapshot(totalBytes: 100, appBytes: 30, wiredBytes: 10, compressedBytes: 10, cachedBytes: 10, usedBytes: 50, pressureLevel: 2, pressurePercent: 72)
    let crit = MemorySnapshot(totalBytes: 100, appBytes: 30, wiredBytes: 10, compressedBytes: 10, cachedBytes: 10, usedBytes: 50, pressureLevel: 4, pressurePercent: 89)
    let noPct = MemorySnapshot(totalBytes: 100, appBytes: 30, wiredBytes: 10, compressedBytes: 10, cachedBytes: 10, usedBytes: 50, pressureLevel: 1, pressurePercent: nil)
    let onlyPct = MemorySnapshot(totalBytes: 100, appBytes: 30, wiredBytes: 10, compressedBytes: 10, cachedBytes: 10, usedBytes: 50, pressureLevel: 0, pressurePercent: 24)
    let none = MemorySnapshot(totalBytes: 100, appBytes: 30, wiredBytes: 10, compressedBytes: 10, cachedBytes: 10, usedBytes: 50, pressureLevel: 0, pressurePercent: nil)

    #expect(normal.pressureBadgeText == "\(normal.pressureLabel) 18%")
    #expect(warn.pressureBadgeText == "\(warn.pressureLabel) 72%")
    #expect(crit.pressureBadgeText == "\(crit.pressureLabel) 89%")
    #expect(noPct.pressureBadgeText == noPct.pressureLabel)
    #expect(onlyPct.pressureBadgeText == "24%")
    #expect(none.pressureBadgeText == "—")

    #expect(normal.pressureCompactText == "18%")
    #expect(noPct.pressureCompactText == "--%")
}

@Test @MainActor func mergedMemoryStylesMigrationAndHistory() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = PreferencesStore(defaults: defaults, hasBattery: true)
    #expect(prefs.settings.memoryStyle == .barUsageAndPressure)
    #expect(prefs.settings.usesDefaultMonitors)

    let defaultWidth = MonitorStatusRenderer.slotWidth(modules: [.network, .cpu, .cpuTemp, .memory, .battery], settings: prefs.settings)
    #expect(defaultWidth == 222.0)
    #expect(MonitorStatusRenderer.moduleContentWidth(.memory, settings: prefs.settings) == 59.0)

    prefs.settings.memoryStyle = .barPressureAndBytes
    #expect(MonitorStatusRenderer.moduleContentWidth(.memory, settings: prefs.settings) == 36.0)
    prefs.settings.memoryStyle = .barPercentAndPressure
    #expect(MonitorStatusRenderer.moduleContentWidth(.memory, settings: prefs.settings) == 36.0)
    prefs.settings.memoryStyle = .barPercentAndBytes
    #expect(MonitorStatusRenderer.moduleContentWidth(.memory, settings: prefs.settings) == 33.0)
    prefs.settings.memoryStyle = .pressure
    #expect(MonitorStatusRenderer.moduleContentWidth(.memory, settings: prefs.settings) == 28.0)

    // Make sure module models keep hidden readings empty so unchanged visible tiles do not redraw.
    var s = prefs.settings
    s.appearanceStyle = .pressureColor
    func snap(level: Int, pct: Int?, usedBytes: UInt64 = 10_737_418_240) -> MetricsSnapshot {
        MetricsSnapshot(
            cpu: .empty,
            memory: MemorySnapshot(totalBytes: 25_769_803_776, appBytes: usedBytes, wiredBytes: 0, compressedBytes: 0, cachedBytes: 0, usedBytes: usedBytes, pressureLevel: level, pressurePercent: pct),
            network: .empty,
            disk: .empty,
            battery: .empty
        )
    }

    s.memoryStyle = .barUsageAndPressure
    let mergedModel = MonitorStatusRenderer.makeModuleModel(.memory, snapshot: snap(level: 2, pct: 72), settings: s)
    #expect(mergedModel.alertTier == 1)
    #expect(mergedModel.content == .memory(style: .barUsageAndPressure, percentText: "42%", sizeText: "10.0G", pressureText: "72%", percent: 42))

    s.memoryStyle = .barPercentAndBytes
    let compactModel = MonitorStatusRenderer.makeModuleModel(.memory, snapshot: snap(level: 1, pct: 72), settings: s)
    #expect(compactModel.content == .memory(style: .barPercentAndBytes, percentText: "42%", sizeText: "10.0G", pressureText: "", percent: 42))

    s.memoryStyle = .barPercentAndPressure
    let pctPModel = MonitorStatusRenderer.makeModuleModel(.memory, snapshot: snap(level: 1, pct: 18), settings: s)
    #expect(pctPModel.content == .memory(style: .barPercentAndPressure, percentText: "42%", sizeText: "P18%", pressureText: "", percent: 42))

    s.memoryStyle = .barUsageAndPressure
    let renderer = MonitorStatusRenderer.SlotRenderer(modules: [.memory])
    #expect(renderer.updatedImage(snapshot: snap(level: 1, pct: 18), settings: s, scale: 2, mixedScales: false) != nil)
    #expect(renderer.updatedImage(snapshot: snap(level: 1, pct: 18), settings: s, scale: 2, mixedScales: false) == nil)
    #expect(renderer.updatedImage(snapshot: snap(level: 1, pct: 25), settings: s, scale: 2, mixedScales: false) != nil)

    // v4 -> v5 migrations
    func makeV4Suite(_ configure: (UserDefaults) -> Void) throws -> (PreferencesStore, UserDefaults, String) {
        let name = "local.MenuBarPulse.migrate." + UUID().uuidString
        let ud = try #require(UserDefaults(suiteName: name))
        ud.set(4, forKey: "mbp.prefsVersion")
        configure(ud)
        return (PreferencesStore(defaults: ud, hasBattery: true), ud, name)
    }

    let (m1, ud1, n1) = try makeV4Suite { ud in
        ud.set(true, forKey: "mbp.showMemory")
        ud.set(false, forKey: "mbp.showMemoryPressure")
        ud.set(MemoryStyle.barPercentAndBytes.rawValue, forKey: "mbp.memoryStyle")
    }
    defer { ud1.removePersistentDomain(forName: n1) }
    #expect(m1.settings.showMemory && m1.settings.memoryStyle == .barUsageAndPressure)
    #expect(ud1.object(forKey: "mbp.showMemoryPressure") == nil)

    let (m2, ud2, n2) = try makeV4Suite { ud in
        ud.set(false, forKey: "mbp.showMemory")
        ud.set(true, forKey: "mbp.showMemoryPressure")
        ud.set(MemoryStyle.barPercentAndBytes.rawValue, forKey: "mbp.memoryStyle")
    }
    defer { ud2.removePersistentDomain(forName: n2) }
    #expect(m2.settings.showMemory && m2.settings.memoryStyle == .pressure)
    #expect(ud2.object(forKey: "mbp.showMemoryPressure") == nil)

    let (m3, ud3, n3) = try makeV4Suite { ud in
        ud.set(true, forKey: "mbp.showMemory")
        ud.set(true, forKey: "mbp.showMemoryPressure")
        ud.set(MemoryStyle.usedBytes.rawValue, forKey: "mbp.memoryStyle")
    }
    defer { ud3.removePersistentDomain(forName: n3) }
    #expect(m3.settings.showMemory && m3.settings.memoryStyle == .barUsageAndPressure)

    let (m4, ud4, n4) = try makeV4Suite { ud in
        ud.set(true, forKey: "mbp.showMemory")
        ud.set(false, forKey: "mbp.showMemoryPressure")
        ud.set(MemoryStyle.usedBytes.rawValue, forKey: "mbp.memoryStyle")
    }
    defer { ud4.removePersistentDomain(forName: n4) }
    #expect(m4.settings.showMemory && m4.settings.memoryStyle == .usedBytes)

    var history = MetricsHistory()
    let memMask = SampleMask(includeCPU: false, includeCPUTemp: false, includeMemory: true, includeNetwork: false, includeDiskIO: false, includeBattery: false, includeInterfaceNames: false, forceSlowSensors: false)
    history.record(snap(level: 1, pct: 18), mask: memMask, at: 10.0)
    history.record(snap(level: 1, pct: nil), mask: memMask, at: 11.0)
    history.record(snap(level: 2, pct: 72), mask: memMask, at: 12.0)
    #expect(history.memory.count == 3)
    #expect(history.memoryPressure.orderedValues.map(\.value) == [0.18, 0.72])
    history.clear()
    #expect(history.memoryPressure.isEmpty)
}
