import Darwin
import Foundation
import IOKit
import SystemConfiguration

/// 按需采样掩码，未开启的模块跳过底层轮询，温度与电池分别按 4 秒和 2 秒节流
struct SampleMask: Sendable {
    var includeCPU: Bool
    var includeCPUTemp: Bool
    var includeMemory: Bool
    var includeNetwork: Bool
    var includeDiskIO: Bool
    var includeBattery: Bool
    var includeInterfaceNames: Bool
    var forceSlowSensors: Bool
    var includeSystemPower = false
    var includeGPU = false
    var includeGPUTemp = false
    var includeSSDTemp = false
    var includeBatteryTemp = false
    var includeMemoryDetails = false
    var includeLocalIP = false
    var networkScope: NetworkScope = .primary

    static func menu(networkScope: NetworkScope = .primary) -> SampleMask {
        var value = all(networkScope: networkScope)
        value.forceSlowSensors = false
        return value
    }

    static func all(networkScope: NetworkScope = .primary) -> SampleMask {
        SampleMask(
            includeCPU: true,
            includeCPUTemp: true,
            includeMemory: true,
            includeNetwork: true,
            includeDiskIO: true,
            includeBattery: true,
            includeInterfaceNames: true,
            forceSlowSensors: true,
            includeSystemPower: true,
            includeGPU: true,
            includeGPUTemp: true,
            includeSSDTemp: true,
            includeBatteryTemp: true,
            includeMemoryDetails: true,
            includeLocalIP: true,
            networkScope: networkScope
        )
    }

    static let menu: SampleMask = menu()
    static let all: SampleMask = all()
}

/// CPU 占用与温度快照
struct CPUSnapshot: Sendable {
    let totalRatio: Double
    let userRatio: Double
    let systemRatio: Double
    let temperatureCelsius: Double?
    let peakTemperatureCelsius: Double?
    let sensorCount: Int
    let perCoreRatios: [Double]

    init(
        totalRatio: Double,
        userRatio: Double,
        systemRatio: Double,
        temperatureCelsius: Double?,
        peakTemperatureCelsius: Double?,
        sensorCount: Int,
        perCoreRatios: [Double] = []
    ) {
        self.totalRatio = totalRatio
        self.userRatio = userRatio
        self.systemRatio = systemRatio
        self.temperatureCelsius = temperatureCelsius
        self.peakTemperatureCelsius = peakTemperatureCelsius
        self.sensorCount = sensorCount
        self.perCoreRatios = perCoreRatios
    }

    var totalPercentageInt: Int {
        Int((min(max(totalRatio, 0), 1) * 100.0).rounded())
    }

    var userPercentageInt: Int {
        Int((min(max(userRatio, 0), 1) * 100.0).rounded())
    }

    var systemPercentageInt: Int {
        Int((min(max(systemRatio, 0), 1) * 100.0).rounded())
    }

    static let empty = CPUSnapshot(
        totalRatio: 0,
        userRatio: 0,
        systemRatio: 0,
        temperatureCelsius: nil,
        peakTemperatureCelsius: nil,
        sensorCount: 0,
        perCoreRatios: []
    )
}

/// GPU 利用率与显存占用快照（零权限读取 IOAccelerator PerformanceStatistics）
struct GPUSnapshot: Sendable {
    let isAvailable: Bool
    let utilizationRatio: Double
    let rendererRatio: Double
    let tilerRatio: Double
    let inUseMemoryBytes: UInt64?
    let modelName: String?
    let temperatureCelsius: Double?

    init(
        isAvailable: Bool,
        utilizationRatio: Double,
        rendererRatio: Double,
        tilerRatio: Double,
        inUseMemoryBytes: UInt64?,
        modelName: String?,
        temperatureCelsius: Double? = nil
    ) {
        // 驱动偶尔可能给出非有限数，不能把这些值传给 Int 或图表坐标。
        func ratio(_ value: Double) -> Double {
            value.isFinite ? min(max(value, 0), 1) : 0
        }
        self.isAvailable = isAvailable && utilizationRatio.isFinite
        self.utilizationRatio = ratio(utilizationRatio)
        self.rendererRatio = ratio(rendererRatio)
        self.tilerRatio = ratio(tilerRatio)
        self.inUseMemoryBytes = inUseMemoryBytes
        self.modelName = modelName
        self.temperatureCelsius = temperatureCelsius
    }

    var utilizationPercentageInt: Int {
        Int((min(max(utilizationRatio, 0), 1) * 100.0).rounded())
    }

    static let empty = GPUSnapshot(
        isAvailable: false,
        utilizationRatio: 0,
        rendererRatio: 0,
        tilerRatio: 0,
        inUseMemoryBytes: nil,
        modelName: nil,
        temperatureCelsius: nil
    )
}

/// 内存快照（口径对齐 macOS 活动监视器：App + 联动 + 被压缩）
struct MemorySnapshot: Sendable {
    let totalBytes: UInt64
    let appBytes: UInt64
    let wiredBytes: UInt64
    let compressedBytes: UInt64
    let cachedBytes: UInt64
    let usedBytes: UInt64
    let swapUsedBytes: UInt64
    let swapTotalBytes: UInt64
    let pressureLevel: Int
    let pressurePercent: Int?

    init(
        totalBytes: UInt64,
        appBytes: UInt64,
        wiredBytes: UInt64,
        compressedBytes: UInt64,
        cachedBytes: UInt64,
        usedBytes: UInt64,
        swapUsedBytes: UInt64 = 0,
        swapTotalBytes: UInt64 = 0,
        pressureLevel: Int = 1,
        pressurePercent: Int? = nil
    ) {
        self.totalBytes = totalBytes
        self.appBytes = appBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.cachedBytes = cachedBytes
        self.usedBytes = usedBytes
        self.swapUsedBytes = swapUsedBytes
        self.swapTotalBytes = swapTotalBytes
        self.pressureLevel = pressureLevel
        self.pressurePercent = pressurePercent
    }

    // kern.memorystatus_vm_pressure_level 返回用户态的 Dispatch 压力标志。
    // 容量和占用比只用于显示，无法取得压力时不推测状态。
    var pressureAlertTier: Int {
        switch pressureLevel {
        case 2: return 1
        case 4: return 3
        default: return 0
        }
    }

    var pressureLabel: String {
        switch pressureLevel {
        case 1: return L10n.tr("mem.pressure.normal")
        case 2: return L10n.tr("mem.pressure.warn")
        case 4: return L10n.tr("mem.pressure.critical")
        default: return "—"
        }
    }

    var pressureBadgeText: String {
        switch (pressureLevel, pressurePercent) {
        case (1, let pct?), (2, let pct?), (4, let pct?):
            return "\(pressureLabel) \(pct)%"
        case (1, nil), (2, nil), (4, nil):
            return pressureLabel
        case (_, let pct?):
            return "\(pct)%"
        default:
            return "—"
        }
    }

    var pressureCompactText: String {
        pressurePercent.map { "\($0)%" } ?? "--%"
    }

    var usedRatio: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }

    var usedPercentageInt: Int {
        Int((usedRatio * 100.0).rounded())
    }

    static let empty = MemorySnapshot(
        totalBytes: ProcessInfo.processInfo.physicalMemory,
        appBytes: 0,
        wiredBytes: 0,
        compressedBytes: 0,
        cachedBytes: 0,
        usedBytes: 0,
        swapUsedBytes: 0,
        swapTotalBytes: 0,
        pressureLevel: 0,
        pressurePercent: nil
    )
}

/// 实时网速与本次会话累计流量快照
struct NetworkSnapshot: Sendable {
    let uploadBytesPerSec: Double
    let downloadBytesPerSec: Double
    let sessionUploadBytes: UInt64
    let sessionDownloadBytes: UInt64
    let activeInterfaces: [String]
    let primaryInterface: String?
    let localIPv4: String?

    init(
        uploadBytesPerSec: Double,
        downloadBytesPerSec: Double,
        sessionUploadBytes: UInt64,
        sessionDownloadBytes: UInt64,
        activeInterfaces: [String],
        primaryInterface: String? = nil,
        localIPv4: String? = nil
    ) {
        self.uploadBytesPerSec = uploadBytesPerSec
        self.downloadBytesPerSec = downloadBytesPerSec
        self.sessionUploadBytes = sessionUploadBytes
        self.sessionDownloadBytes = sessionDownloadBytes
        self.activeInterfaces = activeInterfaces
        self.primaryInterface = primaryInterface
        self.localIPv4 = localIPv4
    }

