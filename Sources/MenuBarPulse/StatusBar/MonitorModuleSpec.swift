import Foundation

/// 单个监控模块的唯一元数据定义（配置键、本地化标题键、默认开关、电池依赖与开关 KeyPath）。
struct MonitorModuleSpec: @unchecked Sendable {
    let module: MonitorModule
    let prefKey: String
    let titleKey: String
    let defaultEnabled: Bool
    let requiresBattery: Bool
    let visibility: WritableKeyPath<DisplaySettings, Bool>
}

extension MonitorModule {
    var spec: MonitorModuleSpec {
        switch self {
        case .network:
            return MonitorModuleSpec(
                module: .network,
                prefKey: "mbp.showNetwork",
                titleKey: "settings.mod.network",
                defaultEnabled: true,
                requiresBattery: false,
                visibility: \.showNetwork
            )
        case .disk:
            return MonitorModuleSpec(
                module: .disk,
                prefKey: "mbp.showDiskIO",
                titleKey: "settings.mod.disk",
                defaultEnabled: false,
                requiresBattery: false,
                visibility: \.showDiskIO
            )
        case .cpu:
            return MonitorModuleSpec(
                module: .cpu,
                prefKey: "mbp.showCPU",
                titleKey: "settings.mod.cpu",
                defaultEnabled: true,
                requiresBattery: false,
                visibility: \.showCPU
            )
        case .cpuTemp:
            return MonitorModuleSpec(
                module: .cpuTemp,
                prefKey: "mbp.showCPUTemp",
                titleKey: "settings.mod.cpu_temp",
                defaultEnabled: true,
                requiresBattery: false,
                visibility: \.showCPUTemp
            )
        case .gpu:
            return MonitorModuleSpec(
                module: .gpu,
                prefKey: "mbp.showGPU",
                titleKey: "settings.mod.gpu",
                defaultEnabled: false,
                requiresBattery: false,
                visibility: \.showGPU
            )
        case .gpuTemp:
            return MonitorModuleSpec(
                module: .gpuTemp,
                prefKey: "mbp.showGPUTemp",
                titleKey: "settings.mod.gpu_temp",
                defaultEnabled: false,
                requiresBattery: false,
                visibility: \.showGPUTemp
            )
        case .ssdTemp:
            return MonitorModuleSpec(
                module: .ssdTemp,
                prefKey: "mbp.showSSDTemp",
                titleKey: "settings.mod.ssd_temp",
                defaultEnabled: false,
                requiresBattery: false,
                visibility: \.showSSDTemp
            )
        case .memory:
            return MonitorModuleSpec(
                module: .memory,
                prefKey: "mbp.showMemory",
                titleKey: "settings.mod.memory",
                defaultEnabled: true,
                requiresBattery: false,
                visibility: \.showMemory
            )
        case .battery:
            return MonitorModuleSpec(
                module: .battery,
                prefKey: "mbp.showBattery",
                titleKey: "settings.mod.battery",
                defaultEnabled: true,
                requiresBattery: true,
                visibility: \.showBattery
            )
        case .batteryTemp:
            return MonitorModuleSpec(
                module: .batteryTemp,
                prefKey: "mbp.showBatteryTemp",
                titleKey: "settings.mod.battery_temp",
                defaultEnabled: false,
                requiresBattery: true,
                visibility: \.showBatteryTemp
            )
        }
    }

    func isEnabled(settings: DisplaySettings, hasBattery: Bool) -> Bool {
        let meta = spec
        return settings[keyPath: meta.visibility] && (!meta.requiresBattery || hasBattery)
    }
}
