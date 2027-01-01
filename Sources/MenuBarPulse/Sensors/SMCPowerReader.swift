import Foundation
import IOKit

/// 通过 AppleSMC 单连接零权限读取：
/// - CPU/GPU 核心温度（动态扫描 Te* / Tp* / Tc* / Tg* 并按核簇等间隔抽样）
/// - SSD/电池温度（TH* / TB*）、风扇转速（FNum / F*Ac）
/// - 实时电池功率（B0AV / B0AC）、整机功耗（PSTR）与电源输入功率（PDTR）
final class SMCPowerReader {
    private struct KeyInfo {
        let keyCode: UInt32
        let dataSize: UInt32
        let dataType: UInt32
    }

    private var service: io_service_t = 0
    private var connection: io_connect_t = 0
    private var keyInfos: [String: KeyInfo] = [:]
    private var cpuECoreTempKeys: [String] = []
    private var cpuPCoreTempKeys: [String] = []
    private var gpuTempKeys: [String] = []
    private var ssdTempKeys: [String] = []
    private var batteryTempKeys: [String] = []
    private var fanRPMKeys: [String] = []
    private var lastReconnectUptime: TimeInterval?
    private var inBuf = [UInt8](repeating: 0, count: 80)
    private var outBuf = [UInt8](repeating: 0, count: 80)

    private static let fallbackCPUTempKeys = [
        "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j",
        "Te05", "Te0L", "Te0P", "Te0S", "TC0D", "TC0E", "TC0F", "TC0P", "TC0H", "TC0C"
    ]
    private static let candidateGPUTempKeys = ["Tg0j", "Tg0m", "Tg05", "Tg0D", "Tg0L", "Tg0T", "Tg0f", "Tg0k", "Tg0n", "TG0P"]
    private static let candidateSSDTempKeys = ["TH0x", "TH0T", "TH0a", "TH0b", "TH0c", "TN0D", "TN0H", "TN0P"]
    private static let candidateBatteryTempKeys = ["TB0T", "TB1T", "TB2T"]
    private static let typeFlt: UInt32 = 0x666C_7420 // "flt "
    private static let typeSP78: UInt32 = 0x7370_3738 // "sp78"
    private static let typeFPE2: UInt32 = 0x6670_6532 // "fpe2"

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

        for name in ["B0AV", "B0AC", "PSTR", "PDTR"] {
            if let info = fetchKeyInfo(name) {
                keyInfos[name] = info
            }
        }

        discoverDynamicThermalKeys()

