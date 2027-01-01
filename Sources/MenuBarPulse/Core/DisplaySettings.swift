import Foundation

/// 状态栏排布方式
enum BarLayoutMode: String, CaseIterable, Sendable {
    case merged
    case dual
    case split

    var title: String {
        switch self {
        case .merged: return L10n.tr("layout.merged")
        case .dual: return L10n.tr("layout.dual")
        case .split: return L10n.tr("layout.split")
        }
    }

    var shortTitle: String {
        switch self {
        case .merged: return L10n.tr("layout.merged.short")
        case .dual: return L10n.tr("layout.dual.short")
        case .split: return L10n.tr("layout.split.short")
        }
    }
}

/// 内存指标在状态栏中的展示形式
enum MemoryStyle: String, CaseIterable, Sendable {
    case barUsageAndPressure
    case barPressureAndBytes
    case barPercentAndPressure
    case barPercentAndBytes
    case barAndPercentage
    case percentage
    case pressure
    case usedBytes

    var title: String {
        switch self {
        case .barUsageAndPressure: return L10n.tr("memstyle.bar_usage_pressure")
        case .barPressureAndBytes: return L10n.tr("memstyle.bar_pressure_bytes")
        case .barPercentAndPressure: return L10n.tr("memstyle.bar_pct_pressure")
        case .barPercentAndBytes: return L10n.tr("memstyle.bar_pct_bytes")
        case .barAndPercentage: return L10n.tr("memstyle.bar_pct")
        case .percentage: return L10n.tr("memstyle.pct")
        case .pressure: return L10n.tr("memstyle.pressure")
        case .usedBytes: return L10n.tr("memstyle.bytes")
        }
    }
}

/// 电池指标在状态栏中的展示形式（可替代系统电池图标）
enum BatteryStyle: String, CaseIterable, Sendable {
    case percentAndPower
    case iconAndPercent
    case powerOnly

    var title: String {
        switch self {
        case .percentAndPower: return L10n.tr("batstyle.pct_power")
        case .iconAndPercent: return L10n.tr("batstyle.icon_pct")
        case .powerOnly: return L10n.tr("batstyle.power_only")
        }
    }
}

/// 插电暂停/满电（未充电）时的功率展示口径
enum ACPowerDisplay: String, CaseIterable, Sendable {
    case systemWatts
    case dcInWatts
    case statusText

    var title: String {
        switch self {
        case .systemWatts: return L10n.tr("acpower.system")
        case .dcInWatts: return L10n.tr("acpower.dcin")
        case .statusText: return L10n.tr("acpower.status")
        }
    }
}

/// CPU 状态栏展示形式
enum CPUStyle: String, CaseIterable, Sendable {
    case compact
    case barAndPercent
    case userSystem

    var title: String {
        switch self {
        case .compact: return L10n.tr("cpustyle.compact")
        case .barAndPercent: return L10n.tr("cpustyle.bar_pct")
        case .userSystem: return L10n.tr("cpustyle.user_sys")
        }
    }
}

/// GPU 状态栏展示形式
enum GPUStyle: String, CaseIterable, Sendable {
    case compact
    case barAndPercent

    var title: String {
        switch self {
        case .compact: return L10n.tr("gpustyle.compact")
        case .barAndPercent: return L10n.tr("gpustyle.bar_pct")
        }
    }
}

/// 网速状态栏展示形式
enum NetworkStyle: String, CaseIterable, Sendable {
    case upDown
    case downOnly

    var shortTitle: String {
        switch self {
        case .upDown: return L10n.tr("netstyle.up_down")
        case .downOnly: return L10n.tr("netstyle.down_only")
        }
    }
}

/// 磁盘 I/O 状态栏展示形式
enum DiskStyle: String, CaseIterable, Sendable {
    case readWrite
    case combined

    var shortTitle: String {
        switch self {
        case .readWrite: return L10n.tr("diskstyle.rw")
        case .combined: return L10n.tr("diskstyle.combined")
        }
    }
}

/// 防系统/刘海隐藏的置顶悬浮模式
enum AntiHideMode: String, CaseIterable, Sendable {
    case off
    case autoFloat
    case alwaysFloat

    var shortTitle: String {
        switch self {
        case .off: return L10n.tr("antihide.off.short")
        case .autoFloat: return L10n.tr("antihide.auto.short")
        case .alwaysFloat: return L10n.tr("antihide.always.short")
        }
    }
}

