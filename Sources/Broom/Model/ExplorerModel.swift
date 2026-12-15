import BroomCore
import Foundation
import Observation

struct ExplorerEntry: Identifiable, Equatable {
    enum Kind: Equatable { case folder, file, rest }

    let id: String
    let name: String
    let size: Int64
    let kind: Kind
    var detail = ""
    /// Compared with the biggest entry next to it.
    var share = 0.0
    var path: String? { kind == .rest ? nil : id }
}

/// Walks through the scanned folders, biggest first.
@MainActor @Observable
final class ExplorerModel {
    private(set) var entries: [ExplorerEntry] = []
    private(set) var trail: [ExplorerEntry] = []
    private(set) var size: Int64 = 0

    @ObservationIgnored private var scan: ScanResult?
    @ObservationIgnored private var removed: [String: Int64] = [:]
    @ObservationIgnored private var usedSpace: Int64 = 0

    func load(_ scan: ScanResult, usedSpace: Int64) {
        self.scan = scan
        self.usedSpace = usedSpace
        removed = [:]
        trail = []
        show()
    }

    func update(removed: [String: Int64]) {
        self.removed = removed
        show()
    }

    func open(_ entry: ExplorerEntry) {
        guard entry.kind == .folder else { return }
        trail.append(entry)
        show()
    }

    /// Jumps straight to a scanned folder, or to the closest folder around it.
    func open(path: String) {
        guard let scan, let root = scan.roots.first(where: { path == $0.path || path.hasPrefix($0.path + "/") }) else { return }
        var node = root
        trail = [folder(root)]
        while let next = node.children.first(where: { path == $0.path || path.hasPrefix($0.path + "/") }) {
            trail.append(folder(next))
            node = next
        }
        show()
    }

    /// Goes back to a folder in the trail, or to the start when `entry` is nil.
    func goBack(to entry: ExplorerEntry?) {
        trail = entry.flatMap { target in trail.firstIndex(of: target).map { Array(trail[...$0]) } } ?? []
        show()
    }

    func goUp() {
        if !trail.isEmpty { trail.removeLast() }
        show()
    }

    private func show() {
        guard let scan else { return }
        var found: [ExplorerEntry]
        if let current = trail.last, let node = scan.node(at: current.id) {
            size = currentSize(node.path, node.size)
            found = node.children.map(folder) + node.files.map {
                ExplorerEntry(id: $0.path, name: $0.name, size: $0.size, kind: .file)
            }
            found.removeAll { removed[$0.id] != nil }
            addRest("Smaller files and folders", to: &found)
        } else {
            size = max(usedSpace, scan.totalSize)
            found = scan.roots.map(folder)
            addRest("macOS and files Broom cannot read", to: &found)
        }
        found.removeAll { $0.size <= 0 }
        found.sort { $0.size > $1.size }
        let largest = Double(found.first?.size ?? 1)
        entries = found.map { entry in
            var entry = entry
            entry.share = Double(entry.size) / largest
            return entry
        }
    }

    private func addRest(_ name: String, to entries: inout [ExplorerEntry]) {
        let rest = size - entries.reduce(0) { $0 + $1.size }
        if rest > 1_000_000 { entries.append(ExplorerEntry(id: "rest", name: name, size: rest, kind: .rest)) }
    }

    private func folder(_ node: DirNode) -> ExplorerEntry {
        ExplorerEntry(
            id: node.path, name: Self.name(of: node.path), size: currentSize(node.path, node.size), kind: .folder,
            detail: "\(node.fileCount.formatted()) files")
    }

    private func currentSize(_ path: String, _ size: Int64) -> Int64 {
        removed.reduce(size) { $1.key.hasPrefix(path + "/") ? $0 - $1.value : $0 }
    }

    private static func name(of path: String) -> String {
        switch path {
        case NSHomeDirectory(): "Your Home Folder"
        case "/Library": "Library (all users)"
        case "/private/var": "System working files"
        case "/System/Library/AssetsV2": "macOS downloads and simulator systems"
        case "/Users/Shared": "Shared"
        case "/opt", "/usr/local": path
        default: (path as NSString).lastPathComponent
        }
    }
}