    static let empty = NetworkSnapshot(
        uploadBytesPerSec: 0,
        downloadBytesPerSec: 0,
        sessionUploadBytes: 0,
        sessionDownloadBytes: 0,
        activeInterfaces: [],
        primaryInterface: nil,
        localIPv4: nil
    )
}

/// 磁盘读写速率与累计吞吐快照
struct DiskIOSnapshot: Sendable {
    let readBytesPerSec: Double
    let writeBytesPerSec: Double
    let sessionReadBytes: UInt64
    let sessionWriteBytes: UInt64
    let temperatureCelsius: Double?

    init(
        readBytesPerSec: Double,
        writeBytesPerSec: Double,
        sessionReadBytes: UInt64,
        sessionWriteBytes: UInt64,
        temperatureCelsius: Double? = nil
    ) {
        self.readBytesPerSec = readBytesPerSec
        self.writeBytesPerSec = writeBytesPerSec
        self.sessionReadBytes = sessionReadBytes
        self.sessionWriteBytes = sessionWriteBytes
        self.temperatureCelsius = temperatureCelsius
    }

    static let empty = DiskIOSnapshot(
        readBytesPerSec: 0,
        writeBytesPerSec: 0,
        sessionReadBytes: 0,
        sessionWriteBytes: 0,
        temperatureCelsius: nil
    )
}

/// 电池状态与充放电功率快照
struct BatterySnapshot: Sendable {
    let isPresent: Bool
    let watts: Double
    let systemWatts: Double?
    let isCharging: Bool
    let externalConnected: Bool
    let fullyCharged: Bool
    let capacityPercent: Int
    let timeRemainingMinutes: Int?
    let cycleCount: Int
    let adapterWatts: Int
    let healthPercent: Int?
    let temperatureCelsius: Double?

    init(
        isPresent: Bool,
        watts: Double,
        systemWatts: Double?,
        isCharging: Bool,
        externalConnected: Bool,
        fullyCharged: Bool,
        capacityPercent: Int,
        timeRemainingMinutes: Int?,
        cycleCount: Int,
        adapterWatts: Int,
        healthPercent: Int? = nil,
        temperatureCelsius: Double? = nil
    ) {
        self.isPresent = isPresent
        self.watts = watts
        self.systemWatts = systemWatts
        self.isCharging = isCharging
        self.externalConnected = externalConnected
        self.fullyCharged = fullyCharged
        self.capacityPercent = capacityPercent
        self.timeRemainingMinutes = timeRemainingMinutes
        self.cycleCount = cycleCount
        self.adapterWatts = adapterWatts
        self.healthPercent = healthPercent
        self.temperatureCelsius = temperatureCelsius
    }

    static let empty = BatterySnapshot(
        isPresent: false,
        watts: 0,
        systemWatts: nil,
        isCharging: false,
        externalConnected: false,
        fullyCharged: false,
        capacityPercent: 0,
        timeRemainingMinutes: nil,
        cycleCount: 0,
        adapterWatts: 0,
        healthPercent: nil,
        temperatureCelsius: nil
    )
}

/// 单个应用/进程资源排行条目
struct ProcessUsageEntry: Sendable {
    let name: String
    let cpuPercent: Double
    let memoryBytes: UInt64
}

/// 按需采集的 Top 3 进程快照
struct TopProcessesSnapshot: Sendable {
    let topCPU: [ProcessUsageEntry]
    let topMemory: [ProcessUsageEntry]

    var incomplete = false
    static let empty = TopProcessesSnapshot(topCPU: [], topMemory: [])
}

/// 单次采样聚合结果
struct MetricsSnapshot: Sendable {
    let cpu: CPUSnapshot
    let memory: MemorySnapshot
    let network: NetworkSnapshot
    let disk: DiskIOSnapshot
    let battery: BatterySnapshot
    let gpu: GPUSnapshot

    init(
        cpu: CPUSnapshot,
        memory: MemorySnapshot,
        network: NetworkSnapshot,
        disk: DiskIOSnapshot,
        battery: BatterySnapshot,
        gpu: GPUSnapshot = .empty
    ) {
        self.cpu = cpu
        self.memory = memory
        self.network = network
        self.disk = disk
        self.battery = battery
        self.gpu = gpu
    }

    static let empty = MetricsSnapshot(
        cpu: .empty,
        memory: .empty,
        network: .empty,
        disk: .empty,
        battery: .empty,
        gpu: .empty
    )
}

/// 轻量格式化器，保证状态栏文本定宽不抖动
enum MetricsFormatter {
    static func formatCompactSpeed(_ bytesPerSec: Double, unit: SpeedUnit) -> String {
        let clamped = max(0, bytesPerSec)
        let value = unit == .bits ? clamped * 8.0 : clamped

        let units: [String]
        let divisor: Double
        switch unit {
        case .bytes:
            units = ["B", "K", "M", "G", "T"]
            divisor = 1024.0
        case .bits:
            units = ["b", "Kb", "Mb", "Gb", "Tb"]
            divisor = 1000.0
        }

        if value < 1 {
            return unit == .bytes ? "0 B" : "0 b"
        }

        var scaled = value
        var idx = 0
        while scaled >= divisor && idx < units.count - 1 {
            scaled /= divisor
            idx += 1
        }

        if idx == 0 || scaled >= 100 {
            return String(format: "%.0f%@", scaled, units[idx])
        }
        return String(format: "%.1f%@", scaled, units[idx])
    }

    static func formatDetailedSpeed(_ bytesPerSec: Double, unit: SpeedUnit) -> String {
        let clamped = max(0, bytesPerSec)
        let value = unit == .bits ? clamped * 8.0 : clamped
        let divisor: Double = unit == .bits ? 1000.0 : 1024.0
        let units = unit == .bits ? ["bps", "Kbps", "Mbps", "Gbps"] : ["B/s", "KB/s", "MB/s", "GB/s"]

        var scaled = value
        var idx = 0
        while scaled >= divisor && idx < units.count - 1 {
            scaled /= divisor
            idx += 1
        }

        if idx == 0 {
            return String(format: "%.0f %@", scaled, units[idx])
        }
        return String(format: "%.2f %@", scaled, units[idx])
    }

    static func formatCompactTemp(_ celsius: Double?, unit: TemperatureUnit) -> String {
        guard let celsius, celsius.isFinite else { return "--°" }
        let value = unit == .fahrenheit ? (celsius * 9.0 / 5.0 + 32.0) : celsius
        let suffix = unit == .fahrenheit ? "°F" : "°C"
        return String(format: "%.0f%@", value.rounded(), suffix)
    }

    static func formatDetailedTemp(_ celsius: Double?, unit: TemperatureUnit) -> String {
        guard let celsius, celsius.isFinite else { return "--" }
        let value = unit == .fahrenheit ? (celsius * 9.0 / 5.0 + 32.0) : celsius
        let suffix = unit == .fahrenheit ? "°F" : "°C"
        return String(format: "%.1f%@", value, suffix)
    }

    static func formatCompactWatts(_ battery: BatterySnapshot) -> String {
        guard battery.isPresent, battery.watts.isFinite else { return "--W" }
        let absW = abs(battery.watts)
        if battery.externalConnected && !battery.isCharging && absW < 0.5 {
            return battery.fullyCharged ? L10n.tr("battery.full") : L10n.tr("battery.hold")
        }
        if absW < 0.2 {
            return "0W"
        }
        let sign = battery.watts >= 0 ? "+" : "-"
        if absW >= 10 {
            return String(format: "%@%.0fW", sign, absW.rounded())
        }
        return String(format: "%@%.1fW", sign, absW)
    }

    static func formatMinutes(_ minutes: Int) -> String {
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 {
            return L10n.fmt("time.hours_mins", hours, mins)
        }
        return L10n.fmt("time.mins", mins)
    }

    static func formatCompactGB(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 100 {
            return String(format: "%.0fG", gb)
        }
        return String(format: "%.1fG", gb)
    }

    static func formatDetailedGB(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        return String(format: "%.2f GB", gb)
    }

    static func formatTotalBytes(_ bytes: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var scaled = Double(bytes)
        var idx = 0
        while scaled >= 1024.0 && idx < units.count - 1 {
            scaled /= 1024.0
            idx += 1
        }
        if idx == 0 {
            return String(format: "%.0f %@", scaled, units[idx])
        }
        return String(format: "%.2f %@", scaled, units[idx])
    }

