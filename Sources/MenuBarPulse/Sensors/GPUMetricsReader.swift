import Foundation
import IOKit

/// 通过 IOAccelerator 零权限读取 Apple Silicon GPU 利用率与显存占用
final class GPUMetricsReader {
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
        let allocMem = (stats["Alloc system memory"] as? NSNumber)?.uint64Value

        return GPUSnapshot(
            isAvailable: true,
            utilizationRatio: devPct / 100,
            rendererRatio: rendererPct / 100,
            tilerRatio: tilerPct / 100,
            inUseMemoryBytes: inUse,
            modelName: modelName,
            allocatedMemoryBytes: allocMem
        )
    }
}
