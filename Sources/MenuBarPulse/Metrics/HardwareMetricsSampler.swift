import Foundation
import IOKit

/// 系统功耗可能不受机型支持。记住上次是否请求过，避免因读数为空而每秒重试。
struct BatteryPolling {
    private var lastRead: TimeInterval?
    private var requestedSystemPower = false
    private var lastACPowerDisplay: ACPowerDisplay = .systemWatts

    mutating func begin(
        at now: TimeInterval,
        force: Bool,
        includeSystemPower: Bool,
        unavailable: Bool,
        acPowerDisplay: ACPowerDisplay = .systemWatts
    ) -> Bool {
        if let lastRead {
            let elapsed = now - lastRead
            if unavailable {
                // 服务暂时离线或台式机没有电池。唤醒时 resetBaselines 会重置等待时间。
                if elapsed < 30 { return false }
            } else if !force && elapsed < 2
                        && !(includeSystemPower && !requestedSystemPower)
                        && acPowerDisplay == lastACPowerDisplay {
                return false
            }
        }
        lastRead = now
        requestedSystemPower = includeSystemPower
        lastACPowerDisplay = acPowerDisplay
        return true
    }
}

/// GPU/SSD/电池温度、磁盘读写与容量、电池状态与功率采样扩展
extension SystemMetricsSampler {
    func sampleGPUTemperature(forceSlow: Bool, now: TimeInterval) -> Double? {
        if forceSlow || lastGPUThermalUptime == nil || (now - (lastGPUThermalUptime ?? 0)) >= 4.0 {
            lastGPUThermal = sensors.smc.readGPUTemperature() ?? sensors.thermal.readGPUTemperature()
            lastGPUThermalUptime = now
        }
        return lastGPUThermal
    }

    func sampleSSDTemperature(forceSlow: Bool, now: TimeInterval) -> Double? {
        if forceSlow || lastSSDThermalUptime == nil || (now - (lastSSDThermalUptime ?? 0)) >= 4.0 {
            lastSSDThermal = sensors.smc.readSSDTemperature() ?? sensors.thermal.readSSDTemperature()
            lastSSDThermalUptime = now
        }
        return lastSSDThermal
    }

    func sampleBatteryTemperature(forceSlow: Bool, now: TimeInterval) -> Double? {
        if forceSlow || lastBatteryThermalUptime == nil || (now - (lastBatteryThermalUptime ?? 0)) >= 4.0 {
            lastBatteryThermal = sensors.smc.readBatteryTemperature() ?? sensors.thermal.readBatteryTemperature()
            lastBatteryThermalUptime = now
        }
        return lastBatteryThermal
    }

    func sampleDiskStorage(forceSlow: Bool, now: TimeInterval) -> (total: UInt64, available: UInt64)? {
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

    func releaseDiskDriverServices() {
        for service in diskDriverServices where service != 0 {
            IOObjectRelease(service)
        }
        diskDriverServices.removeAll(keepingCapacity: true)
        lastDiskDriversUptime = nil
    }

    private func refreshDiskDriverServices(now: TimeInterval) {
        releaseDiskDriverServices()
        var iterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS {
            defer { IOObjectRelease(iterator) }
            while case let service = IOIteratorNext(iterator), service != 0 {
                diskDriverServices.append(service)
            }
        }
        lastDiskDriversUptime = now
    }

    func sampleDiskIO(now: TimeInterval) -> DiskIOSnapshot {
        var didRefresh = false
        if diskDriverServices.isEmpty || lastDiskDriversUptime == nil || (now - (lastDiskDriversUptime ?? 0)) >= 30.0 {
            refreshDiskDriverServices(now: now)
            didRefresh = true
        }

        func readStats(from services: [io_service_t]) -> Bool {
            var allValid = true
            for service in services {
                var id: UInt64 = 0
                guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS,
                      let stats = IORegistryEntryCreateCFProperty(
                        service, "Statistics" as CFString, kCFAllocatorDefault, 0
                      )?.takeRetainedValue() as? [String: Any] else {
                    allValid = false
                    continue
                }
                guard let read = stats["Bytes (Read)"] as? NSNumber,
                      let write = stats["Bytes (Write)"] as? NSNumber else { continue }
                diskCounters.record(id, input: read.uint64Value, output: write.uint64Value)
            }
            return allValid
        }

        if !readStats(from: diskDriverServices) && !didRefresh {
            refreshDiskDriverServices(now: now)
            _ = readStats(from: diskDriverServices)
        }

        let rates = diskCounters.finish(at: now)
        return DiskIOSnapshot(
            readBytesPerSec: rates.input,
            writeBytesPerSec: rates.output,
            sessionReadBytes: diskCounters.totalIn,
            sessionWriteBytes: diskCounters.totalOut
        )
    }

    func sampleBattery(
        forceSlow: Bool,
        includeSystemPower: Bool,
        acPowerDisplay: ACPowerDisplay = .systemWatts,
        now: TimeInterval
    ) -> BatterySnapshot {
        guard batteryPolling.begin(at: now, force: forceSlow, includeSystemPower: includeSystemPower,
                                   unavailable: lastBattery?.isPresent == false,
                                   acPowerDisplay: acPowerDisplay) else { return lastBattery ?? .empty }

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

        let onACIdle = externalConnected && !isCharging && abs(watts) < 0.5
        let systemWatts: Double?
        let dcInWatts: Double?
        if includeSystemPower {
            systemWatts = sensors.smc.readSystemWatts()
            dcInWatts = externalConnected ? sensors.smc.readDCInWatts() : nil
        } else if onACIdle {
            switch acPowerDisplay {
            case .statusText:
                systemWatts = nil
                dcInWatts = nil
            case .systemWatts:
                let sys = sensors.smc.readSystemWatts()
                systemWatts = sys
                dcInWatts = sys == nil ? sensors.smc.readDCInWatts() : nil
            case .dcInWatts:
                let dc = sensors.smc.readDCInWatts()
                dcInWatts = dc
                systemWatts = dc == nil ? sensors.smc.readSystemWatts() : nil
            }
        } else {
            systemWatts = nil
            dcInWatts = nil
        }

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
}
