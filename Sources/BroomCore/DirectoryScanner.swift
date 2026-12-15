import CDirScan
import Foundation

/// A file big enough to be worth showing on its own.
public struct FileEntry: Hashable, Sendable {
    public let path: String
    public let size: Int64
    public let modified: Date

    public var name: String { (path as NSString).lastPathComponent }
}

/// One folder with the total size of everything below it.
///
/// Nodes are only changed while the scanner holds its lock, and never after
/// the scan has returned, which is what makes sharing them safe.
public final class DirNode: @unchecked Sendable, Identifiable {
    public let path: String
    public internal(set) var size: Int64 = 0
    public internal(set) var fileCount = 0
    public internal(set) var modified: Date
    /// Subfolders of at least `DirectoryScanner.Options.minimumFolderSize`.
    public internal(set) var children: [DirNode] = []
    /// Direct files of at least `DirectoryScanner.Options.minimumFileSize`.
    public internal(set) var files: [FileEntry] = []

    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }

    init(path: String, modified: Date) {
        self.path = path
        self.modified = modified
    }
}

public struct ScanProgress: Sendable {
    public var files = 0
    public var bytes: Int64 = 0
    public var currentPath = ""
}

public struct ScanResult: Sendable {
    public let roots: [DirNode]
    /// Folders macOS would not let us read.
    public let unreadable: [String]
    public let fileCount: Int
    public let duration: TimeInterval
    private let index: [String: DirNode]

    init(roots: [DirNode], unreadable: [String], fileCount: Int, duration: TimeInterval) {
        self.roots = roots
        self.unreadable = unreadable
        self.fileCount = fileCount
        self.duration = duration
        var index: [String: DirNode] = [:]
        var stack = roots
        while let node = stack.popLast() {
            index[node.path] = node
            stack.append(contentsOf: node.children)
        }
        self.index = index
    }

    public func node(at path: String) -> DirNode? { index[path] }
    public func children(of path: String) -> [DirNode] { index[path]?.children ?? [] }
    public func size(of path: String) -> Int64 { index[path]?.size ?? 0 }
    public var totalSize: Int64 { roots.reduce(0) { $0 + $1.size } }
}

/// Walks folders in parallel and adds up what they take on disk.
///
/// Sizes are allocated bytes, so sparse files (Docker, emulators) and
/// cloud-only files count for what they really use. A hard-linked file is
/// counted once. Symlinks and other volumes are never followed.
public final class DirectoryScanner: @unchecked Sendable {
    public struct Options: Sendable {
        public var minimumFolderSize: Int64 = 1_000_000
        public var minimumFileSize: Int64 = 10_000_000
        public var skip: Set<String> = []
        public var threads = max(4, ProcessInfo.processInfo.activeProcessorCount)
        public init() {}
    }

    /// Tracks a folder until all its subfolders are done.
    private final class Frame {
        let node: DirNode
        let parent: Frame?
        var remaining = 1

        init(node: DirNode, parent: Frame?) {
            self.node = node
            self.parent = parent
        }
    }

    /// What one folder listing found, collected without taking the lock.
    private final class Listing {
        let path: String
        let minimumFileSize: Int64
        var bytes: Int64 = 0
        var count = 0
        var files: [FileEntry] = []
        var folders: [(path: String, modified: Date)] = []
        var linked: [(inode: UInt64, size: Int64, file: FileEntry?)] = []

        init(path: String, minimumFileSize: Int64) {
            self.path = path
            self.minimumFileSize = minimumFileSize
        }

        func add(_ entry: cds_entry) {
            let modified = { Date(timeIntervalSince1970: TimeInterval(entry.modified)) }
            let child = { self.path == "/" ? "/" + String(cString: entry.name) : self.path + "/" + String(cString: entry.name) }
            if entry.type == CDS_DIRECTORY.rawValue {
                if !entry.is_mount_point && !entry.is_dataless { folders.append((child(), modified())) }
                return
            }
            count += 1
            let file = entry.type == CDS_FILE.rawValue && entry.allocated >= minimumFileSize
                ? FileEntry(path: child(), size: entry.allocated, modified: modified()) : nil
            if entry.link_count > 1 {
                linked.append((entry.inode, entry.allocated, file))
            } else {
                bytes += entry.allocated
                if let file { files.append(file) }
            }
        }
    }