    static func formatCompactSwap(_ usedBytes: UInt64, totalBytes: UInt64) -> String {
        if usedBytes < 1_048_576 {
            return "0M"
        }
        func short(_ bytes: UInt64) -> String {
            let gb = Double(bytes) / 1_073_741_824.0
            if gb >= 1.0 {
                return String(format: "%.1fG", gb)
            }
            let mb = Double(bytes) / 1_048_576.0
            return String(format: "%.0fM", mb)
        }
        if totalBytes > 0 {
            return "\(short(usedBytes))/\(short(totalBytes))"
        }
        return short(usedBytes)
    }
}

/// 通过 IOKit HID 温度传感器读取 Apple Silicon 核心温度（零第三方依赖、ARC 安全）
private final class ThermalSensorReader {
    private typealias CreateClientFn = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias SetMatchingFn = @convention(c) (CFTypeRef, CFDictionary) -> Void
    private typealias CopyServicesFn = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFn = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias CopyEventFn = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias GetFloatValueFn = @convention(c) (CFTypeRef, UInt32) -> Double

    private let dlHandle: UnsafeMutableRawPointer?
    private let copyEventFn: CopyEventFn?
    private let getFloatFn: GetFloatValueFn?
    private let client: CFTypeRef?
    private var dieServices: [CFTypeRef] = []
    private var ssdServices: [CFTypeRef] = []
    private var gpuServices: [CFTypeRef] = []
    private var batteryServices: [CFTypeRef] = []

    init() {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else {
            self.dlHandle = nil
            self.copyEventFn = nil
            self.getFloatFn = nil
            self.client = nil
            return
        }
        self.dlHandle = handle

        guard let createPtr = dlsym(handle, "IOHIDEventSystemClientCreate"),
              let setMatchPtr = dlsym(handle, "IOHIDEventSystemClientSetMatching"),
              let copyServicesPtr = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
              let copyPropPtr = dlsym(handle, "IOHIDServiceClientCopyProperty"),
              let copyEventPtr = dlsym(handle, "IOHIDServiceClientCopyEvent"),
              let getFloatPtr = dlsym(handle, "IOHIDEventGetFloatValue") else {
            self.copyEventFn = nil
            self.getFloatFn = nil
            self.client = nil
            return
        }

        let createFn = unsafeBitCast(createPtr, to: CreateClientFn.self)
        let setMatchFn = unsafeBitCast(setMatchPtr, to: SetMatchingFn.self)
        let copyServicesFn = unsafeBitCast(copyServicesPtr, to: CopyServicesFn.self)
        let copyPropFn = unsafeBitCast(copyPropPtr, to: CopyPropertyFn.self)
        self.copyEventFn = unsafeBitCast(copyEventPtr, to: CopyEventFn.self)
        self.getFloatFn = unsafeBitCast(getFloatPtr, to: GetFloatValueFn.self)

        guard let hidClient = createFn(kCFAllocatorDefault)?.takeRetainedValue() else {
            self.client = nil
            return
        }
        self.client = hidClient

        let matching: [String: Any] = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5]
        setMatchFn(hidClient, matching as CFDictionary)

        if let services = copyServicesFn(hidClient)?.takeRetainedValue() as? [AnyObject] {
            var preferred: [CFTypeRef] = []
            var fallback: [CFTypeRef] = []
            var ssd: [CFTypeRef] = []
            var gpu: [CFTypeRef] = []
            var battery: [CFTypeRef] = []
            for svc in services {
                let name = (copyPropFn(svc, "Product" as CFString)?.takeRetainedValue() as? String ?? "").lowercased()
                if name.contains("tdie") {
                    preferred.append(svc)
                } else if name.contains("cpu") || name.contains("soc") {
                    fallback.append(svc)
                } else if name.contains("nand") || name.contains("ssd") || name.contains("nvme") {
                    ssd.append(svc)
                } else if name.contains("battery") || name.contains("gas gauge") {
                    battery.append(svc)
                } else if name.contains("gpu") {
                    gpu.append(svc)
                }
            }
            let chosen = preferred.isEmpty ? fallback : preferred
            // 采样实测中温度读取是最大的 CPU 开销：超过 6 个传感器时等间隔抽取 6 个（覆盖各核心簇）
            if chosen.count > 6 {
                let step = Double(chosen.count) / 6.0
                self.dieServices = (0 ..< 6).map { chosen[Int(Double($0) * step)] }
            } else {
                self.dieServices = chosen
            }
            self.ssdServices = Array(ssd.prefix(2))
            self.gpuServices = Array(gpu.prefix(2))
            self.batteryServices = Array(battery.prefix(2))
        }
    }

    deinit {
        if let dlHandle {
            dlclose(dlHandle)
        }
    }

    func readTemperature() -> (avg: Double, peak: Double, count: Int)? {
        readAverageTemperature(from: dieServices, minTemp: 10.0)
    }

    func readSSDTemperature() -> Double? {
        readAverageTemperature(from: ssdServices, minTemp: 5.0)?.avg
    }

    func readGPUTemperature() -> Double? {
        readAverageTemperature(from: gpuServices, minTemp: 5.0)?.avg
    }

    func readBatteryTemperature() -> Double? {
        readAverageTemperature(from: batteryServices, minTemp: 5.0)?.avg
    }

    private func readAverageTemperature(from services: [CFTypeRef], minTemp: Double) -> (avg: Double, peak: Double, count: Int)? {
        guard let copyEventFn, let getFloatFn, !services.isEmpty else {
            return nil
        }

        var sum = 0.0
        var peak = 0.0
        var count = 0

        for svc in services {
            if let event = copyEventFn(svc, 15, 0, 0)?.takeRetainedValue() {
                let temp = getFloatFn(event, 15 << 16)
                if temp > minTemp && temp < 125.0 {
                    sum += temp
                    if temp > peak {
                        peak = temp
                    }
                    count += 1
                }
            }
        }

        guard count > 0 else { return nil }
        return (sum / Double(count), peak, count)
    }
}

/// 通过 AppleSMC 零权限读取秒级实时电池功耗（B0AV / B0AC）与整机功耗（PSTR）
private final class SMCPowerReader {
    private struct KeyInfo {
        let keyCode: UInt32
        let dataSize: UInt32
        let dataType: UInt32
    }

    private var service: io_service_t = 0
    private var connection: io_connect_t = 0
    private var keyInfos: [String: KeyInfo] = [:]
    private var gpuTempKeys: [String] = []
    private var ssdTempKeys: [String] = []
    private var batteryTempKeys: [String] = []
    private var lastReconnectUptime: TimeInterval?
    private var inBuf = [UInt8](repeating: 0, count: 80)
    private var outBuf = [UInt8](repeating: 0, count: 80)

    private static let candidateGPUTempKeys = ["Tg0j", "Tg0m", "Tg05", "Tg0D", "Tg0L", "Tg0T", "Tg0f", "Tg0k", "Tg0n", "TG0P"]
    private static let candidateSSDTempKeys = ["TH0x", "TH0a", "TH0b", "TH0c", "TN0D", "TN0H", "TN0P"]
    private static let candidateBatteryTempKeys = ["TB0T", "TB1T", "TB2T"]
    private static let typeFlt: UInt32 = 0x666C_7420 // "flt "
    private static let typeSP78: UInt32 = 0x7370_3738 // "sp78"

    init() {
        openConnection()
    }

    deinit {
        closeConnection()
    }

    private func openConnection() {
        closeConnection()
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard svc != 0 else { return }
        var conn: io_connect_t = 0
        guard IOServiceOpen(svc, mach_task_self_, 0, &conn) == KERN_SUCCESS, conn != 0 else {
            IOObjectRelease(svc)
            return
        }
        self.service = svc
        self.connection = conn

        for name in ["B0AV", "B0AC", "PSTR"] {
            if let info = fetchKeyInfo(name) {
                keyInfos[name] = info
            }
        }
        gpuTempKeys = probeTempKeys(Self.candidateGPUTempKeys, limit: 2)
        ssdTempKeys = probeTempKeys(Self.candidateSSDTempKeys, limit: 2)
        batteryTempKeys = probeTempKeys(Self.candidateBatteryTempKeys, limit: 2)
    }

    private func probeTempKeys(_ candidates: [String], limit: Int) -> [String] {
        var found: [String] = []
        for name in candidates {
            if let info = fetchKeyInfo(name), (info.dataType == Self.typeFlt && info.dataSize == 4) || (info.dataType == Self.typeSP78 && info.dataSize == 2) {
                keyInfos[name] = info
                found.append(name)
                if found.count >= limit { break }
            }
        }
        return found
    }

