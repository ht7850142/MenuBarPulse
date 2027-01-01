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
