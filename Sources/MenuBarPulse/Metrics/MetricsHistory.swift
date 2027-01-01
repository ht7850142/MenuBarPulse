import Foundation

/// 固定容量环形缓冲区，按采样顺序读取。
struct RingBuffer<Element: Sendable>: Sendable {
    let capacity: Int
    private var storage: [Element] = []
    private var head: Int = 0

    init(capacity: Int = 60) {
        self.capacity = max(1, capacity)
        self.storage.reserveCapacity(self.capacity)
    }

    var count: Int {
        storage.count
    }

    var isEmpty: Bool {
        storage.isEmpty
    }

    var latest: Element? {
        guard !storage.isEmpty else { return nil }
        if storage.count < capacity {
            return storage.last
        }
        let idx = (head + capacity - 1) % capacity
        return storage[idx]
    }

    var orderedValues: [Element] {
        guard storage.count == capacity, head > 0 else {
            return storage
        }
        var ordered: [Element] = []
        ordered.reserveCapacity(storage.count)
        ordered.append(contentsOf: storage[head...])
        ordered.append(contentsOf: storage[..<head])
        return ordered
    }

    mutating func append(_ value: Element) {
        if storage.count < capacity {
            storage.append(value)
        } else {
            storage[head] = value
            head = (head + 1) % capacity
        }
    }

    mutating func clear() {
        storage.removeAll(keepingCapacity: true)
        head = 0
    }
}

struct MetricPoint: Sendable {
    let value: Double
    let uptime: TimeInterval

    func secondsAgo(at now: TimeInterval) -> Int {
        Int(max(0, now - uptime).rounded())
    }
}

/// 每条曲线各保留 60 个有效样本。刷新间隔、屏幕状态和可见模块都可能中途改变。
struct MetricsHistory: Sendable {
    static let capacity = 60
    private(set) var cpu = RingBuffer<MetricPoint>(capacity: capacity)
    private(set) var gpu = RingBuffer<MetricPoint>(capacity: capacity)
    private(set) var memory = RingBuffer<MetricPoint>(capacity: capacity)
    private(set) var memoryPressure = RingBuffer<MetricPoint>(capacity: capacity)
    private(set) var netDown = RingBuffer<MetricPoint>(capacity: capacity)
    private(set) var netUp = RingBuffer<MetricPoint>(capacity: capacity)

    private var lastRecordedUptime: TimeInterval?

    mutating func record(_ snapshot: MetricsSnapshot, mask: SampleMask, at uptime: TimeInterval) {
        if let last = lastRecordedUptime, (uptime - last) < 0.75 {
            return
        }
        if mask.includeCPU {
            cpu.append(MetricPoint(value: min(max(snapshot.cpu.totalRatio, 0), 1), uptime: uptime))
        }
        if mask.includeGPU && snapshot.gpu.isAvailable {
            gpu.append(MetricPoint(value: snapshot.gpu.utilizationRatio, uptime: uptime))
        }
        if mask.includeMemory {
            memory.append(MetricPoint(value: min(max(snapshot.memory.usedRatio, 0), 1), uptime: uptime))
            if let p = snapshot.memory.pressurePercent {
                memoryPressure.append(MetricPoint(value: Double(p) / 100.0, uptime: uptime))
            }
        }
        if mask.includeNetwork {
            netDown.append(MetricPoint(value: max(0, snapshot.network.downloadBytesPerSec), uptime: uptime))
            netUp.append(MetricPoint(value: max(0, snapshot.network.uploadBytesPerSec), uptime: uptime))
        }
        lastRecordedUptime = uptime
    }

    mutating func clear() {
        cpu.clear()
        gpu.clear()
        memory.clear()
        memoryPressure.clear()
        netDown.clear()
        netUp.clear()
        lastRecordedUptime = nil
    }
}
