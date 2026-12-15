import Foundation

/// Remembers where something was, so it can be put back.
public struct TrashRecord: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let original: String
    public let trashed: String
    public let size: Int64
    public let date: Date
}

public struct CleanFailure: Identifiable, Hashable, Sendable {
    public let path: String
    public let reason: String
    public var id: String { path }
}

public struct CleanReport: Hashable, Sendable {
    /// Items that are completely gone from where they were.
    public var cleanedItems: Set<String> = []
    public var records: [TrashRecord] = []
    public var deletedBytes: Int64 = 0
    public var failures: [CleanFailure] = []

    public var trashedBytes: Int64 { records.reduce(0) { $0 + $1.size } }
    public init() {}
}

public struct Cleaner: Sendable {
    public enum CleanError: LocalizedError {
        case alreadyExists

        public var errorDescription: String? { "Something with the same name is already there." }
    }

    let safety: SafetyGuard
    let moveToTrash: @Sendable (URL) throws -> URL
    let simctl: @Sendable ([String]) throws -> Void

    public init(
        safety: SafetyGuard = SafetyGuard(),
        moveToTrash: @escaping @Sendable (URL) throws -> URL = Cleaner.systemTrash,
        simctl: @escaping @Sendable ([String]) throws -> Void = Simctl.perform
    ) {
        self.safety = safety
        self.moveToTrash = moveToTrash
        self.simctl = simctl
    }

    /// Removes `items` one by one. A failure never stops the rest.
    public func clean(
        _ items: [CleanupItem], progress: @Sendable (_ done: Int, _ title: String) -> Void = { _, _ in }
    ) -> CleanReport {
        var report = CleanReport()
        for (index, item) in items.enumerated() {
            progress(index, item.title)
            let failuresBefore = report.failures.count
            switch item.action {
            case .trash(let paths):
                for path in paths {
                    _ = trash(path, size: paths.count == 1 ? item.size : nil, report: &report)
                }
            case .uninstall(let app, let data):
                if trash(app, size: nil, report: &report) {
                    for path in data { _ = trash(path, size: nil, report: &report) }
                }
            case .deleteSimulator(let udid):
                delete(item, with: ["delete", udid], report: &report)
            case .deleteRuntime(let id):
                delete(item, with: ["runtime", "delete", id], report: &report)
            case .manual:
                continue
            }
            if report.failures.count == failuresBefore { report.cleanedItems.insert(item.id) }
        }
        progress(items.count, "")
        return report
    }

    /// Moves something back from the Trash to where it was.
    public func restore(_ record: TrashRecord) throws {
        let files = FileManager.default
        guard !files.fileExists(atPath: record.original) else { throw CleanError.alreadyExists }
        try files.createDirectory(
            atPath: (record.original as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try files.moveItem(atPath: record.trashed, toPath: record.original)
    }

    @Sendable public static func systemTrash(_ url: URL) throws -> URL {
        var result: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &result)
        return (result as URL?) ?? url
    }

    /// Checks, measures and moves one path. Returns whether it is gone.
    private func trash(_ path: String, size: Int64?, report: inout CleanReport) -> Bool {
        if let reason = safety.refusal(for: path) {
            report.failures.append(CleanFailure(path: path, reason: reason))
            return false
        }
        let size = size ?? DiskUsage.size(of: path)
        do {
            let trashed = try moveToTrash(URL(fileURLWithPath: path))
            report.records.append(TrashRecord(
                id: UUID(), original: path, trashed: trashed.path, size: size, date: Date()))
            return true
        } catch {
            report.failures.append(CleanFailure(path: path, reason: error.localizedDescription))
            return false
        }
    }

    /// The id has to be a plain UUID: simctl also accepts words like "all".
    private func delete(_ item: CleanupItem, with arguments: [String], report: inout CleanReport) {
        do {
            guard let id = arguments.last, UUID(uuidString: id) != nil else {
                throw Simctl.Failure(message: "This simulator has no valid id.")
            }
            try simctl(arguments)
            report.deletedBytes += item.size
        } catch {
            report.failures.append(CleanFailure(path: item.path, reason: error.localizedDescription))
        }
    }
}

public enum TrashCan {
    public static func path(home: String = NSHomeDirectory()) -> String { home + "/.Trash" }

    /// Permanently deletes everything in the Trash. Returns what could not be deleted.
    public static func empty(home: String = NSHomeDirectory()) throws -> [CleanFailure] {
        let folder = path(home: home)
        return try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0 != ".DS_Store" }.compactMap {
            do {
                try FileManager.default.removeItem(atPath: folder + "/" + $0)
                return nil
            } catch {
                return CleanFailure(path: folder + "/" + $0, reason: error.localizedDescription)
            }
        }
    }
}

/// Keeps the list of things Broom moved to the Trash between launches.
public struct HistoryStore: Sendable {
    let file: URL

    public init(home: String = NSHomeDirectory()) {
        file = URL(fileURLWithPath: home + "/Library/Application Support/Broom/history.json")
    }

    /// Drops entries that have left the Trash since. If the Trash cannot be read, all are kept.
    public func load() -> [TrashRecord] {
        guard let data = try? Data(contentsOf: file),
              let records = try? JSONDecoder().decode([TrashRecord].self, from: data) else { return [] }
        return records.filter {
            var info = stat()
            return lstat($0.trashed, &info) == 0 || errno != ENOENT
        }
    }

    public func save(_ records: [TrashRecord]) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(records).write(to: file, options: .atomic)
    }
}
