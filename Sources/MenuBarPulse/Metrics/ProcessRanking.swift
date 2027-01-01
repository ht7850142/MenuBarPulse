import Darwin
import Foundation
import os

extension SystemMetricsSampler {
    private static func readProcessFootprint(pid: pid_t) -> UInt64? {
        var info = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rptr in
                proc_pid_rusage(pid, RUSAGE_INFO_V4, rptr)
            }
        }
        return rc == 0 ? info.ri_phys_footprint : nil
    }

    private static func normalizeProcessName(_ path: String) -> String {
        if let range = path.range(of: ".app/") {
            let appPrefix = path[..<range.lowerBound]
            if let slashIdx = appPrefix.lastIndex(of: "/") {
                let name = String(appPrefix[appPrefix.index(after: slashIdx)...])
                if !name.isEmpty {
                    return name
                }
            }
        }
        return (path as NSString).lastPathComponent
    }
}

/// 排行只在用户查看子菜单时请求。只缓存结果，关闭菜单后没有刷新定时器。
struct RankingCache {
    private var completedAt: TimeInterval?
    private(set) var isLoading = false
    private(set) var latest = TopProcessesSnapshot.empty

    mutating func begin(at now: TimeInterval) -> Bool {
        guard !isLoading else { return false }
        if let completedAt, now - completedAt < (latest.incomplete ? 2.0 : 15.0) { return false }
        isLoading = true
        return true
    }

    mutating func finish(_ result: TopProcessesSnapshot, at now: TimeInterval) {
        latest = result
        completedAt = now
        isLoading = false
    }

    mutating func invalidate() {
        completedAt = nil
    }

    mutating func cancelPending() {
        isLoading = false
    }

    func ageSeconds(at now: TimeInterval) -> Int? {
        completedAt.map { max(0, Int((now - $0).rounded())) }
    }
}

extension SystemMetricsSampler {
    struct ProcessGroup {
        let name: String
        var cpu: Double = 0
        var upperBound: UInt64 = 0
        var pids: [pid_t] = []
        var readable = true
    }

    static func sampleTopProcesses() -> TopProcessesSnapshot {
        let deadline = DispatchTime.now() + .seconds(5)
        guard let output = commandOutput("/bin/ps", ["-axo", "pid=,pcpu=,comm="],
                                         deadline: .now() + .seconds(1)) else {
            return TopProcessesSnapshot(topCPU: [], topMemory: [], incomplete: true)
        }

        var groups: [String: ProcessGroup] = [:]
        output.enumerateLines { line, _ in
            let fields = line.split(maxSplits: 2) { $0 == " " || $0 == "\t" }
            guard fields.count == 3, let pid = pid_t(fields[0]), pid > 0,
                  let cpu = Double(fields[1]), cpu.isFinite else { return }
            let name = normalizeProcessName(String(fields[2]))
            groups[name, default: ProcessGroup(name: name)].cpu += cpu
            if let bytes = readProcessFootprint(pid: pid) {
                groups[name]?.upperBound += bytes
                groups[name]?.pids.append(pid)
            } else {
                // 缺少一个进程时也不能把部分内存当作应用总量。CPU 排行仍可使用。
                groups[name]?.readable = false
            }
        }

        let groupList = Array(groups.values)
        // 上界前三一定会核对。单进程可直接取值，其余候选交给 rank 按需追加。
        let candidates = memoryCandidates(groupList)
        let prewarm = candidates.prefix(3).filter { $0.pids.count > 1 }.map(\.pids)

        enum CachedMeasure: Sendable {
            case bytes(UInt64)
            case failed
        }

        let prewarmed = OSAllocatedUnfairLock<[[pid_t]: CachedMeasure]>(initialState: [:])
        if !prewarm.isEmpty {
            DispatchQueue.concurrentPerform(iterations: prewarm.count) { index in
                let pids = prewarm[index]
                let result: CachedMeasure = measureGroupPids(pids, deadline: deadline).map(CachedMeasure.bytes) ?? .failed
                prewarmed.withLock { $0[pids] = result }
            }
        }

        let cacheSnapshot = prewarmed.withLock { $0 }
        return rank(groupList, sortedCandidates: candidates) { pids in
            switch cacheSnapshot[pids] {
            case let .bytes(value):
                return value
            case .failed:
                return nil
            case nil:
                return measureGroupPids(pids, deadline: deadline)
            }
        }
    }