    private let options: Options
    private let condition = NSCondition()
    // Everything below is guarded by `condition`.
    private var stack: [Frame] = []
    private var active = 0
    private var cancelled = false
    private var seenInodes: Set<UInt64> = []
    private var unreadable: [String] = []
    private var progress = ScanProgress()

    public init(options: Options = Options()) {
        self.options = options
    }

    public func snapshot() -> ScanProgress {
        condition.withLock { progress }
    }

    public func cancel() {
        condition.withLock {
            cancelled = true
            condition.broadcast()
        }
    }

    /// Scans `paths` and returns when done, or nil when cancelled. Call once per scanner.
    public func scan(_ paths: [String]) async -> ScanResult? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: self.run(paths))
                }
            }
        } onCancel: {
            cancel()
        }
    }

    func run(_ paths: [String]) -> ScanResult? {
        _ = cds_disable_materialization()
        let start = Date()
        let roots = paths.filter { !options.skip.contains($0) }.map { DirNode(path: $0, modified: start) }
        condition.withLock { stack = roots.map { Frame(node: $0, parent: nil) } }

        let group = DispatchGroup()
        for _ in 0..<options.threads {
            group.enter()
            let thread = Thread {
                self.work()
                group.leave()
            }
            thread.qualityOfService = .userInitiated
            thread.start()
        }
        group.wait()

        return condition.withLock {
            guard !cancelled else { return nil }
            return ScanResult(
                roots: roots, unreadable: unreadable.sorted(),
                fileCount: progress.files, duration: Date().timeIntervalSince(start))
        }
    }

    private func work() {
        let bufferSize = 256 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 16)
        defer { buffer.deallocate() }
        while let frame = next() {
            autoreleasepool { visit(frame, buffer: buffer, bufferSize: bufferSize) }
        }
    }

    private func next() -> Frame? {
        condition.lock()
        defer { condition.unlock() }
        while true {
            if cancelled { return nil }
            if let frame = stack.popLast() {
                active += 1
                return frame
            }
            if active == 0 {
                condition.broadcast()
                return nil
            }
            condition.wait()
        }
    }

    private func visit(_ frame: Frame, buffer: UnsafeMutableRawPointer, bufferSize: Int) {
        let listing = Listing(path: frame.node.path, minimumFileSize: options.minimumFileSize)
        let status = cds_read_directory(
            frame.node.path, buffer, bufferSize,
            { entry, context in
                guard let entry, let context else { return }
                Unmanaged<Listing>.fromOpaque(context).takeUnretainedValue().add(entry.pointee)
            }, Unmanaged.passUnretained(listing).toOpaque())
        let folders = listing.folders.filter { !options.skip.contains($0.path) }

        condition.lock()
        defer { condition.unlock() }
        if status == EPERM || status == EACCES { unreadable.append(frame.node.path) }
        for link in listing.linked where seenInodes.insert(link.inode).inserted {
            listing.bytes += link.size
            if let file = link.file { listing.files.append(file) }
        }
        let node = frame.node
        node.size += listing.bytes
        node.fileCount += listing.count
        node.files = listing.files.sorted { $0.size > $1.size }
        progress.files += listing.count
        progress.bytes += listing.bytes
        progress.currentPath = node.path

        frame.remaining += folders.count
        for folder in folders {
            stack.append(Frame(node: DirNode(path: folder.path, modified: folder.modified), parent: frame))
        }
        finish(frame)
        active -= 1
        if !folders.isEmpty || active == 0 { condition.broadcast() }
    }

    /// Marks one unit of work on `frame` as done and rolls finished folders up into their parents.
    private func finish(_ frame: Frame) {
        var current: Frame? = frame
        while let done = current {
            done.remaining -= 1
            guard done.remaining == 0 else { return }
            done.node.children.sort { $0.size > $1.size }
            if let parent = done.parent?.node {
                parent.size += done.node.size
                parent.fileCount += done.node.fileCount
                if done.node.size >= options.minimumFolderSize { parent.children.append(done.node) }
            }
            current = done.parent
        }
    }
}
