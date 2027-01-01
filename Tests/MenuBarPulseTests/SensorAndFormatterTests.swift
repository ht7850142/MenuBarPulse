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
}

@Test func uptimeAndStorageFormatting() {
    let prevLang = L10n.currentLanguage
    defer { L10n.setLanguage(prevLang) }
    L10n.setLanguage(.en)

    #expect(MetricsFormatter.formatUptime(12) == "1m")
    #expect(MetricsFormatter.formatUptime(42 * 60) == "42m")
    #expect(MetricsFormatter.formatUptime(3 * 3600 + 18 * 60) == "3h 18m")
    #expect(MetricsFormatter.formatUptime(2 * 86_400 + 5 * 3600 + 10 * 60) == "2d 5h")

    #expect(MetricsFormatter.formatStorageGB(42_500_000_000) == "42.5 GB")
    #expect(MetricsFormatter.formatStorageGB(363_249_132_703) == "363 GB")
    #expect(MetricsFormatter.formatStorageGB(494_332_366_848) == "494 GB")
    #expect(MetricsFormatter.formatStorageGB(1_520_000_000_000) == "1.52 TB")
}
