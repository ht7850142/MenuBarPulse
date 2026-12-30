import Foundation
import ServiceManagement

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
    var barLayoutMode: BarLayoutMode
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
        showNetwork || showDiskIO || showCPU || showCPUTemp || showGPU || showGPUTemp || showSSDTemp || showMemory || ((showBattery || showBatteryTemp) && hasBattery)
    }

    var hasAnyTempVisible: Bool {
        showCPUTemp || showGPUTemp || showSSDTemp || showBatteryTemp
    }

    var usesDefaultMonitors: Bool {
        showNetwork && !showDiskIO && showCPU && showCPUTemp && !showGPU && !showGPUTemp && !showSSDTemp && !showBatteryTemp && showMemory && showBattery
    }

    mutating func restoreDefaultMonitors() {
        showNetwork = true
        showDiskIO = false
        showCPU = true
        showCPUTemp = true
        showGPU = false
        showGPUTemp = false
        showSSDTemp = false
        showBatteryTemp = false
        showMemory = true
        showBattery = true
    }

    mutating func ensureMenuAccess(hasBattery: Bool) {
        if !collapseEnabled && !hasAnyMonitorVisible(hasBattery: hasBattery) {
            collapseEnabled = true
        }
    }
}

/// 配置读写与开机自启管理
@MainActor
final class PreferencesStore {
    static let autoCollapseOptions: [Int] = [0, 5, 10, 30]
    static let refreshIntervalOptions: [Int] = [1, 2, 3]
    private static let currentPrefsVersion = 5

    private enum Keys {
        static let prefsVersion = "mbp.prefsVersion"
        static let legacyDisplayMode = "mbp.displayMode"
        static let barLayoutMode = "mbp.barLayoutMode"
        static let showNetwork = "mbp.showNetwork"
        static let showDiskIO = "mbp.showDiskIO"
        static let showCPU = "mbp.showCPU"
        static let showCPUTemp = "mbp.showCPUTemp"
        static let showGPU = "mbp.showGPU"
        static let showGPUTemp = "mbp.showGPUTemp"
        static let showSSDTemp = "mbp.showSSDTemp"
        static let showBatteryTemp = "mbp.showBatteryTemp"
        static let showMemory = "mbp.showMemory"
        static let legacyShowMemoryPressure = "mbp.showMemoryPressure"
        static let showBattery = "mbp.showBattery"
        static let memoryStyle = "mbp.memoryStyle"
        static let batteryStyle = "mbp.batteryStyle"
        static let networkScope = "mbp.networkScope"
        static let speedUnit = "mbp.speedUnit"
        static let tempUnit = "mbp.tempUnit"
        static let appearanceStyle = "mbp.appearanceStyle"
        static let collapseEnabled = "mbp.collapseEnabled"
        static let isCollapsed = "mbp.isCollapsed"
        static let collapseIconStyle = "mbp.collapseIconStyle"
        static let autoCollapseDelay = "mbp.autoCollapseDelay"
        static let hoverToExpand = "mbp.hoverToExpand"
        static let hotkeyEnabled = "mbp.hotkeyEnabled"
        static let refreshInterval = "mbp.refreshInterval"
        static let language = "mbp.language"
    }

    private let defaults: UserDefaults

    var settings: DisplaySettings
    let hasBattery: Bool
    var hasVisibleMonitors: Bool { settings.hasAnyMonitorVisible(hasBattery: hasBattery) }

