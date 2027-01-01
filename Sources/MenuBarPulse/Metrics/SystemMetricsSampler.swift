import Darwin
import Foundation
import IOKit
import SystemConfiguration

/// 底层系统指标采集器，仅在专用后台串行队列调用。
/// 网络与硬件/存储/电池扩展分别位于 NetworkMetricsSampler.swift 与 HardwareMetricsSampler.swift。
final class SystemMetricsSampler {
    enum SMCTempCategory: Equatable, Sendable {
        case cpuECore
        case cpuPCore
        case gpu
    }

    private struct CPUTicks {
        var user: UInt64
        var system: UInt64
        var idle: UInt64
        var nice: UInt64
    }

    final class SensorReaders {
        lazy var thermal = ThermalSensorReader()
        lazy var smc = SMCPowerReader()
        lazy var gpu = GPUMetricsReader()
    }

    var sensors = SensorReaders()
    var dynamicStore: SCDynamicStore?
    private let hostPort: mach_port_t = mach_host_self()
    private let pageSizeBytes: UInt64
    private let totalPhysicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory

    private var prevCPUTicks: CPUTicks?
    private var prevPerCoreTicks: [CPUTicks] = []
    private var lastThermal: (avg: Double, peak: Double, count: Int, eCoreAvg: Double?, pCoreAvg: Double?)?
    private var lastThermalUptime: TimeInterval?
    var lastGPUThermal: Double?
    var lastGPUThermalUptime: TimeInterval?
    var lastSSDThermal: Double?
    var lastSSDThermalUptime: TimeInterval?
    var lastBatteryThermal: Double?
    var lastBatteryThermalUptime: TimeInterval?
    var lastDiskStorage: (total: UInt64, available: UInt64)?
    var lastDiskStorageUptime: TimeInterval?
    private var lastPressureLevel: Int = 0
    private var lastPressurePercent: Int?
    private var lastPressureUptime: TimeInterval?

    var networkCounters = DeviceCounters()
    var diskCounters = DeviceCounters()
    var cachedPrimaryInterface: String?
    var cachedPrimaryIfIndex: UInt16?
    var lastPrimaryRouteUptime: TimeInterval?
    var lastNetworkScope: NetworkScope?

