import Darwin
import Foundation
import SystemConfiguration

/// 网络流量、主网卡路由与局域网 IPv4 采样扩展
extension SystemMetricsSampler {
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
