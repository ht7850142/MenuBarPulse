import AppKit
import Testing
@testable import MenuBarPulse

@Test @MainActor func invisibleChangesDoNotInvalidateTemplates() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var settings = PreferencesStore(defaults: defaults, hasBattery: true).settings
    let bar = MonitorStatusRenderer.SlotRenderer(modules: [.battery, .memory])
    func changed(_ used: UInt64, percent: Int = 80, watts: Double = -4, pressure: Int = 1) -> Bool {
        let snap = MetricsSnapshot(
            cpu: .empty, memory: MemorySnapshot(
                totalBytes: 24 * 1_073_741_824, appBytes: used, wiredBytes: 0, compressedBytes: 0,
                cachedBytes: 0, usedBytes: used, pressureLevel: pressure
            ), network: .empty, disk: .empty, battery: BatterySnapshot(
                isPresent: true, watts: watts, systemWatts: nil, isCharging: false,
                externalConnected: false, fullyCharged: false, capacityPercent: percent,
                timeRemainingMinutes: nil, cycleCount: 0, adapterWatts: 0
            )
        )
        return bar.updatedImage(snapshot: snap, settings: settings, scale: 2, mixedScales: false) != nil
    }
    settings.memoryStyle = .percentage
    settings.batteryStyle = .iconAndPercent
    let half: UInt64 = 12 * 1_073_741_824
    #expect(changed(half))
    #expect(!changed(half + 100_000_000)) // 12.0G → 12.1G，百分比仍为 50%
    #expect(!changed(half + 100_000_000, watts: -6))
    #expect(changed(half + 100_000_000, watts: -6, pressure: 2))
    settings.memoryStyle = .usedBytes
    settings.batteryStyle = .powerOnly
    #expect(changed(half + 120_000_000))
    #expect(!changed(half + 140_000_000)) // 同为 12.1G，百分比从 50% 变成 51%
    #expect(!changed(half + 140_000_000, percent: 79))
    #expect(changed(half + 140_000_000, percent: 30)) // 隐藏的电量仍能触发告警
}

@Test func invalidSensorValuesStayUnavailable() {
    let gpu = GPUSnapshot(
        isAvailable: true, utilizationRatio: .nan, rendererRatio: .nan,
        tilerRatio: .infinity, inUseMemoryBytes: nil, modelName: nil
    )
    #expect(!gpu.isAvailable)
    #expect(gpu.utilizationRatio.isFinite && gpu.rendererRatio.isFinite && gpu.tilerRatio.isFinite)
    #expect(gpu.utilizationPercentageInt == 0)
    let battery = BatterySnapshot(
        isPresent: true, watts: .nan, systemWatts: nil, isCharging: false, externalConnected: false,
        fullyCharged: false, capacityPercent: 85, timeRemainingMinutes: nil, cycleCount: 0, adapterWatts: 0
    )
    #expect(MetricsFormatter.formatCompactWatts(battery) == "--W")
    #expect(MetricsFormatter.formatCompactTemp(.infinity, unit: .celsius) == "--°")
    #expect(MetricsFormatter.formatDetailedTemp(.nan, unit: .fahrenheit) == "--")
}

#if DEBUG
@Test @MainActor func incompleteRankingIsMarkedUntilSuccessfulResample() throws {
    let suite = "local.MenuBarPulse.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let controller = DashboardPopoverController(preferences: PreferencesStore(defaults: defaults, hasBattery: true))
    let partial = TopProcessesSnapshot(
        topCPU: [.init(name: "Fixture", cpuPercent: 12, memoryBytes: 0)],
        topMemory: [], incomplete: true
    )
    let view = controller.makeSnapshotView(
        tab: 0, snapshot: .empty, history: MetricsHistory(), top: partial,
        appearance: try #require(NSAppearance(named: .aqua))
    )
    func textFields(_ view: NSView) -> [NSTextField] {
        if let label = view as? NSTextField { return [label] }
        return view.subviews.flatMap { textFields($0) }
    }
    let labels = textFields(view)
    #expect(labels.contains { $0.stringValue == "1. Fixture" })
    #expect(labels.contains { $0.stringValue == L10n.tr("proc.partial") })
    #expect(labels.contains { $0.toolTip == L10n.tr("proc.incomplete") })
    controller.update(snapshot: .empty, history: MetricsHistory(), isCollapsed: false)
    #expect(labels.contains { $0.toolTip == L10n.tr("proc.incomplete") })
    controller.setTopProcesses(TopProcessesSnapshot(topCPU: [], topMemory: [], incomplete: true))
    #expect(labels.contains { $0.stringValue == L10n.tr("proc.none_data") })
    controller.setTopProcesses(.empty)
    #expect(!labels.contains { $0.toolTip == L10n.tr("proc.incomplete") })
    #expect(!labels.contains { $0.stringValue == L10n.tr("proc.none_data") })
    controller.unloadViewsIfClosed()
}
#endif

