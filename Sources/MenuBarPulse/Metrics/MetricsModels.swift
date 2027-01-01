import Foundation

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
    var includePopoverDetails = false
    var networkScope: NetworkScope = .primary
    var acPowerDisplay: ACPowerDisplay = .systemWatts

    static func menu(networkScope: NetworkScope = .primary, acPowerDisplay: ACPowerDisplay = .systemWatts) -> SampleMask {
        var value = all(networkScope: networkScope, acPowerDisplay: acPowerDisplay)
        value.forceSlowSensors = false
        return value
    }

    static func all(networkScope: NetworkScope = .primary, acPowerDisplay: ACPowerDisplay = .systemWatts) -> SampleMask {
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
            includePopoverDetails: true,
            networkScope: networkScope,
            acPowerDisplay: acPowerDisplay
        )
    }

    static let menu: SampleMask = menu()
    static let all: SampleMask = all()
}

/// CPU 占用、核心温度与系统负载快照
struct CPUSnapshot: Sendable {
    let totalRatio: Double
    let userRatio: Double
    let systemRatio: Double
    let temperatureCelsius: Double?
    let peakTemperatureCelsius: Double?
    let sensorCount: Int
    let perCoreRatios: [Double]
    let eCoreTempCelsius: Double?
    let pCoreTempCelsius: Double?
    let loadAverage1m: Double?
    let loadAverage5m: Double?
    let loadAverage15m: Double?
    let thermalState: Int
    let fanRPM: Int?

    init(
        totalRatio: Double,
        userRatio: Double,
        systemRatio: Double,
        temperatureCelsius: Double?,
        peakTemperatureCelsius: Double?,
        sensorCount: Int,
        perCoreRatios: [Double] = [],
        eCoreTempCelsius: Double? = nil,
        pCoreTempCelsius: Double? = nil,
        loadAverage1m: Double? = nil,
        loadAverage5m: Double? = nil,
        loadAverage15m: Double? = nil,
        thermalState: Int = 0,
        fanRPM: Int? = nil
    ) {
        self.totalRatio = totalRatio
        self.userRatio = userRatio
        self.systemRatio = systemRatio
        self.temperatureCelsius = temperatureCelsius
        self.peakTemperatureCelsius = peakTemperatureCelsius
        self.sensorCount = sensorCount
        self.perCoreRatios = perCoreRatios
        self.eCoreTempCelsius = eCoreTempCelsius
        self.pCoreTempCelsius = pCoreTempCelsius
        self.loadAverage1m = loadAverage1m
        self.loadAverage5m = loadAverage5m
        self.loadAverage15m = loadAverage15m
        self.thermalState = thermalState
        self.fanRPM = fanRPM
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
    let allocatedMemoryBytes: UInt64?

    init(
        isAvailable: Bool,
        utilizationRatio: Double,
        rendererRatio: Double,
        tilerRatio: Double,
        inUseMemoryBytes: UInt64?,
        modelName: String?,
        temperatureCelsius: Double? = nil,
        allocatedMemoryBytes: UInt64? = nil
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
        self.allocatedMemoryBytes = allocatedMemoryBytes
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
        temperatureCelsius: nil,
        allocatedMemoryBytes: nil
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

/// 磁盘读写速率、累计吞吐与根卷空间快照
struct DiskIOSnapshot: Sendable {
    let readBytesPerSec: Double
    let writeBytesPerSec: Double
    let sessionReadBytes: UInt64
    let sessionWriteBytes: UInt64
    let temperatureCelsius: Double?
    let totalCapacityBytes: UInt64?
    let availableCapacityBytes: UInt64?

    init(
        readBytesPerSec: Double,
        writeBytesPerSec: Double,
        sessionReadBytes: UInt64,
        sessionWriteBytes: UInt64,
        temperatureCelsius: Double? = nil,
        totalCapacityBytes: UInt64? = nil,
        availableCapacityBytes: UInt64? = nil
    ) {
        self.readBytesPerSec = readBytesPerSec
        self.writeBytesPerSec = writeBytesPerSec
        self.sessionReadBytes = sessionReadBytes
        self.sessionWriteBytes = sessionWriteBytes
        self.temperatureCelsius = temperatureCelsius
        self.totalCapacityBytes = totalCapacityBytes
        self.availableCapacityBytes = availableCapacityBytes
    }

    static let empty = DiskIOSnapshot(
        readBytesPerSec: 0,
        writeBytesPerSec: 0,
        sessionReadBytes: 0,
        sessionWriteBytes: 0,
        temperatureCelsius: nil,
        totalCapacityBytes: nil,
        availableCapacityBytes: nil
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
    let dcInWatts: Double?
    let nominalCapacityMAh: Int?
    let designCapacityMAh: Int?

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
        temperatureCelsius: Double? = nil,
        dcInWatts: Double? = nil,
        nominalCapacityMAh: Int? = nil,
        designCapacityMAh: Int? = nil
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
        self.dcInWatts = dcInWatts
        self.nominalCapacityMAh = nominalCapacityMAh
        self.designCapacityMAh = designCapacityMAh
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
        temperatureCelsius: nil,
        dcInWatts: nil,
        nominalCapacityMAh: nil,
        designCapacityMAh: nil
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
