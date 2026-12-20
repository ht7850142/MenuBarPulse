import Foundation

/// 固定容量环形缓冲区（用于存储最近 60 秒的指标历史曲线，总占用 < 4 KB）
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
        return Array(storage[head...]) + Array(storage[..<head])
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

/// 最近 60 秒的系统指标曲线缓存
struct MetricsHistory: Sendable {
    var cpu = RingBuffer<Double>(capacity: 60)
    var gpu = RingBuffer<Double>(capacity: 60)
    var memory = RingBuffer<Double>(capacity: 60)
    var netDown = RingBuffer<Double>(capacity: 60)
    var netUp = RingBuffer<Double>(capacity: 60)

    private var lastRecordedUptime: TimeInterval?

    mutating func record(_ snapshot: MetricsSnapshot, mask: SampleMask, at uptime: TimeInterval) {
        if let last = lastRecordedUptime, (uptime - last) < 0.75 {
            return
        }
        if mask.includeCPU {
            cpu.append(min(max(snapshot.cpu.totalRatio, 0), 1))
        }
        if mask.includeGPU && snapshot.gpu.isAvailable {
            gpu.append(min(max(snapshot.gpu.utilizationRatio, 0), 1))
        }
        if mask.includeMemory {
            memory.append(min(max(snapshot.memory.usedRatio, 0), 1))
        }
        if mask.includeNetwork {
            netDown.append(max(0, snapshot.network.downloadBytesPerSec))
            netUp.append(max(0, snapshot.network.uploadBytesPerSec))
        }
        lastRecordedUptime = uptime
    }

    mutating func clear() {
        cpu.clear()
        gpu.clear()
        memory.clear()
        netDown.clear()
        netUp.clear()
        lastRecordedUptime = nil
    }
}