    private func closeConnection() {
        keyInfos.removeAll(keepingCapacity: true)
        gpuTempKeys.removeAll(keepingCapacity: true)
        ssdTempKeys.removeAll(keepingCapacity: true)
        batteryTempKeys.removeAll(keepingCapacity: true)
        if connection != 0 {
            IOServiceClose(connection)
            connection = 0
        }
        if service != 0 {
            IOObjectRelease(service)
            service = 0
        }
    }

    /// 节流重连（至少间隔 60 秒），避免极端情况下 SMC 不可用时反复触发重连开销
    private func reconnectIfAllowed() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastReconnectUptime, (now - last) < 60.0 {
            return false
        }
        lastReconnectUptime = now
        openConnection()
        return connection != 0
    }

    func readBatteryWatts() -> Double? {
        guard let voltageMV: Int = readValueBytes(keyName: "B0AV", parse: { bytes in
            guard bytes.count >= 2 else { return nil }
            #if arch(arm64)
            return Int(UInt16(bytes[0]) | (UInt16(bytes[1]) << 8))
            #else
            return Int((UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
            #endif
        }), voltageMV >= 5_000, voltageMV <= 30_000 else {
            return nil
        }

        guard let currentMA: Int = readValueBytes(keyName: "B0AC", parse: { bytes in
            guard bytes.count >= 2 else { return nil }
            #if arch(arm64)
            return Int(Int16(bitPattern: UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)))
            #else
            return Int(Int16(bitPattern: (UInt16(bytes[0]) << 8) | UInt16(bytes[1])))
            #endif
        }), abs(currentMA) <= 25_000 else {
            return nil
        }

        return Double(voltageMV) * Double(currentMA) / 1_000_000.0
    }

    func readSystemWatts() -> Double? {
        readValueBytes(keyName: "PSTR", parse: { bytes -> Double? in
            guard bytes.count == 4 else { return nil }
            let value = bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
            let d = Double(value)
            guard d.isFinite, d >= 0.1, d <= 300.0 else { return nil }
            return d
        })
    }

    func readGPUTemperature() -> Double? { readTemperature(keys: \.gpuTempKeys) }
    func readSSDTemperature() -> Double? { readTemperature(keys: \.ssdTempKeys) }
    func readBatteryTemperature() -> Double? { readTemperature(keys: \.batteryTempKeys) }

    private func readTemperature(keys: KeyPath<SMCPowerReader, [String]>) -> Double? {
        // 首次连接失败时键列表为空，必须先重连再读取列表。沿用 60 秒退避。
        guard connection != 0 || reconnectIfAllowed() else { return nil }
        var sum = 0.0
        var count = 0
        for key in self[keyPath: keys] {
            guard let info = keyInfos[key] else { continue }
            let value: Double? = readValueBytes(keyName: key) { bytes in
                if info.dataType == Self.typeFlt && bytes.count == 4 {
                    let f = bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
                    return Double(f)
                } else if info.dataType == Self.typeSP78 && bytes.count == 2 {
                    let raw = Int16(bitPattern: (UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
                    return Double(raw) / 256.0
                }
                return nil
            }
            if let value, value.isFinite, value > 5.0, value < 125.0 {
                sum += value
                count += 1
            }
        }
        guard count > 0 else { return nil }
        return sum / Double(count)
    }

    private func fetchKeyInfo(_ name: String) -> KeyInfo? {
        guard connection != 0, name.utf8.count == 4 else { return nil }
        let code = name.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        inBuf.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        outBuf.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }

        putUInt32(&inBuf, offset: 0, value: code)
        inBuf[42] = 9 // kSMCGetKeyInfo
        var outSize = 80
        let kr = IOConnectCallStructMethod(connection, 2, &inBuf, 80, &outBuf, &outSize)
        guard kr == KERN_SUCCESS, outSize > 40, outBuf[40] == 0 else { return nil }

        let size = getUInt32(outBuf, offset: 28)
        let type = getUInt32(outBuf, offset: 32)
        guard size > 0, size <= 32 else { return nil }
        return KeyInfo(keyCode: code, dataSize: size, dataType: type)
    }

    private func readValueBytes<T>(keyName: String, parse: (UnsafeBufferPointer<UInt8>) -> T?) -> T? {
        if connection == 0 && !reconnectIfAllowed() {
            return nil
        }
        guard var info = keyInfos[keyName] else { return nil }

        func performRead(_ keyInfo: KeyInfo) -> kern_return_t {
            inBuf.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
            outBuf.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
            putUInt32(&inBuf, offset: 0, value: keyInfo.keyCode)
            putUInt32(&inBuf, offset: 28, value: keyInfo.dataSize)
            inBuf[42] = 5 // kSMCReadKey
            var outSize = 80
            let result = IOConnectCallStructMethod(connection, 2, &inBuf, 80, &outBuf, &outSize)
            if result == KERN_SUCCESS, outSize < 48 + Int(keyInfo.dataSize) { return kIOReturnUnderrun }
            return result
        }

        var kr = performRead(info)
        if kr != KERN_SUCCESS {
            guard reconnectIfAllowed(), let refreshedInfo = keyInfos[keyName] else {
                return nil
            }
            info = refreshedInfo
            kr = performRead(info)
        }
        guard kr == KERN_SUCCESS, outBuf[40] == 0 else { return nil }

        let count = Int(info.dataSize)
        return outBuf.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return nil }
            let slice = UnsafeBufferPointer(start: base + 48, count: count)
            return parse(slice)
        }
    }

    private func putUInt32(_ buf: inout [UInt8], offset: Int, value: UInt32) {
        var v = value
        withUnsafeBytes(of: &v) { src in
            for i in 0..<4 {
                buf[offset + i] = src[i]
            }
        }
    }

    private func getUInt32(_ buf: [UInt8], offset: Int) -> UInt32 {
        UInt32(buf[offset])
            | (UInt32(buf[offset + 1]) << 8)
            | (UInt32(buf[offset + 2]) << 16)
            | (UInt32(buf[offset + 3]) << 24)
    }
}

/// 通过 IOAccelerator 零权限读取 Apple Silicon GPU 利用率与显存占用
private final class GPUMetricsReader {
    private var service: io_service_t = 0
    private var modelName: String?
    private var lastReconnectUptime: TimeInterval?

    init() {
        resolveService()
    }

    deinit {
        if service != 0 {
            IOObjectRelease(service)
        }
    }