        if cpuECoreTempKeys.isEmpty && cpuPCoreTempKeys.isEmpty {
            cpuPCoreTempKeys = probeTempKeys(Self.fallbackCPUTempKeys, limit: 6, minTemp: 10.0)
        }
        if gpuTempKeys.isEmpty {
            gpuTempKeys = probeTempKeys(Self.candidateGPUTempKeys, limit: 2, minTemp: 5.0)
        }
        ssdTempKeys = probeTempKeys(Self.candidateSSDTempKeys, limit: 2, minTemp: 5.0)
        batteryTempKeys = probeTempKeys(Self.candidateBatteryTempKeys, limit: 2, minTemp: 5.0)
        discoverFanKeys()
    }

    private func discoverDynamicThermalKeys() {
        guard connection != 0, let hashInfo = fetchKeyInfo("#KEY") else { return }
        keyInfos["#KEY"] = hashInfo
        let totalKeys: UInt32? = readValueBytes(keyName: "#KEY") { bytes in
            guard bytes.count >= 4 else { return nil }
            return (UInt32(bytes[0]) << 24)
                | (UInt32(bytes[1]) << 16)
                | (UInt32(bytes[2]) << 8)
                | UInt32(bytes[3])
        }
        keyInfos.removeValue(forKey: "#KEY")
        guard let count = totalKeys, count > 0, count <= 8192 else { return }

        var foundE: [String] = []
        var foundP: [String] = []
        var foundG: [String] = []
        var allMatched: [String] = []

        for i in 0 ..< count {
            inBuf.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
            outBuf.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
            inBuf[42] = 8 // kSMCGetKeyFromIndex
            putUInt32(&inBuf, offset: 44, value: i)
            var outSize = 80
            let kr = IOConnectCallStructMethod(connection, 2, &inBuf, 80, &outBuf, &outSize)
            guard kr == KERN_SUCCESS, outSize >= 48, outBuf[40] == 0 else { continue }

            let code = getUInt32(outBuf, offset: 0)
            guard let category = SystemMetricsSampler.classifySMCTempKeyCode(code) else { continue }
            let bytes: [UInt8] = [
                UInt8((code >> 24) & 0xFF),
                UInt8((code >> 16) & 0xFF),
                UInt8((code >> 8) & 0xFF),
                UInt8(code & 0xFF)
            ]
            guard let name = String(bytes: bytes, encoding: .ascii),
                  let info = fetchKeyInfo(name),
                  (info.dataType == Self.typeFlt && info.dataSize == 4) || (info.dataType == Self.typeSP78 && info.dataSize == 2) else {
                continue
            }

            keyInfos[name] = info
            guard let initial = readTemperatureValue(for: name), initial >= 10.0, initial < 125.0 else {
                keyInfos.removeValue(forKey: name)
                continue
            }

            allMatched.append(name)
            switch category {
            case .cpuECore: foundE.append(name)
            case .cpuPCore: foundP.append(name)
            case .gpu: foundG.append(name)
            }
        }

        cpuECoreTempKeys = SystemMetricsSampler.selectEvenlySpaced(foundE.sorted(), limit: 4)
        cpuPCoreTempKeys = SystemMetricsSampler.selectEvenlySpaced(foundP.sorted(), limit: 6)
        gpuTempKeys = SystemMetricsSampler.selectEvenlySpaced(foundG.sorted(), limit: 6)

        let picked = Set(cpuECoreTempKeys + cpuPCoreTempKeys + gpuTempKeys)
        for name in allMatched where !picked.contains(name) {
            keyInfos.removeValue(forKey: name)
        }
    }

    private func discoverFanKeys() {
        guard let fnumInfo = fetchKeyInfo("FNum"), fnumInfo.dataSize >= 1 else { return }
        keyInfos["FNum"] = fnumInfo
        let fanCount: Int? = readValueBytes(keyName: "FNum") { bytes in
            guard let first = bytes.first else { return nil }
            return Int(first)
        }
        keyInfos.removeValue(forKey: "FNum")
        guard let n = fanCount, (1...4).contains(n) else { return }

        for idx in 0 ..< n {
            let key = "F\(idx)Ac"
            if let info = fetchKeyInfo(key),
               (info.dataType == Self.typeFlt && info.dataSize == 4) || (info.dataType == Self.typeFPE2 && info.dataSize == 2) {
                keyInfos[key] = info
                fanRPMKeys.append(key)
            }
        }
    }

    private func probeTempKeys(_ candidates: [String], limit: Int, minTemp: Double) -> [String] {
        var found: [String] = []
        for name in candidates {
            if let info = fetchKeyInfo(name),
               (info.dataType == Self.typeFlt && info.dataSize == 4) || (info.dataType == Self.typeSP78 && info.dataSize == 2) {
                keyInfos[name] = info
                if let initial = readTemperatureValue(for: name), initial >= minTemp, initial < 125.0 {
                    found.append(name)
                    if found.count >= limit { break }
                } else {
                    keyInfos.removeValue(forKey: name)
                }
            }
        }
        return found
    }

    private func closeConnection() {
        keyInfos.removeAll(keepingCapacity: true)
        cpuECoreTempKeys.removeAll(keepingCapacity: true)
        cpuPCoreTempKeys.removeAll(keepingCapacity: true)
        gpuTempKeys.removeAll(keepingCapacity: true)
        ssdTempKeys.removeAll(keepingCapacity: true)
        batteryTempKeys.removeAll(keepingCapacity: true)
        fanRPMKeys.removeAll(keepingCapacity: true)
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
        readWatts(keyName: "PSTR")
    }

    func readDCInWatts() -> Double? {
        readWatts(keyName: "PDTR")
    }

    private func readWatts(keyName: String) -> Double? {
        readValueBytes(keyName: keyName, parse: { bytes -> Double? in
            guard bytes.count == 4 else { return nil }
            let value = bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) }
            let d = Double(value)
            guard d.isFinite, d >= 0.1, d <= 300.0 else { return nil }
            return d
        })
    }

    func readFanRPM() -> Int? {
        guard !fanRPMKeys.isEmpty else { return nil }
        guard connection != 0 || reconnectIfAllowed() else { return nil }
        var maxRPM: Double?
        for key in fanRPMKeys {
            guard let info = keyInfos[key] else { continue }
            let rpm: Double? = readValueBytes(keyName: key) { bytes in
                if info.dataType == Self.typeFlt && bytes.count == 4 {
                    return Double(bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
                }
                if info.dataType == Self.typeFPE2 && bytes.count == 2 {
                    let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
                    return Double(raw) / 4.0
                }
                return nil
            }
            if let rpm, rpm.isFinite, rpm >= 0, rpm <= 15_000 {
                maxRPM = max(maxRPM ?? rpm, rpm)
            }
        }
        return maxRPM.map { Int($0.rounded()) }
    }

    func readCPUTemperature() -> (avg: Double, peak: Double, count: Int, eCoreAvg: Double?, pCoreAvg: Double?)? {
        guard connection != 0 || reconnectIfAllowed() else { return nil }
        guard !cpuECoreTempKeys.isEmpty || !cpuPCoreTempKeys.isEmpty else { return nil }

        var eSum = 0.0, eCount = 0
        var pSum = 0.0, pCount = 0
        var peak = 0.0

        for key in cpuECoreTempKeys {
            if let value = readTemperatureValue(for: key), value > 10.0, value < 125.0 {
                eSum += value
                eCount += 1
                if value > peak { peak = value }
            }
        }
        for key in cpuPCoreTempKeys {
            if let value = readTemperatureValue(for: key), value > 10.0, value < 125.0 {
                pSum += value
                pCount += 1
                if value > peak { peak = value }
            }
        }

        let totalCount = eCount + pCount
        guard totalCount > 0 else { return nil }
        return (
            avg: (eSum + pSum) / Double(totalCount),
            peak: peak,
            count: totalCount,
            eCoreAvg: eCount > 0 ? eSum / Double(eCount) : nil,
            pCoreAvg: pCount > 0 ? pSum / Double(pCount) : nil
        )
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
            if let value = readTemperatureValue(for: key), value > 5.0, value < 125.0 {
                sum += value
                count += 1
            }
        }
        guard count > 0 else { return nil }
        return sum / Double(count)
    }

    private func readTemperatureValue(for key: String) -> Double? {
        guard let info = keyInfos[key] else { return nil }
        let value: Double? = readValueBytes(keyName: key) { bytes in
            if info.dataType == Self.typeFlt && bytes.count == 4 {
                return Double(bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
            } else if info.dataType == Self.typeSP78 && bytes.count == 2 {
                let raw = Int16(bitPattern: (UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
                return Double(raw) / 256.0
            }
            return nil
        }
        guard let value, value.isFinite else { return nil }
        return value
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