    private static func measureGroupPids(_ pids: [pid_t], deadline: DispatchTime) -> UInt64? {
        let now = DispatchTime.now()
        guard now < deadline else { return nil }
        if let text = commandOutput("/usr/bin/footprint",
                                    ["--format=bytes", "--noCategories"] + pids.map(String.init),
                                    deadline: min(deadline, now + .seconds(2))),
           let bytes = parseFootprint(text, expected: pids) {
            return bytes
        }

        // 若采样间隙中有短命子进程已退出，仅用仍存活的 PID 重试一次，避免整个应用被丢弃
        let alive = pids.filter { kill($0, 0) == 0 || errno == EPERM }
        guard alive.count < pids.count, !alive.isEmpty, DispatchTime.now() < deadline else {
            return nil
        }
        if alive.count == 1 {
            return readProcessFootprint(pid: alive[0])
        }
        guard let retryText = commandOutput("/usr/bin/footprint",
                                            ["--format=bytes", "--noCategories"] + alive.map(String.init),
                                            deadline: min(deadline, DispatchTime.now() + .seconds(2))) else {
            return nil
        }
        return parseFootprint(retryText, expected: alive)
    }

    private static func memoryCandidates(_ groups: [ProcessGroup]) -> [ProcessGroup] {
        groups.filter { $0.readable && $0.upperBound > 0 && !$0.pids.isEmpty }
            .sorted { $0.upperBound == $1.upperBound ? $0.name < $1.name : $0.upperBound > $1.upperBound }
    }

    /// 各进程的独立 footprint 之和仅用于判断是否还可能进入前三。
    /// 按上界从高到低核对。第三名已确定超过剩余上界后即可结束。
    static func rank(_ groups: [ProcessGroup], sortedCandidates: [ProcessGroup]? = nil,
                     measure: ([pid_t]) -> UInt64?) -> TopProcessesSnapshot {
        let cpu = groups.filter { $0.cpu > 0.1 }
            .sorted { $0.cpu == $1.cpu ? $0.name < $1.name : $0.cpu > $1.cpu }
            .prefix(3).map { ProcessUsageEntry(name: $0.name, cpuPercent: $0.cpu, memoryBytes: 0) }
        var best: [ProcessUsageEntry] = []
        var incomplete = false
        let candidates = sortedCandidates ?? memoryCandidates(groups)

        for group in candidates {
            if best.count == 3, group.upperBound < best[2].memoryBytes { break }
            guard let bytes = group.pids.count == 1 ? group.upperBound : measure(group.pids),
                  bytes > 0 else {
                incomplete = true
                continue
            }
            best.append(ProcessUsageEntry(name: group.name, cpuPercent: group.cpu, memoryBytes: bytes))
            best.sort { $0.memoryBytes == $1.memoryBytes ? $0.name < $1.name : $0.memoryBytes > $1.memoryBytes }
            if best.count > 3 { best.removeLast() }
        }
        return TopProcessesSnapshot(topCPU: cpu, topMemory: best, incomplete: incomplete)
    }

    /// footprint 在部分 PID 已退出时也可能返回 0。只接受涵盖全部 PID 的字节汇总。
    static func parseFootprint(_ output: String, expected: [pid_t]) -> UInt64? {
        var pending = Set(expected)
        var total: UInt64?
        for line in output.split(separator: "\n") {
            if line.hasPrefix("Summary Footprint:") {
                let fields = line.split(whereSeparator: \.isWhitespace)
                guard fields.count == 4, fields[3] == "B", total == nil else { return nil }
                total = UInt64(fields[2])
            } else if line.contains("Footprint:"), let open = line.lastIndex(of: "["),
                      let close = line.lastIndex(of: "]"), open < close {
                guard let pid = pid_t(line[line.index(after: open)..<close]),
                      pending.remove(pid) != nil else { return nil }
            }
        }
        return pending.isEmpty ? total : nil
    }

    /// 同时等待读完管道和子进程退出。输出超过管道容量时仍能继续读取，超时后不阻塞下次查询。
    static func commandOutput(_ tool: String, _ arguments: [String], deadline: DispatchTime) -> String? {
        guard DispatchTime.now() < deadline else { return nil }
        let child = Process()
        let pipe = Pipe()
        child.executableURL = URL(fileURLWithPath: tool)
        child.arguments = arguments
        child.standardOutput = pipe
        child.standardError = FileHandle.nullDevice
        child.standardInput = FileHandle.nullDevice
        child.qualityOfService = .userInitiated
        let group = DispatchGroup()
        group.enter()
        child.terminationHandler = { _ in group.leave() }
        do {
            try child.run()
        } catch {
            child.terminationHandler = nil
            group.leave()
            return nil
        }
        let bytes = OSAllocatedUnfairLock<Data?>(initialState: nil)
        DispatchQueue.global(qos: .userInitiated).async(group: group) {
            defer { try? pipe.fileHandleForReading.close() }
            let data = try? pipe.fileHandleForReading.readToEnd()
            bytes.withLock { $0 = data }
        }
        guard group.wait(timeout: deadline) == .success else {
            if child.isRunning { child.terminate() }
            if group.wait(timeout: .now() + .milliseconds(100)) == .timedOut, child.isRunning {
                let pid = child.processIdentifier
                if pid > 0 {
                    kill(pid, SIGKILL)
                }
            }
            return nil
        }
        guard child.terminationReason == .exit, child.terminationStatus == 0,
              let data = bytes.withLock({ $0 }) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