    private func resolveService() {
        if service != 0 {
            IOObjectRelease(service)
            service = 0
        }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else {
            return
        }
        defer { IOObjectRelease(iterator) }
        while case let candidate = IOIteratorNext(iterator), candidate != 0 {
            if let prop = IORegistryEntryCreateCFProperty(candidate, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
               prop["Device Utilization %"] != nil || prop["Renderer Utilization %"] != nil {
                service = candidate
                modelName = IORegistryEntryCreateCFProperty(candidate, "model" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
                return
            }
            IOObjectRelease(candidate)
        }
    }

    func readGPU(now: TimeInterval) -> GPUSnapshot {
        if service == 0 {
            if let last = lastReconnectUptime, (now - last) < 60.0 {
                return .empty
            }
            lastReconnectUptime = now
            resolveService()
            guard service != 0 else { return .empty }
        }

        guard let stats = IORegistryEntryCreateCFProperty(
            service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() as? [String: Any] else {
            if let last = lastReconnectUptime, (now - last) < 60.0 {
                return .empty
            }
            lastReconnectUptime = now
            resolveService()
            return .empty
        }

        let devPct = (stats["Device Utilization %"] as? NSNumber)?.doubleValue ?? 0
        let rendererPct = (stats["Renderer Utilization %"] as? NSNumber)?.doubleValue ?? 0
        let tilerPct = (stats["Tiler Utilization %"] as? NSNumber)?.doubleValue ?? 0
        let inUse = (stats["In use system memory"] as? NSNumber)?.uint64Value

        return GPUSnapshot(
            isAvailable: true,
            utilizationRatio: devPct / 100,
            rendererRatio: rendererPct / 100,
            tilerRatio: tilerPct / 100,
            inUseMemoryBytes: inUse,
            modelName: modelName
        )
    }
}

/// 系统功耗可能不受机型支持。记住上次是否请求过，避免因读数为空而每秒重试。
struct BatteryPolling {
    private var lastRead: TimeInterval?
    private var requestedSystemPower = false

    mutating func begin(at now: TimeInterval, force: Bool, includeSystemPower: Bool, unavailable: Bool) -> Bool {
        if let lastRead {
            let elapsed = now - lastRead
            if unavailable {
                // 服务暂时离线或台式机没有电池。唤醒时 resetBaselines 会重置等待时间。
                if elapsed < 30 { return false }
            } else if !force && elapsed < 2 && !(includeSystemPower && !requestedSystemPower) {
                return false
            }
        }
        lastRead = now
        requestedSystemPower = includeSystemPower
        return true
    }
}

/// 底层系统指标采集器，仅在专用后台串行队列调用。
final class SystemMetricsSampler {
    private struct CPUTicks {
        var user: UInt64
        var system: UInt64
        var idle: UInt64
        var nice: UInt64
    }

    private final class SensorReaders {
        lazy var thermal = ThermalSensorReader()
        lazy var smc = SMCPowerReader()
        lazy var gpu = GPUMetricsReader()
    }

    private var sensors = SensorReaders()
    private var dynamicStore: SCDynamicStore?
    private let hostPort: mach_port_t = mach_host_self()
    private let pageSizeBytes: UInt64
    private let totalPhysicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory

    private var prevCPUTicks: CPUTicks?
    private var prevPerCoreTicks: [CPUTicks] = []
    private var lastThermal: (avg: Double, peak: Double, count: Int)?
    private var lastThermalUptime: TimeInterval?
    private var lastGPUThermal: Double?
    private var lastGPUThermalUptime: TimeInterval?
    private var lastSSDThermal: Double?
    private var lastSSDThermalUptime: TimeInterval?
    private var lastBatteryThermal: Double?
    private var lastBatteryThermalUptime: TimeInterval?
    private var lastPressureLevel: Int = 0
    private var lastPressurePercent: Int?
    private var lastPressureUptime: TimeInterval?

    private var networkCounters = DeviceCounters()
    private var diskCounters = DeviceCounters()
    private var cachedPrimaryInterface: String?
    private var cachedPrimaryIfIndex: UInt16?
    private var lastPrimaryRouteUptime: TimeInterval?
    private var lastNetworkScope: NetworkScope?

    private var lastBattery: BatterySnapshot?
    private var batteryPolling = BatteryPolling()
    private var lastBatteryMetaUptime: TimeInterval?
    private var cachedMaxCapacity: Int = 100
    private var cachedTimeMinutes: Int?
    private var cachedCycleCount: Int = 0
    private var cachedAdapterWatts: Int = 0
    private var cachedHealthPercent: Int?
    private var lastExternalConnected: Bool?
    private var lastIsCharging: Bool?
    private var batteryService: io_service_t = 0
    private var iflistBuffer: [UInt8] = []

    init() {
        var pageSize: vm_size_t = 0
        if host_page_size(hostPort, &pageSize) == KERN_SUCCESS, pageSize > 0 {
            self.pageSizeBytes = UInt64(pageSize)
        } else {
            self.pageSizeBytes = 16_384
        }
    }

    deinit {
        if batteryService != 0 {
            IOObjectRelease(batteryService)
        }
        mach_port_deallocate(mach_task_self_, hostPort)
    }

    /// 休眠唤醒时调用，清空差分基线以防出现虚高尖峰
    func resetBaselines(afterSystemSleep: Bool = false) {
        if afterSystemSleep {
            // 休眠后服务可能已经重建。仅在下一次请求相应指标时重新获取句柄。
            sensors = SensorReaders()
            dynamicStore = nil
            if batteryService != 0 {
                IOObjectRelease(batteryService)
                batteryService = 0
            }
            lastBattery = nil
        }
        prevCPUTicks = nil
        prevPerCoreTicks.removeAll(keepingCapacity: true)
        lastThermalUptime = nil
        lastGPUThermalUptime = nil
        lastSSDThermalUptime = nil
        lastBatteryThermalUptime = nil
        lastPressureUptime = nil
        networkCounters.resetBaseline()
        diskCounters.resetBaseline()
        lastPrimaryRouteUptime = nil
        batteryPolling = BatteryPolling()
        lastBatteryMetaUptime = nil
    }

    func sample(mask: SampleMask = .all, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> MetricsSnapshot {
        autoreleasepool {
            let cpu: CPUSnapshot
            if mask.includeCPU || mask.includeCPUTemp {
                cpu = sampleCPU(
                    includeLoad: mask.includeCPU,
                    includeTemp: mask.includeCPUTemp,
                    forceSlow: mask.forceSlowSensors,
                    now: now
                )
            } else {
                prevCPUTicks = nil
                prevPerCoreTicks.removeAll(keepingCapacity: true)
                cpu = .empty
            }

            let gpuTemp = mask.includeGPUTemp ? sampleGPUTemperature(forceSlow: mask.forceSlowSensors, now: now) : nil
            let gpu: GPUSnapshot
            if mask.includeGPU {
                let raw = sensors.gpu.readGPU(now: now)
                gpu = GPUSnapshot(
                    isAvailable: raw.isAvailable,
                    utilizationRatio: raw.utilizationRatio,
                    rendererRatio: raw.rendererRatio,
                    tilerRatio: raw.tilerRatio,
                    inUseMemoryBytes: raw.inUseMemoryBytes,
                    modelName: raw.modelName,
                    temperatureCelsius: gpuTemp
                )
            } else if gpuTemp != nil {
                gpu = GPUSnapshot(
                    isAvailable: false,
                    utilizationRatio: 0,
                    rendererRatio: 0,
                    tilerRatio: 0,
                    inUseMemoryBytes: nil,
                    modelName: nil,
                    temperatureCelsius: gpuTemp
                )
            } else {
                gpu = .empty
            }

            let memory = mask.includeMemory ? sampleMemory(includeDetails: mask.includeMemoryDetails, now: now) : .empty
            let network: NetworkSnapshot
            if mask.includeNetwork {
                network = sampleNetwork(
                    now: now,
                    collectNames: mask.includeInterfaceNames,
                    scope: mask.networkScope,
                    includeLocalIP: mask.includeLocalIP,
                    forceSlow: mask.forceSlowSensors
                )
            } else {
                networkCounters.resetBaseline()
                network = .empty
            }

            let ssdTemp = mask.includeSSDTemp ? sampleSSDTemperature(forceSlow: mask.forceSlowSensors, now: now) : nil
            let disk: DiskIOSnapshot
            if mask.includeDiskIO {
                let raw = sampleDiskIO(now: now)
                disk = DiskIOSnapshot(
                    readBytesPerSec: raw.readBytesPerSec,
                    writeBytesPerSec: raw.writeBytesPerSec,
                    sessionReadBytes: raw.sessionReadBytes,
                    sessionWriteBytes: raw.sessionWriteBytes,
                    temperatureCelsius: ssdTemp
                )
            } else {
                diskCounters.resetBaseline()
                disk = DiskIOSnapshot(
                    readBytesPerSec: 0,
                    writeBytesPerSec: 0,
                    sessionReadBytes: 0,
                    sessionWriteBytes: 0,
                    temperatureCelsius: ssdTemp
                )
            }

            let batTemp = mask.includeBatteryTemp ? sampleBatteryTemperature(forceSlow: mask.forceSlowSensors, now: now) : nil
            let battery: BatterySnapshot
            if mask.includeBattery {
                let raw = sampleBattery(forceSlow: mask.forceSlowSensors, includeSystemPower: mask.includeSystemPower, now: now)
                battery = BatterySnapshot(
                    isPresent: raw.isPresent,
                    watts: raw.watts,
                    systemWatts: raw.systemWatts,
                    isCharging: raw.isCharging,
                    externalConnected: raw.externalConnected,
                    fullyCharged: raw.fullyCharged,
                    capacityPercent: raw.capacityPercent,
                    timeRemainingMinutes: raw.timeRemainingMinutes,
                    cycleCount: raw.cycleCount,
                    adapterWatts: raw.adapterWatts,
                    healthPercent: raw.healthPercent,
                    temperatureCelsius: batTemp ?? raw.temperatureCelsius
                )
            } else if let batTemp {
                if let cached = lastBattery {
                    battery = BatterySnapshot(
                        isPresent: cached.isPresent,
                        watts: cached.watts,
                        systemWatts: cached.systemWatts,
                        isCharging: cached.isCharging,
                        externalConnected: cached.externalConnected,
                        fullyCharged: cached.fullyCharged,
                        capacityPercent: cached.capacityPercent,
                        timeRemainingMinutes: cached.timeRemainingMinutes,
                        cycleCount: cached.cycleCount,
                        adapterWatts: cached.adapterWatts,
                        healthPercent: cached.healthPercent,
                        temperatureCelsius: batTemp
                    )
                } else {
                    battery = BatterySnapshot(
                        isPresent: false,
                        watts: 0,
                        systemWatts: nil,
                        isCharging: false,
                        externalConnected: false,
                        fullyCharged: false,
                        capacityPercent: 0,
                        timeRemainingMinutes: nil,
                        cycleCount: 0,
                        adapterWatts: 0,
                        healthPercent: nil,
                        temperatureCelsius: batTemp
                    )
                }
            } else {
                battery = .empty
            }

            return MetricsSnapshot(
                cpu: cpu,
                memory: memory,
                network: network,
                disk: disk,
                battery: battery,
                gpu: gpu
            )
        }
    }

    /// 读取芯片型号显示名称（如 "Apple M5"），供仪表盘副标题展示
    static func chipDisplayName() -> String {
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else {
            return "Apple Silicon"
        }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0) == 0 else {
            return "Apple Silicon"
        }
        let brand = buf.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return brand.isEmpty ? "Mac" : brand
    }

    /// 读取 CPU 核心拓扑（如 "10核 (4大+6能效)" / "10 cores (4P+6E)"）
    static func cpuCoreTopologySummary() -> String? {
        func intVal(_ key: String) -> Int? {
            var v: Int32 = 0
            var sz = MemoryLayout<Int32>.size
            return sysctlbyname(key, &v, &sz, nil, 0) == 0 ? Int(v) : nil
        }
        guard let total = intVal("hw.ncpu"), total > 0 else { return nil }
        if let levels = intVal("hw.nperflevels"), levels >= 2,
           let pCores = intVal("hw.perflevel0.logicalcpu"),
           let eCores = intVal("hw.perflevel1.logicalcpu"),
           pCores > 0 && eCores > 0 {
            return L10n.fmt("cpu.topology.pe", total, pCores, eCores)
        }
        return L10n.fmt("cpu.topology.single", total)
    }

    /// 计算电池最大容量健康度百分比（1...100），输入无效时返回 nil
    static func computeBatteryHealthPercent(nominalOrMaxMAh: Int, designMAh: Int) -> Int? {
        guard nominalOrMaxMAh > 0, designMAh > 0 else { return nil }
        let raw = (Double(nominalOrMaxMAh) / Double(designMAh) * 100.0).rounded()
        return Int(min(100, max(1, raw)))
    }

    /// 一次性检测机器是否内置电池（启动时确定宽度，避免首次采样前后跳变）
    static func hasBuiltInBattery() -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if service != 0 {
            IOObjectRelease(service)
            return true
        }
        return false
    }

    /// 读取当前进程自身物理内存 footprint（仅在打开下拉菜单时按需调用）
    static func selfPhysicalFootprintBytes() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride)
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        return UInt64(info.phys_footprint)
    }