    var lastBattery: BatterySnapshot?
    var batteryPolling = BatteryPolling()
    var lastBatteryMetaUptime: TimeInterval?
    var cachedMaxCapacity: Int = 100
    var cachedTimeMinutes: Int?
    var cachedCycleCount: Int = 0
    var cachedAdapterWatts: Int = 0
    var cachedHealthPercent: Int?
    var cachedNominalCapacityMAh: Int?
    var cachedDesignCapacityMAh: Int?
    var lastExternalConnected: Bool?
    var lastIsCharging: Bool?
    var batteryService: io_service_t = 0
    var diskDriverServices: [io_service_t] = []
    var lastDiskDriversUptime: TimeInterval?
    var iflistBuffer: [UInt8] = []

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
        releaseDiskDriverServices()
        mach_port_deallocate(mach_task_self_, hostPort)
    }

    /// 无堆分配地按 4 字节 SMC 键码分类核心温度传感器（Te* 能效核 / Tp*, Tc* 性能核 / Tg* GPU）。
    static func classifySMCTempKeyCode(_ code: UInt32) -> SMCTempCategory? {
        let b0 = (code >> 24) & 0xFF
        let b1 = (code >> 16) & 0xFF
        let b2 = (code >> 8) & 0xFF
        guard b0 == 0x54, (0x30...0x39).contains(b2) else { return nil }
        switch b1 {
        case 0x65: return .cpuECore // 'e'
        case 0x70, 0x63: return .cpuPCore // 'p', 'c'
        case 0x67: return .gpu // 'g'
        default: return nil
        }
    }

    static func classifySMCTempKey(_ name: String) -> SMCTempCategory? {
        guard name.utf8.count == 4 else { return nil }
        let code = name.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        return classifySMCTempKeyCode(code)
    }

    static func selectEvenlySpaced<T>(_ items: [T], limit: Int) -> [T] {
        guard limit > 0 else { return [] }
        guard items.count > limit else { return items }
        let step = Double(items.count) / Double(limit)
        return (0 ..< limit).map { items[Int(Double($0) * step)] }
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
            releaseDiskDriverServices()
            lastBattery = nil
        }
        prevCPUTicks = nil
        prevPerCoreTicks.removeAll(keepingCapacity: true)
        lastThermalUptime = nil
        lastGPUThermalUptime = nil
        lastSSDThermalUptime = nil
        lastBatteryThermalUptime = nil
        lastDiskStorageUptime = nil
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
            if mask.includeCPU || mask.includeCPUTemp || mask.includePopoverDetails {
                cpu = sampleCPU(
                    includeLoad: mask.includeCPU,
                    includeTemp: mask.includeCPUTemp,
                    includeDetails: mask.includePopoverDetails,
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
                    temperatureCelsius: gpuTemp,
                    allocatedMemoryBytes: raw.allocatedMemoryBytes
                )
            } else if gpuTemp != nil {
                gpu = GPUSnapshot(
                    isAvailable: false,
                    utilizationRatio: 0,
                    rendererRatio: 0,
                    tilerRatio: 0,
                    inUseMemoryBytes: nil,
                    modelName: nil,
                    temperatureCelsius: gpuTemp,
                    allocatedMemoryBytes: nil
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
            let diskStorage = mask.includePopoverDetails ? sampleDiskStorage(forceSlow: mask.forceSlowSensors, now: now) : nil
            let disk: DiskIOSnapshot
            if mask.includeDiskIO {
                let raw = sampleDiskIO(now: now)
                disk = DiskIOSnapshot(
                    readBytesPerSec: raw.readBytesPerSec,
                    writeBytesPerSec: raw.writeBytesPerSec,
                    sessionReadBytes: raw.sessionReadBytes,
                    sessionWriteBytes: raw.sessionWriteBytes,
                    temperatureCelsius: ssdTemp,
                    totalCapacityBytes: diskStorage?.total,
                    availableCapacityBytes: diskStorage?.available
                )
            } else {
                diskCounters.resetBaseline()
                disk = DiskIOSnapshot(
                    readBytesPerSec: 0,
                    writeBytesPerSec: 0,
                    sessionReadBytes: 0,
                    sessionWriteBytes: 0,
                    temperatureCelsius: ssdTemp,
                    totalCapacityBytes: diskStorage?.total,
                    availableCapacityBytes: diskStorage?.available
                )
            }

            let batTemp = mask.includeBatteryTemp ? sampleBatteryTemperature(forceSlow: mask.forceSlowSensors, now: now) : nil
            var battery: BatterySnapshot
            if mask.includeBattery {
                let raw = sampleBattery(
                    forceSlow: mask.forceSlowSensors,
                    includeSystemPower: mask.includeSystemPower,
                    acPowerDisplay: mask.acPowerDisplay,
                    now: now
                )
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
                    temperatureCelsius: batTemp ?? raw.temperatureCelsius,
                    dcInWatts: raw.dcInWatts,
                    nominalCapacityMAh: raw.nominalCapacityMAh,
                    designCapacityMAh: raw.designCapacityMAh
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
                        temperatureCelsius: batTemp,
                        dcInWatts: cached.dcInWatts,
                        nominalCapacityMAh: cached.nominalCapacityMAh,
                        designCapacityMAh: cached.designCapacityMAh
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

            // 台式 Mac 无内置电池时仍可在展开概览时读取整机功耗 PSTR
            if !battery.isPresent && battery.systemWatts == nil && mask.includeSystemPower {
                if let sysW = sensors.smc.readSystemWatts() {
                    battery = BatterySnapshot(
                        isPresent: false,
                        watts: 0,
                        systemWatts: sysW,
                        isCharging: false,
                        externalConnected: false,
                        fullyCharged: false,
                        capacityPercent: 0,
                        timeRemainingMinutes: nil,
                        cycleCount: 0,
                        adapterWatts: 0,
                        healthPercent: nil,
                        temperatureCelsius: battery.temperatureCelsius
                    )
                }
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

    func sampleCPU(
        includeLoad: Bool,
        includeTemp: Bool,
        includeDetails: Bool = false,
        forceSlow: Bool,
        now: TimeInterval
    ) -> CPUSnapshot {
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

                let stride = Int(CPU_STATE_MAX)
                let parsedCores = min(Int(numCPUs), Int(numCpuInfo) / stride)
                let canDiffCores = prevPerCoreTicks.count == parsedCores
                if !canDiffCores {
                    prevPerCoreTicks = Array(repeating: CPUTicks(user: 0, system: 0, idle: 0, nice: 0), count: parsedCores)
                }
                if canDiffCores && includeDetails {
                    perCoreRatios.reserveCapacity(parsedCores)
                }

                for cpu in 0 ..< parsedCores {
                    let base = cpu * stride
                    let u = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
                    let s = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
                    let id = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
                    let n = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))

                    sumUser &+= u
                    sumSystem &+= s
                    sumIdle &+= id
                    sumNice &+= n

                    let coreCurr = CPUTicks(user: u, system: s, idle: id, nice: n)
                    if canDiffCores && includeDetails {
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
                    prevPerCoreTicks[cpu] = coreCurr
                }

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

        let thermal: (avg: Double, peak: Double, count: Int, eCoreAvg: Double?, pCoreAvg: Double?)?
        if includeTemp {
            let shouldRefreshThermal = forceSlow
                || lastThermalUptime == nil
                || (now - (lastThermalUptime ?? 0)) >= 4.0
            if shouldRefreshThermal {
                if let smcTemp = sensors.smc.readCPUTemperature() {
                    lastThermal = smcTemp
                } else {
                    lastThermal = sensors.thermal.readTemperature().map { ($0.avg, $0.peak, $0.count, nil, nil) }
                }
                lastThermalUptime = now
            }
            thermal = lastThermal
        } else {
            thermal = nil
        }

        var load1: Double?
        var load5: Double?
        var load15: Double?
        var thermalState = 0
        var fanRPM: Int?
        if includeDetails {
            var loads = [Double](repeating: 0, count: 3)
            if getloadavg(&loads, 3) == 3 {
                load1 = loads[0]
                load5 = loads[1]
                load15 = loads[2]
            }
            thermalState = ProcessInfo.processInfo.thermalState.rawValue
            fanRPM = sensors.smc.readFanRPM()
        }

        return CPUSnapshot(
            totalRatio: totalRatio,
            userRatio: userRatio,
            systemRatio: systemRatio,
            temperatureCelsius: thermal?.avg,
            peakTemperatureCelsius: thermal?.peak,
            sensorCount: thermal?.count ?? 0,
            perCoreRatios: perCoreRatios,
            eCoreTempCelsius: thermal?.eCoreAvg,
            pCoreTempCelsius: thermal?.pCoreAvg,
            loadAverage1m: load1,
            loadAverage5m: load5,
            loadAverage15m: load15,
            thermalState: thermalState,
            fanRPM: fanRPM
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
}
