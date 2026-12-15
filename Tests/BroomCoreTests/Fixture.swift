import Foundation
@testable import BroomCore

/// A throwaway home folder, so tests never touch real files.
final class Fixture {
    let home: String
    private let base: String

    init() throws {
        let path = NSTemporaryDirectory() + "broom-tests-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: path + "/home", withIntermediateDirectories: true)
        base = SafetyGuard.realPath(path)!
        home = base + "/home"
    }

    deinit { try? FileManager.default.removeItem(atPath: base) }

    func path(_ relative: String) -> String { home + "/" + relative }

    @discardableResult
    func file(_ relative: String, megabytes: Int = 0) throws -> String {
        let path = path(relative)
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        // Random bytes, so nothing can store them smaller than they are.
        var data = Data(count: max(1, megabytes * 1_000_000))
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, $0.count) }
        try data.write(to: URL(fileURLWithPath: path))
        return path
    }

    func scan(skip: Set<String> = []) throws -> ScanResult {
        var options = DirectoryScanner.Options()
        options.skip = skip
        return DirectoryScanner(options: options).run([home])!
    }

    func analyze(apps: [InstalledApp] = [], running: RunningApps = RunningApps()) throws -> [CleanupCategory: [CleanupItem]] {
        var analyzer = Analyzer(scan: try scan(), home: home, apps: apps, running: running, userCache: path("hidden"))
        return analyzer.analyze()
    }

    /// Moves things to a folder of our own instead of the real Trash.
    func cleaner(simctl: @escaping @Sendable ([String]) throws -> Void = { _ in }) -> Cleaner {
        let trash = base + "/trash"
        return Cleaner(
            safety: SafetyGuard(home: home, ownBundle: "/nowhere"),
            moveToTrash: { url in
                let target = URL(fileURLWithPath: trash + "/" + UUID().uuidString)
                try FileManager.default.createDirectory(atPath: trash, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: url, to: target)
                return target
            }, simctl: simctl)
    }

    func exists(_ relative: String) -> Bool { FileManager.default.fileExists(atPath: path(relative)) }
}