@Test func slowUIKeepsOnlyRecentSamplesAndDiscardsOldGenerations() throws {
    let pending = PendingSamples()
    var history = MetricsHistory()
    func push(_ i: Int, generation: UInt) -> Bool {
        let cpu = CPUSnapshot(totalRatio: Double(i % 100) / 100, userRatio: 0, systemRatio: 0,
                              temperatureCelsius: nil, peakTemperatureCelsius: nil, sensorCount: 0)
        let snap = MetricsSnapshot(cpu: cpu, memory: .empty, network: .empty, disk: .empty, battery: .empty)
        var mask = SampleMask.menu
        mask.includeNetwork = i < 940
        return pending.append(.init(snapshot: snap, mask: mask, uptime: Double(i), generation: generation))
    }
    var dispatches = 0
    for i in 0..<1_000 where push(i, generation: 2) { dispatches += 1 }
    #expect(dispatches == 1)
    let last = try #require(pending.drain(generation: 2, into: &history))
    #expect(last.cpu.totalPercentageInt == 99)
    #expect(history.cpu.orderedValues.map(\.uptime) == (940..<1_000).map(Double.init))
    // 队列本身必须有上限。仅靠曲线的环形缓冲区淘汰旧数据会留下前 940 次的网速。
    #expect(history.netDown.isEmpty && history.netUp.isEmpty)

    #expect(push(1_000, generation: 2))
    let paused = pending.drain(generation: nil, into: &history)
    #expect(paused == nil)
    #expect(history.cpu.latest?.uptime == 999)
    history.clear()
    #expect(push(1_001, generation: 2))
    #expect(!push(1_002, generation: 3))
    let current = pending.drain(generation: 3, into: &history)
    #expect(current?.cpu.totalPercentageInt == 2)
    #expect(history.cpu.orderedValues.map(\.uptime) == [1_002])
}

@Test func historyUsesRealSampleTimesAcrossChangesAndPauses() {
    var history = MetricsHistory()
    for t: Double in [1, 2, 3, 6, 9, 60] {
        var mask = SampleMask.menu
        mask.includeNetwork = t != 6 && t != 9
        history.record(.empty, mask: mask, at: t)
    }
    #expect(history.cpu.orderedValues.map { $0.secondsAgo(at: 60) } == [59, 58, 57, 54, 51, 0])
    #expect(history.netDown.orderedValues.map { $0.secondsAgo(at: 60) } == [59, 58, 57, 0])
    #expect(history.netUp.orderedValues.map(\.uptime) == history.netDown.orderedValues.map(\.uptime))
}

@Test func batteryHealthClampsBeforeIntegerConversion() {
    #expect(SystemMetricsSampler.computeBatteryHealthPercent(nominalOrMaxMAh: .max, designMAh: 1) == 100)
}

@Test func sparklineIgnoresOnlyTimestampChangesInLineShape() {
    let a = MetricPoint(value: 0.1, uptime: 1)
    let b = MetricPoint(value: 0.1, uptime: 2)
    let c = MetricPoint(value: 0.3, uptime: 3)
    #expect(SparklineView.sameGraph([a, b], [b, b]))
    #expect(!SparklineView.sameGraph([a, b], [a, c]))
    #expect(!SparklineView.sameGraph([a, b], [c, b]))
    #expect(!SparklineView.sameGraph([a, b], [a]))
    #expect(!SparklineView.sameGraph([], [b]))
    #expect(SparklineView.sameGraph([], []))
}
