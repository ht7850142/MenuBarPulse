import Foundation

/// 轻量格式化器，保证状态栏与面板文本定宽清晰
enum MetricsFormatter {
    static func formatCompactSpeed(_ bytesPerSec: Double, unit: SpeedUnit) -> String {
        let clamped = max(0, bytesPerSec)
        let value = unit == .bits ? clamped * 8.0 : clamped

        let units: [String]
        let divisor: Double
        switch unit {
        case .bytes:
            units = ["B", "K", "M", "G", "T"]
            divisor = 1024.0
        case .bits:
            units = ["b", "Kb", "Mb", "Gb", "Tb"]
            divisor = 1000.0
        }

        if value < 1 {
            return unit == .bytes ? "0 B" : "0 b"
        }

        var scaled = value
        var idx = 0
        while scaled >= divisor && idx < units.count - 1 {
            scaled /= divisor
            idx += 1
        }

        if idx == 0 || scaled >= 100 {
            return String(format: "%.0f%@", scaled, units[idx])
        }
        return String(format: "%.1f%@", scaled, units[idx])
    }

    static func formatDetailedSpeed(_ bytesPerSec: Double, unit: SpeedUnit) -> String {
        let clamped = max(0, bytesPerSec)
        let value = unit == .bits ? clamped * 8.0 : clamped
        let divisor: Double = unit == .bits ? 1000.0 : 1024.0
        let units = unit == .bits ? ["bps", "Kbps", "Mbps", "Gbps"] : ["B/s", "KB/s", "MB/s", "GB/s"]

        var scaled = value
        var idx = 0
        while scaled >= divisor && idx < units.count - 1 {
            scaled /= divisor
            idx += 1
        }

        if idx == 0 {
            return String(format: "%.0f %@", scaled, units[idx])
        }
        return String(format: "%.2f %@", scaled, units[idx])
    }

    static func formatCompactTemp(_ celsius: Double?, unit: TemperatureUnit) -> String {
        guard let celsius, celsius.isFinite else { return "--°" }
        let value = unit == .fahrenheit ? (celsius * 9.0 / 5.0 + 32.0) : celsius
        let suffix = unit == .fahrenheit ? "°F" : "°C"
        return String(format: "%.0f%@", value.rounded(), suffix)
    }

    static func formatDetailedTemp(_ celsius: Double?, unit: TemperatureUnit) -> String {
        guard let celsius, celsius.isFinite else { return "--" }
        let value = unit == .fahrenheit ? (celsius * 9.0 / 5.0 + 32.0) : celsius
        let suffix = unit == .fahrenheit ? "°F" : "°C"
        return String(format: "%.1f%@", value, suffix)
    }

    static func formatCompactWatts(_ battery: BatterySnapshot, acPowerDisplay: ACPowerDisplay = .systemWatts) -> String {
        guard battery.isPresent, battery.watts.isFinite else { return "--W" }
        let absW = abs(battery.watts)
        if battery.externalConnected && !battery.isCharging && absW < 0.5 {
            let candidates: [Double?]
            switch acPowerDisplay {
            case .statusText:
                return battery.fullyCharged ? L10n.tr("battery.full") : L10n.tr("battery.hold")
            case .systemWatts:
                candidates = [battery.systemWatts, battery.dcInWatts]
            case .dcInWatts:
                candidates = [battery.dcInWatts, battery.systemWatts]
            }
            if let acPower = candidates.compactMap({ $0 }).first(where: { $0.isFinite && $0 >= 0.2 }) {
                return acPower >= 9.95
                    ? String(format: "%.0fW", acPower.rounded())
                    : String(format: "%.1fW", acPower)
            }
            return battery.fullyCharged ? L10n.tr("battery.full") : L10n.tr("battery.hold")
        }
        if absW < 0.2 {
            return "0W"
        }
        let sign = battery.watts >= 0 ? "+" : "-"
        if absW >= 9.95 {
            return String(format: "%@%.0fW", sign, absW.rounded())
        }
        return String(format: "%@%.1fW", sign, absW)
    }

    static func formatMinutes(_ minutes: Int) -> String {
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 {
            return L10n.fmt("time.hours_mins", hours, mins)
        }
        return L10n.fmt("time.mins", mins)
    }

    static func formatUptime(_ seconds: TimeInterval) -> String {
        let totalMins = max(1, Int(max(0, seconds)) / 60)
        let days = totalMins / 1440
        let hours = (totalMins % 1440) / 60
        let mins = totalMins % 60
        if days > 0 {
            return L10n.fmt("time.days_hours", days, hours)
        }
        if hours > 0 {
            return L10n.fmt("time.hours_mins", hours, mins)
        }
        return L10n.fmt("time.mins", mins)
    }

    static func formatCompactGB(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 100 {
            return String(format: "%.0fG", gb)
        }
        return String(format: "%.1fG", gb)
    }

    static func formatDetailedGB(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        return String(format: "%.2f GB", gb)
    }

    /// 十进制容量格式化（与访达及 macmon 磁盘容量口径一致）
    static func formatStorageGB(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_000_000_000.0
        if gb >= 1000.0 {
            return String(format: "%.2f TB", gb / 1000.0)
        }
        if gb >= 100.0 {
            return String(format: "%.0f GB", gb)
        }
        return String(format: "%.1f GB", gb)
    }

    static func formatTotalBytes(_ bytes: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var scaled = Double(bytes)
        var idx = 0
        while scaled >= 1024.0 && idx < units.count - 1 {
            scaled /= 1024.0
            idx += 1
        }
        if idx == 0 {
            return String(format: "%.0f %@", scaled, units[idx])
        }
        return String(format: "%.2f %@", scaled, units[idx])
    }

    static func formatCompactSwap(_ usedBytes: UInt64, totalBytes: UInt64) -> String {
        if usedBytes < 1_048_576 {
            return "0M"
        }
        func short(_ bytes: UInt64) -> String {
            let gb = Double(bytes) / 1_073_741_824.0
            if gb >= 1.0 {
                return String(format: "%.1fG", gb)
            }
            let mb = Double(bytes) / 1_048_576.0
            return String(format: "%.0fM", mb)
        }
        if totalBytes > 0 {
            return "\(short(usedBytes))/\(short(totalBytes))"
        }
        return short(usedBytes)
    }
}