    func sampleCPU(includeLoad: Bool, includeTemp: Bool, forceSlow: Bool, now: TimeInterval) -> CPUSnapshot {
        var userRatio = 0.0
        var systemRatio = 0.0
        var totalRatio = 0.0
        var perCoreRatios: [Double] = []

        if includeLoad {
            var numCPUs: natural_t = 0
            var cpuInfo: processor_info_array_t?
            var numCpuInfo: mach_msg_type_number_t = 0

            let kr = host_processor_info(
                hostPort,
                PROCESSOR_CPU_LOAD_INFO,
                &numCPUs,
                &cpuInfo,
                &numCpuInfo
            )

            if kr == KERN_SUCCESS, let info = cpuInfo {
                defer {
                    let byteCount = vm_size_t(numCpuInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
                    vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), byteCount)
                }

                var sumUser: UInt64 = 0
                var sumSystem: UInt64 = 0
                var sumIdle: UInt64 = 0
                var sumNice: UInt64 = 0

                let coreCount = Int(numCPUs)
                var currPerCore: [CPUTicks] = []
                currPerCore.reserveCapacity(coreCount)
                let canDiffCores = prevPerCoreTicks.count == coreCount
                if canDiffCores {
                    perCoreRatios.reserveCapacity(coreCount)
                }

                let stride = Int(CPU_STATE_MAX)
                for cpu in 0 ..< coreCount {
                    let base = cpu * stride
                    guard base + Int(CPU_STATE_NICE) < Int(numCpuInfo) else { break }
                    let u = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
                    let s = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
                    let id = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
                    let n = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))

                    sumUser &+= u
                    sumSystem &+= s
                    sumIdle &+= id
                    sumNice &+= n

                    let coreCurr = CPUTicks(user: u, system: s, idle: id, nice: n)
                    if canDiffCores {
                        let corePrev = prevPerCoreTicks[cpu]
                        let cu = coreCurr.user >= corePrev.user ? coreCurr.user - corePrev.user : 0
                        let cs = coreCurr.system >= corePrev.system ? coreCurr.system - corePrev.system : 0
                        let cid = coreCurr.idle >= corePrev.idle ? coreCurr.idle - corePrev.idle : 0
                        let cn = coreCurr.nice >= corePrev.nice ? coreCurr.nice - corePrev.nice : 0
                        let cTotal = cu + cs + cid + cn
                        if cTotal > 0 {
                            let busy = Double(cu + cs + cn) / Double(cTotal)
                            perCoreRatios.append(min(max(busy, 0), 1))
                        } else {
                            perCoreRatios.append(0)
                        }
                    }
                    currPerCore.append(coreCurr)
                }
                prevPerCoreTicks = currPerCore

