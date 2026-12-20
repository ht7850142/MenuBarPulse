#!/usr/bin/env swift
// 仅安装时执行，不随应用发布。只操作当前项目及已核对标识符的目标应用。
import AppKit
import Darwin

let files = FileManager.default
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let appName = "MenuBarPulse.app"
let identifier = "io.github.ht7850142.menubar-pulse"
let acceptedExistingIdentifiers: Set<String> = [identifier, "com.local.menubar-pulse"]
let source = root.appendingPathComponent("dist/" + appName)
let target = URL(fileURLWithPath: "/Applications/" + appName)
let executable = "Contents/MacOS/MenuBarPulse"

struct InstallError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

func run(_ tool: String, _ args: [String]) throws {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: tool)
    task.arguments = args
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw InstallError("\(tool) 执行失败") }
}

func readBundleIdentifier(at url: URL) -> String? {
    let plist = url.appendingPathComponent("Contents/Info.plist")
    guard let dict = NSDictionary(contentsOf: plist) as? [String: Any] else { return nil }
    return dict["CFBundleIdentifier"] as? String
}

func validate(_ url: URL, allowLegacy: Bool = false) throws {
    let validIDs = allowLegacy ? acceptedExistingIdentifiers : [identifier]
    guard url.resolvingSymlinksInPath().path == url.standardizedFileURL.path,
          let bid = readBundleIdentifier(at: url),
          validIDs.contains(bid),
          files.isExecutableFile(atPath: url.appendingPathComponent(executable).path) else {
        throw InstallError("应用路径、标识符或可执行文件异常，保留原文件 \(url.path)")
    }
    try run("/usr/bin/codesign", ["--verify", "--strict", url.path])
}

func swapBundles(_ a: URL, _ b: URL) throws {
    guard renamex_np(a.path, b.path, UInt32(RENAME_SWAP)) == 0 else {
        throw InstallError("无法交换新旧应用，\(String(cString: strerror(errno)))")
    }
}

func replace(_ staged: URL, _ destination: URL, checkLaunch: () throws -> Void) throws {
    let hasPrevious = files.fileExists(atPath: destination.path)
    if hasPrevious { try swapBundles(staged, destination) }
    else { try files.moveItem(at: staged, to: destination) }
    do {
        try checkLaunch()
    } catch {
        if hasPrevious { try swapBundles(staged, destination) }
        else { try files.moveItem(at: destination, to: staged) }
        throw error
    }
}

func running(includeLegacy: Bool = false) -> [NSRunningApplication] {
    let ids = includeLegacy ? Array(acceptedExistingIdentifiers) : [identifier]
    return ids.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }.filter {
        $0.bundleURL?.standardizedFileURL.path == target.path && !$0.isTerminated
    }
}