    init(defaults: UserDefaults = .standard, hasBattery: Bool = SystemMetricsSampler.hasBuiltInBattery()) {
        self.defaults = defaults
        self.hasBattery = hasBattery

        let savedVersion = defaults.integer(forKey: Keys.prefsVersion)
        if savedVersion < 2 {
            defaults.set(0, forKey: Keys.autoCollapseDelay)
            defaults.set(true, forKey: Keys.collapseEnabled)
            defaults.set(false, forKey: Keys.isCollapsed)
            defaults.removeObject(forKey: Keys.legacyDisplayMode)
        }
        if savedVersion < 3 {
            let currentMem = defaults.string(forKey: Keys.memoryStyle)
            if currentMem == nil || currentMem == MemoryStyle.barAndPercentage.rawValue {
                defaults.set(MemoryStyle.barPercentAndBytes.rawValue, forKey: Keys.memoryStyle)
            }
        }
        if savedVersion < 4 {
            defaults.set(AppearanceStyle.pressureColor.rawValue, forKey: Keys.appearanceStyle)
        }
        if savedVersion < 5 {
            let legacyShowPressure = defaults.bool(forKey: Keys.legacyShowMemoryPressure)
            let legacyShowMemory = defaults.object(forKey: Keys.showMemory) == nil ? true : defaults.bool(forKey: Keys.showMemory)
            let currentMem = defaults.string(forKey: Keys.memoryStyle)
            if legacyShowPressure && !legacyShowMemory {
                defaults.set(true, forKey: Keys.showMemory)
                defaults.set(MemoryStyle.pressure.rawValue, forKey: Keys.memoryStyle)
            } else if legacyShowPressure || currentMem == nil || currentMem == MemoryStyle.barPercentAndBytes.rawValue {
                defaults.set(MemoryStyle.barUsageAndPressure.rawValue, forKey: Keys.memoryStyle)
            }
            defaults.removeObject(forKey: Keys.legacyShowMemoryPressure)
            defaults.set(Self.currentPrefsVersion, forKey: Keys.prefsVersion)
        }

        let showNetwork = defaults.object(forKey: Keys.showNetwork) == nil ? true : defaults.bool(forKey: Keys.showNetwork)
        let showDiskIO = defaults.object(forKey: Keys.showDiskIO) == nil ? false : defaults.bool(forKey: Keys.showDiskIO)
        let showCPU = defaults.object(forKey: Keys.showCPU) == nil ? true : defaults.bool(forKey: Keys.showCPU)
        let showCPUTemp = defaults.object(forKey: Keys.showCPUTemp) == nil ? true : defaults.bool(forKey: Keys.showCPUTemp)
        let showGPU = defaults.object(forKey: Keys.showGPU) == nil ? false : defaults.bool(forKey: Keys.showGPU)
        let showGPUTemp = defaults.object(forKey: Keys.showGPUTemp) == nil ? false : defaults.bool(forKey: Keys.showGPUTemp)
        let showSSDTemp = defaults.object(forKey: Keys.showSSDTemp) == nil ? false : defaults.bool(forKey: Keys.showSSDTemp)
        let showBatteryTemp = defaults.object(forKey: Keys.showBatteryTemp) == nil ? false : defaults.bool(forKey: Keys.showBatteryTemp)
        let showMemory = defaults.object(forKey: Keys.showMemory) == nil ? true : defaults.bool(forKey: Keys.showMemory)
        let showBattery = defaults.object(forKey: Keys.showBattery) == nil ? true : defaults.bool(forKey: Keys.showBattery)

        let memoryStyle = defaults.string(forKey: Keys.memoryStyle).flatMap(MemoryStyle.init(rawValue:)) ?? .barUsageAndPressure
        let batteryStyle = defaults.string(forKey: Keys.batteryStyle).flatMap(BatteryStyle.init(rawValue:)) ?? .percentAndPower
        let barLayoutMode = defaults.string(forKey: Keys.barLayoutMode).flatMap(BarLayoutMode.init(rawValue:)) ?? .merged
        let networkScope = defaults.string(forKey: Keys.networkScope).flatMap(NetworkScope.init(rawValue:)) ?? .primary
        let speedUnit = defaults.string(forKey: Keys.speedUnit).flatMap(SpeedUnit.init(rawValue:)) ?? .bytes
        let tempUnit = defaults.string(forKey: Keys.tempUnit).flatMap(TemperatureUnit.init(rawValue:)) ?? .celsius
        let appearanceStyle = defaults.string(forKey: Keys.appearanceStyle).flatMap(AppearanceStyle.init(rawValue:)) ?? .pressureColor

        let collapseEnabled = defaults.object(forKey: Keys.collapseEnabled) == nil ? true : defaults.bool(forKey: Keys.collapseEnabled)
        let isCollapsed = defaults.object(forKey: Keys.isCollapsed) == nil ? false : defaults.bool(forKey: Keys.isCollapsed)
        let collapseIconStyle = defaults.string(forKey: Keys.collapseIconStyle).flatMap(CollapseIconStyle.init(rawValue:)) ?? .chevron
        let hoverToExpand = defaults.object(forKey: Keys.hoverToExpand) == nil ? false : defaults.bool(forKey: Keys.hoverToExpand)
        let hotkeyEnabled = defaults.object(forKey: Keys.hotkeyEnabled) == nil ? false : defaults.bool(forKey: Keys.hotkeyEnabled)

        let autoCollapseDelay: Int
        if defaults.object(forKey: Keys.autoCollapseDelay) != nil {
            let raw = defaults.integer(forKey: Keys.autoCollapseDelay)
            autoCollapseDelay = Self.autoCollapseOptions.contains(raw) ? raw : 0
        } else {
            autoCollapseDelay = 0
        }

        let refreshInterval: Int
        if defaults.object(forKey: Keys.refreshInterval) != nil {
            let raw = defaults.integer(forKey: Keys.refreshInterval)
            refreshInterval = Self.refreshIntervalOptions.contains(raw) ? raw : 1
        } else {
            refreshInterval = 1
        }
        let language = defaults.string(forKey: Keys.language).flatMap(AppLanguage.init(rawValue:)) ?? .system
        if defaults === UserDefaults.standard {
            L10n.setLanguage(language)
        }

        self.settings = DisplaySettings(
            showNetwork: showNetwork,
            showDiskIO: showDiskIO,
            showCPU: showCPU,
            showCPUTemp: showCPUTemp,
            showGPU: showGPU,
            showGPUTemp: showGPUTemp,
            showSSDTemp: showSSDTemp,
            showBatteryTemp: showBatteryTemp,
            showMemory: showMemory,
            showBattery: showBattery,
            memoryStyle: memoryStyle,
            batteryStyle: batteryStyle,
            barLayoutMode: barLayoutMode,
            networkScope: networkScope,
            speedUnit: speedUnit,
            tempUnit: tempUnit,
            appearanceStyle: appearanceStyle,
            collapseEnabled: collapseEnabled,
            isCollapsed: isCollapsed,
            collapseIconStyle: collapseIconStyle,
            autoCollapseDelay: autoCollapseDelay,
            hoverToExpand: hoverToExpand,
            hotkeyEnabled: hotkeyEnabled,
            refreshInterval: refreshInterval,
            language: language
        )
        settings.ensureMenuAccess(hasBattery: hasBattery)
    }