/// 网速单位制式
enum SpeedUnit: String, CaseIterable, Sendable {
    case bytes
    case bits

    var title: String {
        switch self {
        case .bytes: return L10n.tr("speed.bytes")
        case .bits: return L10n.tr("speed.bits")
        }
    }

    var shortTitle: String {
        switch self {
        case .bytes: return L10n.tr("speed.bytes.short")
        case .bits: return L10n.tr("speed.bits.short")
        }
    }
}

/// 温度单位制式
enum TemperatureUnit: String, CaseIterable, Sendable {
    case celsius
    case fahrenheit

    var title: String {
        switch self {
        case .celsius: return L10n.tr("temp.celsius")
        case .fahrenheit: return L10n.tr("temp.fahrenheit")
        }
    }
}

/// 状态栏外观着色策略
enum AppearanceStyle: String, CaseIterable, Sendable {
    case monochrome
    case pressureColor

    var title: String {
        switch self {
        case .monochrome: return L10n.tr("appearance.mono")
        case .pressureColor: return L10n.tr("appearance.pressure")
        }
    }

    var shortTitle: String {
        switch self {
        case .monochrome: return L10n.tr("appearance.mono.short")
        case .pressureColor: return L10n.tr("appearance.pressure.short")
        }
    }
}

/// 折叠按钮图标样式
enum CollapseIconStyle: String, CaseIterable, Sendable {
    case chevron
    case ellipsis

    var title: String {
        switch self {
        case .chevron: return L10n.tr("collapse.icon.chevron")
        case .ellipsis: return L10n.tr("collapse.icon.ellipsis")
        }
    }
}

/// 网络统计范围
enum NetworkScope: String, CaseIterable, Sendable {
    case primary
    case allPhysical

    var title: String {
        switch self {
        case .primary: return L10n.tr("netscope.primary")
        case .allPhysical: return L10n.tr("netscope.all")
        }
    }

    var shortTitle: String {
        switch self {
        case .primary: return L10n.tr("netscope.primary.short")
        case .allPhysical: return L10n.tr("netscope.all.short")
        }
    }
}

/// 所有与显示和行为相关的轻量配置快照
struct DisplaySettings: Equatable, Sendable {
    var showNetwork: Bool
    var showDiskIO: Bool
    var showCPU: Bool
    var showCPUTemp: Bool
    var showGPU: Bool
    var showGPUTemp: Bool = false
    var showSSDTemp: Bool = false
    var showBatteryTemp: Bool = false
    var showMemory: Bool
    var showBattery: Bool
    var memoryStyle: MemoryStyle
    var batteryStyle: BatteryStyle
    var acPowerDisplay: ACPowerDisplay = .systemWatts
    var cpuStyle: CPUStyle = .compact
    var gpuStyle: GPUStyle = .compact
    var networkStyle: NetworkStyle = .upDown
    var diskStyle: DiskStyle = .readWrite
    var barLayoutMode: BarLayoutMode
    var antiHideMode: AntiHideMode = .off
    var floatingOriginX: Double? = nil
    var floatingOriginY: Double? = nil
    var networkScope: NetworkScope
    var speedUnit: SpeedUnit
    var tempUnit: TemperatureUnit
    var appearanceStyle: AppearanceStyle
    var collapseEnabled: Bool
    var isCollapsed: Bool
    var collapseIconStyle: CollapseIconStyle
    var autoCollapseDelay: Int
    var hoverToExpand: Bool
    var hotkeyEnabled: Bool
    var refreshInterval: Int
    var language: AppLanguage = .system

    func hasAnyMonitorVisible(hasBattery: Bool) -> Bool {
        MonitorModule.allCases.contains { $0.isEnabled(settings: self, hasBattery: hasBattery) }
    }

    var hasAnyTempVisible: Bool {
        showCPUTemp || showGPUTemp || showSSDTemp || showBatteryTemp
    }

    var usesDefaultMonitors: Bool {
        MonitorModule.allCases.allSatisfy { self[keyPath: $0.spec.visibility] == $0.spec.defaultEnabled }
    }

    mutating func restoreDefaultMonitors() {
        for module in MonitorModule.allCases {
            self[keyPath: module.spec.visibility] = module.spec.defaultEnabled
        }
    }

    mutating func ensureMenuAccess(hasBattery: Bool) {
        if !collapseEnabled && !hasAnyMonitorVisible(hasBattery: hasBattery) {
            collapseEnabled = true
        }
    }
}
