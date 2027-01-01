import Darwin
import Foundation
import IOKit

/// IOHID 温度传感器回退读取器（仅在 AppleSMC 未提供对应传感器时懒加载）
/// 排除 PMU2 电源管理芯片温度，避免在 Apple Silicon 上把 PMIC 读数混入核心温度。
final class ThermalSensorReader {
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
                if name.contains("tdie") && !name.contains("pmu2") {
                    preferred.append(svc)
                } else if (name.contains("cpu") || name.contains("soc")) && !name.contains("pmu2") {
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
            self.dieServices = SystemMetricsSampler.selectEvenlySpaced(chosen, limit: 6)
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