    func save() {
        defaults.set(Self.currentPrefsVersion, forKey: Keys.prefsVersion)
        defaults.set(settings.showNetwork, forKey: Keys.showNetwork)
        defaults.set(settings.showDiskIO, forKey: Keys.showDiskIO)
        defaults.set(settings.showCPU, forKey: Keys.showCPU)
        defaults.set(settings.showCPUTemp, forKey: Keys.showCPUTemp)
        defaults.set(settings.showGPU, forKey: Keys.showGPU)
        defaults.set(settings.showGPUTemp, forKey: Keys.showGPUTemp)
        defaults.set(settings.showSSDTemp, forKey: Keys.showSSDTemp)
        defaults.set(settings.showBatteryTemp, forKey: Keys.showBatteryTemp)
        defaults.set(settings.showMemory, forKey: Keys.showMemory)
        defaults.set(settings.showBattery, forKey: Keys.showBattery)
        defaults.set(settings.memoryStyle.rawValue, forKey: Keys.memoryStyle)
        defaults.set(settings.batteryStyle.rawValue, forKey: Keys.batteryStyle)
        defaults.set(settings.barLayoutMode.rawValue, forKey: Keys.barLayoutMode)
        defaults.set(settings.networkScope.rawValue, forKey: Keys.networkScope)
        defaults.set(settings.speedUnit.rawValue, forKey: Keys.speedUnit)
        defaults.set(settings.tempUnit.rawValue, forKey: Keys.tempUnit)
        defaults.set(settings.appearanceStyle.rawValue, forKey: Keys.appearanceStyle)
        defaults.set(settings.collapseEnabled, forKey: Keys.collapseEnabled)
        defaults.set(settings.isCollapsed, forKey: Keys.isCollapsed)
        defaults.set(settings.collapseIconStyle.rawValue, forKey: Keys.collapseIconStyle)
        defaults.set(settings.autoCollapseDelay, forKey: Keys.autoCollapseDelay)
        defaults.set(settings.hoverToExpand, forKey: Keys.hoverToExpand)
        defaults.set(settings.hotkeyEnabled, forKey: Keys.hotkeyEnabled)
        defaults.set(settings.refreshInterval, forKey: Keys.refreshInterval)
        defaults.set(settings.language.rawValue, forKey: Keys.language)
    }

    var launchAtLogin: Bool {
        SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) -> Error? {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
            return nil
        } catch {
            return error
        }
    }

    static func autoCollapseTitle(for seconds: Int) -> String {
        seconds == 0 ? L10n.tr("collapse.delay.manual") : L10n.fmt("collapse.delay.seconds", seconds)
    }
}
