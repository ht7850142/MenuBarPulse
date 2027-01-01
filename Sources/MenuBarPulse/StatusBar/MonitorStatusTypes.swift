import Foundation

/// 监控指标单元（按从右向左默认顺序排列，视觉从左到右为：网速 | 磁盘 | CPU | CPU温度 | GPU | GPU温度 | 硬盘温度 | 内存 | 电池 | 电池温度）
enum MonitorModule: String, CaseIterable, Sendable {
    case batteryTemp
    case battery
    case memory
    case ssdTemp
    case gpuTemp
    case gpu
    case cpuTemp
    case cpu
    case disk
    case network

    static let visualOrder: [MonitorModule] = [
        .network, .disk, .cpu, .cpuTemp, .gpu, .gpuTemp, .ssdTemp, .memory, .battery, .batteryTemp
    ]
}

/// 实际挂载到系统状态栏的槽位（按从右向左创建顺序排列）
enum MonitorSlot: String, CaseIterable, Sendable {
    case merged
    case battery
    case core
    case batteryTemp
    case memory
    case ssdTemp
    case gpuTemp
    case gpu
    case cpuTemp
    case cpu
    case disk
    case network

    var autosaveName: String {
        switch self {
        case .merged:
            return "io.github.ht7850142.menubar-pulse.monitor"
        case .core:
            return "io.github.ht7850142.menubar-pulse.core"
        case .battery, .batteryTemp, .memory, .ssdTemp, .gpuTemp, .gpu, .cpuTemp, .cpu, .disk, .network:
            return "io.github.ht7850142.menubar-pulse.mod.\(rawValue)"
        }
    }

    var tooltip: String {
        switch self {
        case .merged: return L10n.tr("slot.tooltip.merged")
        case .core: return L10n.tr("slot.tooltip.core")
        case .network: return L10n.tr("slot.tooltip.network")
        case .disk: return L10n.tr("slot.tooltip.disk")
        case .cpu: return L10n.tr("slot.tooltip.cpu")
        case .cpuTemp: return L10n.tr("slot.tooltip.cpu_temp")
        case .gpu: return L10n.tr("slot.tooltip.gpu")
        case .gpuTemp: return L10n.tr("slot.tooltip.gpu_temp")
        case .ssdTemp: return L10n.tr("slot.tooltip.ssd_temp")
        case .memory: return L10n.tr("slot.tooltip.memory")
        case .battery: return L10n.tr("slot.tooltip.battery")
        case .batteryTemp: return L10n.tr("slot.tooltip.battery_temp")
        }
    }

    static func forModule(_ module: MonitorModule) -> MonitorSlot {
        switch module {
        case .batteryTemp: return .batteryTemp
        case .battery: return .battery
        case .memory: return .memory
        case .ssdTemp: return .ssdTemp
        case .gpuTemp: return .gpuTemp
        case .gpu: return .gpu
        case .cpuTemp: return .cpuTemp
        case .cpu: return .cpu
        case .disk: return .disk
        case .network: return .network
        }
    }
}

/// 状态栏、概览和单核条共用采样原值，温度始终按摄氏度判断。
struct AlertThresholds: Sendable {
    let yellow: Double
    var orange: Double = .infinity
    let red: Double

    static let cpuUsage = Self(yellow: 0.60, orange: 0.75, red: 0.90)
    static let cpuTemperature = Self(yellow: 65, red: 80)
    static let gpuUsage = Self(yellow: 0.50, orange: 0.75, red: 0.90)
    static let gpuTemperature = Self(yellow: 65, orange: 75, red: 90)
    // HID/SMC 传感器不提供 NVMe 控制器的温度阈值。这里是应用提醒值。
    static let ssdTemperature = Self(yellow: 60, red: 70)
    static let batteryTemperature = Self(yellow: 35, orange: 38, red: 45)

    func tier(for value: Double?) -> Int {
        guard let value, value.isFinite else { return 0 }
        if value >= red { return 3 }
        if value >= orange { return 2 }
        return value >= yellow ? 1 : 0
    }
}
