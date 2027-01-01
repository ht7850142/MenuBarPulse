import Foundation
import ServiceManagement

/// 配置读写与开机自启管理（展示枚举与结构体位于 DisplaySettings.swift，模块元信息位于 MonitorModuleSpec.swift）
@MainActor
final class PreferencesStore {
    static let autoCollapseOptions: [Int] = [0, 5, 10, 30]
    static let refreshIntervalOptions: [Int] = [1, 2, 3]
    private static let currentPrefsVersion = 6

    private enum Keys {
        static let prefsVersion = "mbp.prefsVersion"
        static let legacyDisplayMode = "mbp.displayMode"
        static let barLayoutMode = "mbp.barLayoutMode"
        static let legacyShowMemoryPressure = "mbp.showMemoryPressure"
        static let memoryStyle = "mbp.memoryStyle"
        static let batteryStyle = "mbp.batteryStyle"
        static let acPowerDisplay = "mbp.acPowerDisplay"
        static let cpuStyle = "mbp.cpuStyle"
        static let gpuStyle = "mbp.gpuStyle"
        static let networkStyle = "mbp.networkStyle"
        static let diskStyle = "mbp.diskStyle"
        static let antiHideMode = "mbp.antiHideMode"
        static let floatingOriginX = "mbp.floatingOriginX"
        static let floatingOriginY = "mbp.floatingOriginY"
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
            let memKey = MonitorModule.memory.spec.prefKey
            let legacyShowPressure = defaults.bool(forKey: Keys.legacyShowMemoryPressure)
            let legacyShowMemory = defaults.object(forKey: memKey) == nil ? true : defaults.bool(forKey: memKey)
            let currentMem = defaults.string(forKey: Keys.memoryStyle)
            if legacyShowPressure && !legacyShowMemory {
                defaults.set(true, forKey: memKey)
                defaults.set(MemoryStyle.pressure.rawValue, forKey: Keys.memoryStyle)
            } else if legacyShowPressure || currentMem == nil || currentMem == MemoryStyle.barPercentAndBytes.rawValue {
                defaults.set(MemoryStyle.barUsageAndPressure.rawValue, forKey: Keys.memoryStyle)
            }
            defaults.removeObject(forKey: Keys.legacyShowMemoryPressure)
        }
        if savedVersion < Self.currentPrefsVersion {
            defaults.set(Self.currentPrefsVersion, forKey: Keys.prefsVersion)
        }

        let memoryStyle = defaults.string(forKey: Keys.memoryStyle).flatMap(MemoryStyle.init(rawValue:)) ?? .barUsageAndPressure
        let batteryStyle = defaults.string(forKey: Keys.batteryStyle).flatMap(BatteryStyle.init(rawValue:)) ?? .percentAndPower
        let acPowerDisplay = defaults.string(forKey: Keys.acPowerDisplay).flatMap(ACPowerDisplay.init(rawValue:)) ?? .systemWatts
        let cpuStyle = defaults.string(forKey: Keys.cpuStyle).flatMap(CPUStyle.init(rawValue:)) ?? .compact
        let gpuStyle = defaults.string(forKey: Keys.gpuStyle).flatMap(GPUStyle.init(rawValue:)) ?? .compact
        let networkStyle = defaults.string(forKey: Keys.networkStyle).flatMap(NetworkStyle.init(rawValue:)) ?? .upDown
        let diskStyle = defaults.string(forKey: Keys.diskStyle).flatMap(DiskStyle.init(rawValue:)) ?? .readWrite
        let barLayoutMode = defaults.string(forKey: Keys.barLayoutMode).flatMap(BarLayoutMode.init(rawValue:)) ?? .merged
        let antiHideMode = defaults.string(forKey: Keys.antiHideMode).flatMap(AntiHideMode.init(rawValue:)) ?? .off
        let floatingOriginX = defaults.object(forKey: Keys.floatingOriginX) != nil ? defaults.double(forKey: Keys.floatingOriginX) : nil
        let floatingOriginY = defaults.object(forKey: Keys.floatingOriginY) != nil ? defaults.double(forKey: Keys.floatingOriginY) : nil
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

        var loaded = DisplaySettings(
            showNetwork: true,
            showDiskIO: false,
            showCPU: true,
            showCPUTemp: true,
            showGPU: false,
            showGPUTemp: false,
            showSSDTemp: false,
            showBatteryTemp: false,
            showMemory: true,
            showBattery: true,
            memoryStyle: memoryStyle,
            batteryStyle: batteryStyle,
            acPowerDisplay: acPowerDisplay,
            cpuStyle: cpuStyle,
            gpuStyle: gpuStyle,
            networkStyle: networkStyle,
            diskStyle: diskStyle,
            barLayoutMode: barLayoutMode,
            antiHideMode: antiHideMode,
            floatingOriginX: floatingOriginX,
            floatingOriginY: floatingOriginY,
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
        for module in MonitorModule.allCases {
            let meta = module.spec
            loaded[keyPath: meta.visibility] = defaults.object(forKey: meta.prefKey) == nil
                ? meta.defaultEnabled
                : defaults.bool(forKey: meta.prefKey)
        }
        loaded.ensureMenuAccess(hasBattery: hasBattery)
        self.settings = loaded
    }

    func save() {
        defaults.set(Self.currentPrefsVersion, forKey: Keys.prefsVersion)
        for module in MonitorModule.allCases {
            let meta = module.spec
            defaults.set(settings[keyPath: meta.visibility], forKey: meta.prefKey)
        }
        defaults.set(settings.memoryStyle.rawValue, forKey: Keys.memoryStyle)
        defaults.set(settings.batteryStyle.rawValue, forKey: Keys.batteryStyle)
        defaults.set(settings.acPowerDisplay.rawValue, forKey: Keys.acPowerDisplay)
        defaults.set(settings.cpuStyle.rawValue, forKey: Keys.cpuStyle)
        defaults.set(settings.gpuStyle.rawValue, forKey: Keys.gpuStyle)
        defaults.set(settings.networkStyle.rawValue, forKey: Keys.networkStyle)
        defaults.set(settings.diskStyle.rawValue, forKey: Keys.diskStyle)
        defaults.set(settings.barLayoutMode.rawValue, forKey: Keys.barLayoutMode)
        defaults.set(settings.antiHideMode.rawValue, forKey: Keys.antiHideMode)
        if let x = settings.floatingOriginX {
            defaults.set(x, forKey: Keys.floatingOriginX)
        } else {
            defaults.removeObject(forKey: Keys.floatingOriginX)
        }
        if let y = settings.floatingOriginY {
            defaults.set(y, forKey: Keys.floatingOriginY)
        } else {
            defaults.removeObject(forKey: Keys.floatingOriginY)
        }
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
