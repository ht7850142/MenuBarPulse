import Darwin
import Foundation
import IOKit
import SystemConfiguration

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
    private var lastThermal: (avg: Double, peak: Double, count: Int, eCoreAvg: Double?, pCoreAvg: Double?)?
    private var lastThermalUptime: TimeInterval?
    private var lastGPUThermal: Double?
    private var lastGPUThermalUptime: TimeInterval?
    private var lastSSDThermal: Double?
    private var lastSSDThermalUptime: TimeInterval?
    private var lastBatteryThermal: Double?
    private var lastBatteryThermalUptime: TimeInterval?
    private var lastDiskStorage: (total: UInt64, available: UInt64)?
    private var lastDiskStorageUptime: TimeInterval?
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
    private var cachedNominalCapacityMAh: Int?
    private var cachedDesignCapacityMAh: Int?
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

    /// 识别 AppleSMC 核心温度键（Te* 能效核 / Tp*, Tc* 性能核 / Tg* GPU），过滤 PMIC 与外围传感器。
    static func classifySMCTempKey(_ name: String) -> SMCTempCategory? {
        let utf8 = Array(name.utf8)
        guard utf8.count == 4, utf8[0] == 0x54, (0x30...0x39).contains(utf8[2]) else { return nil }
        switch utf8[1] {
        case 0x65: return .cpuECore // 'e'
        case 0x70, 0x63: return .cpuPCore // 'p', 'c'
        case 0x67: return .gpu // 'g'
        default: return nil
        }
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
            lastSSDThermal = sensors.smc.readSSDTemperature() ?? sensors.thermal.readSSDTemperature()
            lastSSDThermalUptime = now
        }
        return lastSSDThermal
    }

    private func sampleBatteryTemperature(forceSlow: Bool, now: TimeInterval) -> Double? {
        if forceSlow || lastBatteryThermalUptime == nil || (now - (lastBatteryThermalUptime ?? 0)) >= 4.0 {
            lastBatteryThermal = sensors.smc.readBatteryTemperature() ?? sensors.thermal.readBatteryTemperature()
            lastBatteryThermalUptime = now
        }
        return lastBatteryThermal
    }

    private func sampleDiskStorage(forceSlow: Bool, now: TimeInterval) -> (total: UInt64, available: UInt64)? {
        if forceSlow || lastDiskStorageUptime == nil || (now - (lastDiskStorageUptime ?? 0)) >= 30.0 {
            let rootURL = URL(fileURLWithPath: "/")
            if let values = try? rootURL.resourceValues(forKeys: [
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey
            ]), let total = values.volumeTotalCapacity, total > 0 {
                let avail: Int64?
                if let important = values.volumeAvailableCapacityForImportantUsage, important >= 0 {
                    avail = important
                } else if let standard = values.volumeAvailableCapacity, standard >= 0 {
                    avail = Int64(standard)
                } else {
                    avail = nil
                }
                if let avail {
                    lastDiskStorage = (total: UInt64(total), available: UInt64(avail))
                }
            }
            lastDiskStorageUptime = now
        }
        return lastDiskStorage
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
            cachedNominalCapacityMAh = nominalOrMax > 0 ? nominalOrMax : nil
            cachedDesignCapacityMAh = designCap > 0 ? designCap : nil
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
        let dcInWatts = (includeSystemPower && externalConnected) ? sensors.smc.readDCInWatts() : nil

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
            healthPercent: cachedHealthPercent,
            dcInWatts: dcInWatts,
            nominalCapacityMAh: cachedNominalCapacityMAh,
            designCapacityMAh: cachedDesignCapacityMAh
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
