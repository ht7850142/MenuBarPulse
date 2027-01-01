import Foundation
import os

/// Supported in-app display languages (`.system` follows macOS preferred languages).
enum AppLanguage: String, CaseIterable, Sendable {
    case system
    case zhHans = "zh-Hans"
    case en
    case zhHant = "zh-Hant"
    case ja

    var menuTitle: String {
        switch self {
        case .system: return L10n.tr("lang.system")
        case .zhHans: return "简体中文"
        case .en: return "English"
        case .zhHant: return "繁體中文"
        case .ja: return "日本語"
        }
    }
}

/// Thread-safe, zero-dependency localization helper backed by `.lproj/Localizable.strings`.
enum L10n {
    private struct State: Sendable {
        var language: AppLanguage = .system
        var resolvedCode: String = L10n.resolveSystemCode()
        var activeTable: [String: String] = [:]
        var fallbackTable: [String: String] = [:]
        var loaded = false
    }

    private static let state = OSAllocatedUnfairLock<State>(initialState: State())

    static var currentLanguage: AppLanguage {
        state.withLock { $0.language }
    }

    static var resolvedCode: String {
        state.withLock { $0.resolvedCode }
    }

    static var isCJKActive: Bool {
        let code = resolvedCode
        return code == "zh-Hans" || code == "zh-Hant" || code == "ja"
    }

    static var appVersionString: String {
        if let ver = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, !ver.isEmpty {
            return ver
        }
        return "1.3.10"
    }

    static func resolveSystemCode(preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        for raw in preferredLanguages {
            let lower = raw.lowercased()
            if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") || lower.hasPrefix("zh-mo") {
                return "zh-Hant"
            }
            if lower.hasPrefix("zh") {
                return "zh-Hans"
            }
            if lower.hasPrefix("ja") {
                return "ja"
            }
            if lower.hasPrefix("en") {
                return "en"
            }
        }
        return "en"
    }

    static func code(for language: AppLanguage) -> String {
        switch language {
        case .system: return resolveSystemCode()
        case .zhHans: return "zh-Hans"
        case .en: return "en"
        case .zhHant: return "zh-Hant"
        case .ja: return "ja"
        }
    }

    static func loadStrings(for code: String) -> [String: String] {
        // 1. Standard .app bundle lookup
        if let url = Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: "\(code).lproj"),
           let dict = NSDictionary(contentsOf: url) as? [String: String], !dict.isEmpty {
            return dict
        }
        // 2. Fallback for SwiftPM tests and unbundled debug runs (walk up to find Resources/)
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0 ..< 6 {
            let devURL = dir
                .appendingPathComponent("Resources")
                .appendingPathComponent("\(code).lproj")
                .appendingPathComponent("Localizable.strings")
            if let dict = NSDictionary(contentsOf: devURL) as? [String: String], !dict.isEmpty {
                return dict
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { break }
            dir = parent
        }
        return [:]
    }

    static func setLanguage(_ language: AppLanguage) {
        let targetCode = code(for: language)
        let active = loadStrings(for: targetCode)
        let fallback = targetCode == "en" ? active : loadStrings(for: "en")
        state.withLock {
            $0.language = language
            $0.resolvedCode = targetCode
            $0.activeTable = active
            $0.fallbackTable = fallback
            $0.loaded = true
        }
    }

    static func tr(_ key: String) -> String {
        let result = state.withLock { st -> String? in
            if st.loaded {
                return st.activeTable[key] ?? st.fallbackTable[key] ?? key
            }
            return nil
        }
        if let result { return result }
        let initialCode = resolveSystemCode()
        let active = loadStrings(for: initialCode)
        let fallback = initialCode == "en" ? active : loadStrings(for: "en")
        return state.withLock { st in
            if !st.loaded {
                st.resolvedCode = initialCode
                st.activeTable = active
                st.fallbackTable = fallback
                st.loaded = true
            }
            return st.activeTable[key] ?? st.fallbackTable[key] ?? key
        }
    }

    /// Stateless lookup safe for concurrent unit tests and multi-language snapshot rendering.
    static func tr(_ key: String, language: AppLanguage) -> String {
        let targetCode = code(for: language)
        let table = loadStrings(for: targetCode)
        if let val = table[key] { return val }
        if targetCode != "en", let fallback = loadStrings(for: "en")[key] {
            return fallback
        }
        return key
    }

    static func fmt(_ key: String, _ args: CVarArg...) -> String {
        String(format: tr(key), arguments: args)
    }
}
