// Run by install.sh after building and signing a clean Release bundle.
import AppKit
import Darwin

let files = FileManager.default
let id = "local.olo.hub"
let destination = URL(fileURLWithPath: "/Applications/Olo Hub.app", isDirectory: true)
let source = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let stage = destination.deletingLastPathComponent().appendingPathComponent(".olo-install-" + UUID().uuidString)
let candidate = stage.appendingPathComponent("Olo Hub.app")
let running = NSRunningApplication.runningApplications(withBundleIdentifier: id)

struct InstallError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

func waitFor(_ condition: () -> Bool) throws {
    let limit = Date().addingTimeInterval(12)
    while !condition() {
        guard Date() < limit else { throw InstallError("等待 Olo Hub 启动或退出超时") }
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
}

func run(_ executable: String, _ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw InstallError(executable + " 执行失败") }
}

func swap(_ updating: Bool) throws {
    // Both paths are under /Applications. An update leaves the old app in
    // staging until the new process is confirmed to have finished launching.
    let flags = updating ? RENAME_SWAP : RENAME_EXCL
    guard renamex_np(candidate.path, destination.path, UInt32(flags)) == 0 else {
        throw InstallError(String(cString: strerror(errno)))
    }
}

func install() throws {
    let updating = files.fileExists(atPath: destination.path)
    if updating {
        guard try destination.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false,
              Bundle(url: destination)?.bundleIdentifier == id else {
            throw InstallError("目标不是 Olo Hub，已停止安装")
        }
    }
    guard running.count <= 1 else { throw InstallError("请先退出重复运行的 Olo Hub") }
    try files.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    var preserveBackup = false
    defer { if !preserveBackup { try? files.removeItem(at: stage) } }
    try files.copyItem(at: source, to: candidate)
    try run("/usr/bin/codesign", ["--verify", "--strict", candidate.path])
    guard Bundle(url: candidate)?.bundleIdentifier == id else { throw InstallError("安装包标识不匹配") }

    let previous = running.first?.bundleURL
    if let old = running.first {
        guard old.terminate() else { throw InstallError("旧版未退出，已取消更新") }
        try waitFor { old.isTerminated }
    }
    var replaced = false
    do {
        try swap(updating)
        replaced = true
        try run("/usr/bin/open", ["-n", destination.path])
        try waitFor {
            NSRunningApplication.runningApplications(withBundleIdentifier: id).contains {
                $0.bundleURL?.path == destination.path && $0.isFinishedLaunching && !$0.isTerminated
            }
        }
    } catch {
        if replaced {
            preserveBackup = updating
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id)
                where app.bundleURL?.path == destination.path {
                app.terminate()
                try waitFor { app.isTerminated }
            }
            if updating { try swap(true) }
            else { try files.moveItem(at: destination, to: candidate) }
            preserveBackup = false
        }
        if let previous { try? run("/usr/bin/open", [previous.path]) }
        throw error
    }
    print("Olo Hub Release 已安装并启动 → " + destination.path)
}

do { try install() }
catch {
    fputs("安装失败，检查目标及暂存路径 \(stage.path)\n\(error)\n", stderr)
    exit(1)
}