func waitUntil(_ predicate: () -> Bool) -> Bool {
    for _ in 0..<60 {
        if predicate() { return true }
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
    return predicate()
}

func stopInstalledApp(includeLegacy: Bool = false) throws {
    for app in running(includeLegacy: includeLegacy) { _ = app.terminate() }
    guard waitUntil({ running(includeLegacy: includeLegacy).isEmpty }) else {
        throw InstallError("原有应用未退出，停止更新")
    }
}

func startInstalledApp() throws {
    try run("/usr/bin/open", [target.path])
    guard waitUntil({ running().contains { $0.isFinishedLaunching } }) else {
        throw InstallError("未检测到应用正常启动")
    }
    RunLoop.current.run(until: Date().addingTimeInterval(0.7))
    guard !running().isEmpty else { throw InstallError("应用启动后意外退出") }
}

func saveBackup() throws {
    let dir = root.appendingPathComponent("Backups")
    try files.createDirectory(at: dir, withIntermediateDirectories: true)
    let archive = dir.appendingPathComponent("MenuBarPulse.previous.zip")
    let temp = dir.appendingPathComponent(UUID().uuidString + ".zip")
    defer { try? files.removeItem(at: temp) }
    try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", target.path, temp.path])
    try run("/usr/bin/unzip", ["-tqq", temp.path])
    guard rename(temp.path, archive.path) == 0 else { throw InstallError("无法保留旧版备份") }
    print("旧版已备份至 \(archive.path)")
}

func install() throws {
    try validate(source)
    let stage = target.deletingLastPathComponent().appendingPathComponent(".MenuBarPulse-" + UUID().uuidString)
    try files.createDirectory(at: stage, withIntermediateDirectories: false)
    let candidate = stage.appendingPathComponent(appName)
    var keepStage = false
    defer { if !keepStage { try? files.removeItem(at: stage) } }
    try files.copyItem(at: source, to: candidate)
    try validate(candidate)
    let existing = files.fileExists(atPath: target.path)
    if existing {
        try validate(target, allowLegacy: true)
        let relPaths = [
            executable,
            "Contents/Info.plist",
            "Contents/Resources/AppIcon.icns",
            "Contents/Resources/en.lproj/Localizable.strings",
            "Contents/Resources/zh-Hans.lproj/Localizable.strings",
            "Contents/Resources/zh-Hant.lproj/Localizable.strings",
            "Contents/Resources/ja.lproj/Localizable.strings"
        ]
        let unchanged = relPaths.allSatisfy {
            files.contentsEqual(atPath: target.appendingPathComponent($0).path,
                                andPath: candidate.appendingPathComponent($0).path)
        }
        if unchanged {
            if running().isEmpty { try startInstalledApp() }
            try? files.removeItem(at: source)
            print("当前已是相同版本，保留运行进程和上次备份")
            return
        }
        try saveBackup()
    }
    let wasRunning = !running(includeLegacy: true).isEmpty
    try stopInstalledApp(includeLegacy: true)
    do {
        try replace(candidate, target) {
            do {
                try validate(target)
                try startInstalledApp()
            } catch {
                try? stopInstalledApp()
                throw error
            }
        }
    } catch {
        // 交换本身失败时备份仍可用。若候选位置装着旧包，保留该目录。
        if existing && !files.contentsEqual(atPath: candidate.appendingPathComponent(executable).path,
                                            andPath: source.appendingPathComponent(executable).path) {
            keepStage = true
            print("请保留临时目录 \(stage.path)")
        }
        if wasRunning && !keepStage { try? startInstalledApp() }
        throw error
    }
    try? files.removeItem(at: source)
    print("MenuBarPulse 已安装并通过启动检查")
}

// 使用临时标记文件模拟启动失败和升级成功，不接触已安装的应用。
func checkRollback() throws {
    let dir = root.appendingPathComponent(".build/work/" + UUID().uuidString)
    try files.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: dir) }
    let old = dir.appendingPathComponent("old.app")
    let new = dir.appendingPathComponent("new.app")
    try files.createDirectory(at: old, withIntermediateDirectories: false)
    try files.createDirectory(at: new, withIntermediateDirectories: false)
    try Data([1]).write(to: old.appendingPathComponent("original"))
    try Data([2]).write(to: new.appendingPathComponent("updated"))
    var attempted = false
    do {
        try replace(new, old) {
            attempted = files.fileExists(atPath: old.appendingPathComponent("updated").path)
            throw InstallError("模拟启动失败")
        }
    } catch {
        guard attempted, files.fileExists(atPath: old.appendingPathComponent("original").path) else { throw error }
    }
    try replace(new, old) {}
    guard files.fileExists(atPath: old.appendingPathComponent("updated").path) else { throw InstallError("升级验证失败") }
    print("原子替换和失败回退测试通过")
}

do {
    if CommandLine.arguments.dropFirst() == ["--self-test"] { try checkRollback() }
    else if CommandLine.arguments.count == 1 { try install() }
    else { throw InstallError("仅支持 --self-test 或无参数安装") }
} catch {
    print("安装未完成，\(error)")
    exit(1)
}