                let curr = CPUTicks(user: sumUser, system: sumSystem, idle: sumIdle, nice: sumNice)
                if let prev = prevCPUTicks {
                    let dUser = curr.user >= prev.user ? curr.user - prev.user : 0
                    let dSys = curr.system >= prev.system ? curr.system - prev.system : 0
                    let dIdle = curr.idle >= prev.idle ? curr.idle - prev.idle : 0
                    let dNice = curr.nice >= prev.nice ? curr.nice - prev.nice : 0
                    let totalTicks = dUser + dSys + dIdle + dNice

                    if totalTicks > 0 {
                        userRatio = Double(dUser + dNice) / Double(totalTicks)
                        systemRatio = Double(dSys) / Double(totalTicks)
                        totalRatio = min(max(userRatio + systemRatio, 0), 1)
                    }
                }
                prevCPUTicks = curr
            }
        } else {
            prevCPUTicks = nil
            prevPerCoreTicks.removeAll(keepingCapacity: true)
        }

        let thermal: (avg: Double, peak: Double, count: Int)?
        if includeTemp {
            let shouldRefreshThermal = forceSlow
                || lastThermalUptime == nil
                || (now - (lastThermalUptime ?? 0)) >= 4.0
            if shouldRefreshThermal {
                lastThermal = sensors.thermal.readTemperature()
                lastThermalUptime = now
            }
            thermal = lastThermal
        } else {
            thermal = nil
        }

        return CPUSnapshot(
            totalRatio: totalRatio,
            userRatio: userRatio,
            systemRatio: systemRatio,
            temperatureCelsius: thermal?.avg,
            peakTemperatureCelsius: thermal?.peak,
            sensorCount: thermal?.count ?? 0,
            perCoreRatios: perCoreRatios
        )
    }

    /// 将内核 `kern.memorystatus_level`（系统可用内存余量百分比 0...100）转换为内存压力百分比（0...100）。
    static func computeMemoryPressurePercent(freeLevelPercent: Int) -> Int? {
        guard (0...100).contains(freeLevelPercent) else { return nil }
        return 100 - freeLevelPercent
    }

    func sampleMemory(includeDetails: Bool = false, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> MemorySnapshot {
        guard pageSizeBytes > 0 else { return .empty }

        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(hostPort, HOST_VM_INFO64, intPtr, &count)
            }
        }

        guard result == KERN_SUCCESS else {
            return .empty
        }

        let internalPages = UInt64(vmStats.internal_page_count)
        let purgeablePages = UInt64(vmStats.purgeable_count)
        let appPages = internalPages > purgeablePages ? (internalPages - purgeablePages) : 0
        let wiredPages = UInt64(vmStats.wire_count)
        let compressedPages = UInt64(vmStats.compressor_page_count)
        let externalPages = UInt64(vmStats.external_page_count)

        let appBytes = appPages * pageSizeBytes
        let wiredBytes = wiredPages * pageSizeBytes
        let compressedBytes = compressedPages * pageSizeBytes
        let cachedBytes = (externalPages + purgeablePages) * pageSizeBytes
        let usedBytes = appBytes + wiredBytes + compressedBytes

        var swapUsed: UInt64 = 0
        var swapTotal: UInt64 = 0
        if includeDetails {
            var swap = xsw_usage()
            var swapSize = MemoryLayout<xsw_usage>.size
            if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
                swapUsed = UInt64(swap.xsu_used)
                swapTotal = UInt64(swap.xsu_total)
            }
        }
        if includeDetails || lastPressureUptime == nil || (now - (lastPressureUptime ?? 0)) >= 4.0 {
            var rawPressure: Int32 = 0
            var pSize = MemoryLayout<Int32>.size
            if sysctlbyname("kern.memorystatus_vm_pressure_level", &rawPressure, &pSize, nil, 0) == 0 {
                lastPressureLevel = Int(rawPressure)
            } else {
                lastPressureLevel = 0
            }
            var rawFreeLevel: Int32 = -1
            var freeSize = MemoryLayout<Int32>.size
            if sysctlbyname("kern.memorystatus_level", &rawFreeLevel, &freeSize, nil, 0) == 0 {
                lastPressurePercent = Self.computeMemoryPressurePercent(freeLevelPercent: Int(rawFreeLevel))
            } else {
                lastPressurePercent = nil
            }
            lastPressureUptime = now
        }

        return MemorySnapshot(
            totalBytes: totalPhysicalMemory,
            appBytes: appBytes,
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes,
            cachedBytes: cachedBytes,
            usedBytes: min(usedBytes, totalPhysicalMemory),
            swapUsedBytes: swapUsed,
            swapTotalBytes: swapTotal,
            pressureLevel: lastPressureLevel,
            pressurePercent: lastPressurePercent
        )
    }

    func sampleNetwork(
        now: TimeInterval,
        collectNames: Bool,
        scope: NetworkScope = .primary,
        includeLocalIP: Bool = false,
        forceSlow: Bool = false
    ) -> NetworkSnapshot {
        if let lastScope = lastNetworkScope, lastScope != scope {
            networkCounters.resetBaseline()
        }
        lastNetworkScope = scope

        if scope == .primary || collectNames || includeLocalIP {
            resolvePrimaryInterface(force: forceSlow, now: now)
        }

        let filterIndex: UInt16? = (scope == .primary) ? cachedPrimaryIfIndex : nil
        let names = readPhysicalInterfaces(collectNames: collectNames, filterIndex: filterIndex)
        let rates = networkCounters.finish(at: now)
        let ip = includeLocalIP ? readLocalIPv4(preferredInterface: cachedPrimaryInterface) : nil

        return NetworkSnapshot(
            uploadBytesPerSec: rates.output,
            downloadBytesPerSec: rates.input,
            sessionUploadBytes: networkCounters.totalOut,
            sessionDownloadBytes: networkCounters.totalIn,
            activeInterfaces: names,
            primaryInterface: (scope == .primary || collectNames || includeLocalIP) ? cachedPrimaryInterface : nil,
            localIPv4: ip
        )
    }

    private func resolvePrimaryInterface(force: Bool, now: TimeInterval) {
        if !force, let last = lastPrimaryRouteUptime, (now - last) < 5.0 {
            return
        }
        lastPrimaryRouteUptime = now

        if dynamicStore == nil {
            dynamicStore = SCDynamicStoreCreate(nil, "io.github.ht7850142.menubar-pulse.net" as CFString, nil, nil)
        }
        guard let store = dynamicStore else {
            cachedPrimaryInterface = nil
            cachedPrimaryIfIndex = nil
            return
        }
        let ipv4Dict = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        let ipv6Dict = ipv4Dict == nil
            ? (SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv6" as CFString) as? [String: Any])
            : nil
        let name = (ipv4Dict?["PrimaryInterface"] as? String) ?? (ipv6Dict?["PrimaryInterface"] as? String)
        cachedPrimaryInterface = name

        // 若主路由指向 VPN (utun*) 等非物理网卡，保留 nil 过滤以回退到物理网卡统计，避免网速误归零
        if let name, (name.hasPrefix("en") || name.hasPrefix("pdp_ip")) {
            let idx = if_nametoindex(name)
            cachedPrimaryIfIndex = (idx > 0 && idx <= UInt32(UInt16.max)) ? UInt16(idx) : nil
        } else {
            cachedPrimaryIfIndex = nil
        }
    }

    private func readLocalIPv4(preferredInterface: String?) -> String? {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return nil }
        defer { freeifaddrs(first) }

        var preferredIP: String?
        var fallbackEnIP: String?
        var cur: UnsafeMutablePointer<ifaddrs>? = first
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))

        while let ptr = cur {
            let ifa = ptr.pointee
            cur = ifa.ifa_next
            guard let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: ifa.ifa_name)
            guard !name.hasPrefix("lo") else { continue }

            var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            guard inet_ntop(AF_INET, &addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil else { continue }
            let ip = buf.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            guard !ip.hasPrefix("127."), !ip.hasPrefix("169.254.") else { continue }

            if let preferredInterface, name == preferredInterface {
                preferredIP = ip
                break
            }
            if fallbackEnIP == nil && name.hasPrefix("en") {
                fallbackEnIP = ip
            }
        }
        return preferredIP ?? fallbackEnIP
    }

    private func sampleGPUTemperature(forceSlow: Bool, now: TimeInterval) -> Double? {
        if forceSlow || lastGPUThermalUptime == nil || (now - (lastGPUThermalUptime ?? 0)) >= 4.0 {
            lastGPUThermal = sensors.smc.readGPUTemperature() ?? sensors.thermal.readGPUTemperature()
            lastGPUThermalUptime = now
        }
        return lastGPUThermal
    }

    private func sampleSSDTemperature(forceSlow: Bool, now: TimeInterval) -> Double? {
        if forceSlow || lastSSDThermalUptime == nil || (now - (lastSSDThermalUptime ?? 0)) >= 4.0 {
            lastSSDThermal = sensors.thermal.readSSDTemperature() ?? sensors.smc.readSSDTemperature()
            lastSSDThermalUptime = now
        }
        return lastSSDThermal
    }

    private func sampleBatteryTemperature(forceSlow: Bool, now: TimeInterval) -> Double? {
        if forceSlow || lastBatteryThermalUptime == nil || (now - (lastBatteryThermalUptime ?? 0)) >= 4.0 {
            lastBatteryThermal = sensors.thermal.readBatteryTemperature() ?? sensors.smc.readBatteryTemperature()
            lastBatteryThermalUptime = now
        }
        return lastBatteryThermal
    }

    func sampleDiskIO(now: TimeInterval) -> DiskIOSnapshot {
        var iterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS {
            defer { IOObjectRelease(iterator) }
            while case let service = IOIteratorNext(iterator), service != 0 {
                defer { IOObjectRelease(service) }
                var id: UInt64 = 0
                guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS,
                      let stats = IORegistryEntryCreateCFProperty(
                        service, "Statistics" as CFString, kCFAllocatorDefault, 0
                      )?.takeRetainedValue() as? [String: Any],
                      let read = stats["Bytes (Read)"] as? NSNumber,
                      let write = stats["Bytes (Write)"] as? NSNumber else { continue }
                diskCounters.record(id, input: read.uint64Value, output: write.uint64Value)
            }
        }
        let rates = diskCounters.finish(at: now)
        return DiskIOSnapshot(
            readBytesPerSec: rates.input,
            writeBytesPerSec: rates.output,
            sessionReadBytes: diskCounters.totalIn,
            sessionWriteBytes: diskCounters.totalOut
        )
    }

    func sampleBattery(forceSlow: Bool, includeSystemPower: Bool, now: TimeInterval) -> BatterySnapshot {
        guard batteryPolling.begin(at: now, force: forceSlow, includeSystemPower: includeSystemPower,
                                   unavailable: lastBattery?.isPresent == false) else { return lastBattery ?? .empty }

        // 缓存电池服务句柄；通过轻量 CurrentCapacity 校验有效性，失效时自动重连一次
        func resolveBatteryService() -> io_service_t {
            if batteryService == 0 {
                batteryService = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
                lastBatteryMetaUptime = nil
            }
            return batteryService
        }

        var service = resolveBatteryService()
        guard service != 0 else {
            lastBattery = .empty
            return .empty
        }

        var rawCurrentCap = (IORegistryEntryCreateCFProperty(service, "CurrentCapacity" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.intValue
        if rawCurrentCap == nil {
            IOObjectRelease(service)
            batteryService = 0
            service = resolveBatteryService()
            if service != 0 {
                rawCurrentCap = (IORegistryEntryCreateCFProperty(service, "CurrentCapacity" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.intValue
            }
        }

        guard service != 0, let currentCap = rawCurrentCap else {
            if service != 0 {
                IOObjectRelease(service)
                batteryService = 0
            }
            lastBattery = .empty
            return .empty
        }

        func prop(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        func int64(_ key: String) -> Int64? { (prop(key) as? NSNumber)?.int64Value }
        func int(_ key: String) -> Int? { (prop(key) as? NSNumber)?.intValue }
        func bool(_ key: String) -> Bool { (prop(key) as? Bool) ?? false }

        // 快变状态字段（每 2 秒读取）
        let isCharging = bool("IsCharging")
        let externalConnected = bool("ExternalConnected")
        let fullyCharged = bool("FullyCharged")

        let powerStateChanged = (lastExternalConnected != externalConnected) || (lastIsCharging != isCharging)
        lastExternalConnected = externalConnected
        lastIsCharging = isCharging

        // 慢变元数据（每 30 秒或供电状态切换/展开菜单时读取）
        let shouldRefreshMeta = forceSlow
            || powerStateChanged
            || lastBatteryMetaUptime == nil
            || (now - (lastBatteryMetaUptime ?? 0)) >= 30.0
        if shouldRefreshMeta {
            cachedMaxCapacity = max(1, int("MaxCapacity") ?? 100)
            let rawMinutes: Int
            if isCharging {
                rawMinutes = int("AvgTimeToFull") ?? 0
            } else {
                let emptyMin = int("AvgTimeToEmpty") ?? 0
                rawMinutes = (emptyMin > 0 && emptyMin < 65535) ? emptyMin : (int("TimeRemaining") ?? 0)
            }
            cachedTimeMinutes = (rawMinutes > 0 && rawMinutes < 65535) ? rawMinutes : nil
            cachedCycleCount = int("CycleCount") ?? 0
            cachedAdapterWatts = externalConnected
                ? (((prop("AdapterDetails") as? [String: Any])?["Watts"] as? NSNumber)?.intValue ?? 0)
                : 0
            let batteryData = prop("BatteryData") as? [String: Any]
            let designCap = int("DesignCapacity")
                ?? (batteryData?["DesignCapacity"] as? NSNumber)?.intValue
                ?? 0
            let nominalOrMax = int("NominalChargeCapacity")
                ?? (batteryData?["NominalChargeCapacity"] as? NSNumber)?.intValue
                ?? int("AppleRawMaxCapacity")
                ?? (batteryData?["AppleRawMaxCapacity"] as? NSNumber)?.intValue
                ?? (batteryData?["FullChargeCapacity"] as? NSNumber)?.intValue
                ?? 0
            cachedHealthPercent = Self.computeBatteryHealthPercent(
                nominalOrMaxMAh: nominalOrMax,
                designMAh: designCap
            )
            lastBatteryMetaUptime = now
        }

        let percent = Int((Double(min(max(currentCap, 0), cachedMaxCapacity)) / Double(cachedMaxCapacity) * 100).rounded())

        // 优先使用 AppleSMC 秒级实时电压/电流；若不可用则回退到 AppleSmartBattery
        let watts: Double
        if let smcWatts = sensors.smc.readBatteryWatts() {
            watts = smcWatts
        } else {
            let voltageMV = int64("Voltage") ?? 0
            let amperageMA = int64("InstantAmperage") ?? int64("Amperage") ?? 0
            watts = Double(voltageMV) * Double(amperageMA) / 1_000_000.0
        }

        let systemWatts = includeSystemPower ? sensors.smc.readSystemWatts() : nil

        let snapshot = BatterySnapshot(
            isPresent: true,
            watts: watts,
            systemWatts: systemWatts,
            isCharging: isCharging,
            externalConnected: externalConnected,
            fullyCharged: fullyCharged,
            capacityPercent: percent,
            timeRemainingMinutes: cachedTimeMinutes,
            cycleCount: cachedCycleCount,
            adapterWatts: cachedAdapterWatts,
            healthPercent: cachedHealthPercent
        )
        lastBattery = snapshot
        return snapshot
    }

    private func readPhysicalInterfaces(collectNames: Bool, filterIndex: UInt16? = nil) -> [String] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        // 复用上次的缓冲区，通常一次 sysctl 就能得到全部网卡及名称。
        for attempt in 0...1 {
            if iflistBuffer.isEmpty || attempt == 1 {
                var required = 0
                guard sysctl(&mib, 6, nil, &required, nil, 0) == 0, required > 0 else { return [] }
                iflistBuffer = [UInt8](repeating: 0, count: required + 1024)
            }
            var length = iflistBuffer.count
            if sysctl(&mib, 6, &iflistBuffer, &length, nil, 0) == 0 {
                guard length > 0, length <= iflistBuffer.count else { return [] }
                return iflistBuffer.withUnsafeBytes { buffer in
                    Self.collectInterfaces(UnsafeRawBufferPointer(rebasing: buffer[..<length]),
                                           counters: &networkCounters, collectNames: collectNames,
                                           filterIndex: filterIndex)
                }
            }
            if errno != ENOMEM { break }
        }
        return []
    }

    static func collectInterfaces(_ data: UnsafeRawBufferPointer, counters: inout DeviceCounters,
                                  collectNames: Bool, filterIndex: UInt16? = nil) -> [String] {
        var names: [String] = []
        var offset = 0
        let headerSize = MemoryLayout<if_msghdr2>.size
        let nameOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data)!
        let requiredFlags = IFF_UP | IFF_RUNNING

        // 路由消息长度在首两个字节。逐条检查边界，跳过非接口消息。
        while data.count - offset >= 4 {
            let size = Int(data.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
            guard size >= 4, size <= data.count - offset else { break }
            let start = offset
            offset += size
            guard Int32(data[start + 3]) == RTM_IFINFO2, size >= headerSize else { continue }
            let iface = data.loadUnaligned(fromByteOffset: start, as: if_msghdr2.self)
            guard iface.ifm_flags & (requiredFlags | IFF_LOOPBACK) == requiredFlags else { continue }

            let index = iface.ifm_index
            if let filterIndex, index != filterIndex { continue }
            let address = start + headerSize
            // RTA_IFP 是本条消息的首个地址时，直接取 sockaddr_dl 内嵌名称，平时不分配 Swift String。
            if iface.ifm_addrs & (RTA_IFP * 2 - 1) == RTA_IFP,
               offset - address >= MemoryLayout<sockaddr_dl>.size {
                let link = data.loadUnaligned(fromByteOffset: address, as: sockaddr_dl.self)
                let count = Int(link.sdl_nlen)
                guard Int32(link.sdl_family) == AF_LINK, link.sdl_index == index, count > 0,
                      nameOffset + count <= Int(link.sdl_len), Int(link.sdl_len) <= offset - address else { continue }
                let first = address + nameOffset
                let slice = data[first..<(first + count)]
                guard Self.isPhysicalInterfaceName(slice) else { continue }
                counters.record(UInt64(index), input: iface.ifm_data.ifi_ibytes, output: iface.ifm_data.ifi_obytes)
                if collectNames {
                    names.append(String(decoding: slice, as: UTF8.self))
                }
            } else {
                var buffer = [CChar](repeating: 0, count: Int(IFNAMSIZ))
                guard if_indextoname(UInt32(index), &buffer) != nil else { continue }
                let matches = buffer.withUnsafeBytes { raw in
                    Self.isPhysicalInterfaceName(raw)
                }
                guard matches else { continue }
                counters.record(UInt64(index), input: iface.ifm_data.ifi_ibytes, output: iface.ifm_data.ifi_obytes)
                if collectNames {
                    names.append(buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) })
                }
            }
        }
        if collectNames { names.sort() }
        return names
    }

    private static func isPhysicalInterfaceName(_ bytes: UnsafeRawBufferPointer.SubSequence) -> Bool {
        let count = bytes.count
        if count >= 2 {
            let b0 = bytes[bytes.startIndex]
            let b1 = bytes[bytes.startIndex + 1]
            if b0 == 101 && b1 == 110 { return true } // "en"
        }
        if count >= 6 {
            let s = bytes.startIndex
            return bytes[s] == 112 && bytes[s + 1] == 100 && bytes[s + 2] == 112
                && bytes[s + 3] == 95 && bytes[s + 4] == 105 && bytes[s + 5] == 112 // "pdp_ip"
        }
        return false
    }

    private static func isPhysicalInterfaceName(_ bytes: UnsafeRawBufferPointer) -> Bool {
        isPhysicalInterfaceName(bytes[bytes.startIndex..<bytes.endIndex])
    }
}
