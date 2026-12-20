import Foundation

/// 网卡和磁盘各持有一份，设备 ID 跨两次有效采样匹配后才计入增量。
struct DeviceCounters {
    private typealias Counters = (input: UInt64?, output: UInt64?)
    private var previous: [UInt64: Counters] = [:]
    private var current: [UInt64: Counters] = [:]
    private var lastTime: TimeInterval?
    private(set) var totalIn: UInt64 = 0
    private(set) var totalOut: UInt64 = 0

    mutating func record(_ id: UInt64, input: UInt64, output: UInt64) {
        // 正常的零起点仍然计数。已增长的计数器突然归零时，等非零读数恢复再定基线。
        if let old = previous[id] {
            current[id] = (input == 0 && old.input != 0 ? nil : input,
                           output == 0 && old.output != 0 ? nil : output)
        } else {
            current[id] = (input, output)
        }
    }

    mutating func finish(at time: TimeInterval) -> (input: Double, output: Double) {
        var deltaIn: UInt64 = 0
        var deltaOut: UInt64 = 0
        for (id, latest) in current {
            guard let old = previous[id] else { continue }
            if let n = latest.input, let p = old.input, n >= p { deltaIn &+= n - p }
            if let n = latest.output, let p = old.output, n >= p { deltaOut &+= n - p }
        }
        // 交换并复用两份缓冲。已拔出或读取失败的设备自然失效，累计量保留。
        swap(&previous, &current)
        current.removeAll(keepingCapacity: true)
        let elapsed = time - (lastTime ?? time)
        lastTime = time
        totalIn &+= deltaIn
        totalOut &+= deltaOut
        guard elapsed >= 0.1 else { return (0, 0) }
        return (Double(deltaIn) / elapsed, Double(deltaOut) / elapsed)
    }

    mutating func resetBaseline() {
        guard lastTime != nil else { return }
        previous.removeAll(keepingCapacity: true)
        current.removeAll(keepingCapacity: true)
        lastTime = nil
    }
}
