import Foundation

/// A place that takes up space without being in any cleanup list.
public struct OtherDataRow: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let detail: String
    public let size: Int64
    /// The folder to open in the space explorer, if there is one.
    public let path: String?
}

public struct OtherDataGroup: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case files, appData, hidden, apps, managed, shared, trash, system
    }

    public let kind: Kind
    public let size: Int64
    public let rows: [OtherDataRow]
    public var id: Kind { kind }

    public var title: String {
        switch kind {
        case .files: "Your Files"
        case .appData: "App Data"
        case .hidden: "Hidden Folders"
        case .apps: "Applications"
        case .managed: "Managed by Other Tools"
        case .shared: "Shared by All Users"
        case .trash: "Trash"
        case .system: "macOS"
        }
    }
}

/// Explains the part of the disk that the cleanup lists do not cover.
public struct OtherData {
    private let scan: ScanResult
    private let home: String
    /// How much of each folder is already in a list, or gone.
    private var accounted: [String: Int64] = [:]

    /// A folder with more than this is split up, unless one thing in it is to blame.
    private static let splitSize: Int64 = 10_000_000_000
    private static let smallestRow: Int64 = 100_000_000
    private static let rowLimit = 25

    /// - Parameters:
    ///   - removed: What was cleaned since the scan, by path.
    ///   - usedSpace: What the whole disk uses, so the groups add up to the number in the overview.
    ///   - trashSize: What is in the Trash now. The scan only knows what was there before.
    public static func groups(
        scan: ScanResult, home: String = NSHomeDirectory(), items: [CleanupItem], removed: [String: Int64] = [:],
        usedSpace: Int64, trashSize: Int64 = 0
    ) -> [OtherDataGroup] {
        var data = OtherData(scan: scan, home: home)
        data.account(for: items, removed: removed)
        let listed = items.filter(\.isRemovable).reduce(0) { $0 + $1.size }
        return data.build(items: items, total: usedSpace - listed, trashSize: trashSize)
    }

    private init(scan: ScanResult, home: String) {
        self.scan = scan
        self.home = home
    }

    private mutating func account(for items: [CleanupItem], removed: [String: Int64]) {
        var claims = removed
        for item in items {
            if case .trash(let paths) = item.action, paths.count > 1 {
                for path in paths { claims[path] = scan.size(of: path) }
            } else {
                // Several Ollama models live in the same folder.
                claims[item.path, default: 0] += item.size
            }
        }
        claims[home + "/.Trash"] = scan.size(of: home + "/.Trash")
        for (path, size) in claims {
            var ancestors: [String] = []
            var current = (path as NSString).deletingLastPathComponent
            while current.count > 1 {
                ancestors.append(current)
                current = (current as NSString).deletingLastPathComponent
            }
            // Counted once, also when a folder was removed with a listed item inside.
            if ancestors.contains(where: { claims[$0] != nil }) { continue }
            for folder in ancestors + [path] { accounted[folder, default: 0] += size }
        }
    }

    private func remaining(_ node: DirNode) -> Int64 { max(0, node.size - (accounted[node.path] ?? 0)) }
    private func remaining(_ path: String) -> Int64 { scan.node(at: path).map(remaining) ?? 0 }

    private func build(items: [CleanupItem], total: Int64, trashSize: Int64) -> [OtherDataGroup] {
        let homeFolders = scan.children(of: home)
        let hidden = homeFolders.filter { $0.name.hasPrefix(".") && $0.name != ".Trash" }
        let files = homeFolders.filter { !$0.name.hasPrefix(".") && !["Library", "Applications"].contains($0.name) }
        let library = [home + "/Library"].compactMap(scan.node)
        let apps = [home + "/Applications", "/Applications"].compactMap(scan.node)
        let system = ["/private/var", "/System/Library/AssetsV2"]
        let shared = scan.roots.filter { $0.path != home && $0.path != "/Applications" && !system.contains($0.path) }

        let hiddenSize = hidden.reduce(0) { $0 + remaining($1) }
        let librarySize = library.reduce(0) { $0 + remaining($1) }
        let filesSize = remaining(home) - hiddenSize - librarySize - remaining(home + "/Applications")
        let managed = items.filter { !$0.isRemovable }

        var groups = [
            group(.files, files, size: filesSize, root: home),
            group(.appData, library, size: librarySize, root: home + "/Library"),
            group(.hidden, hidden, size: hiddenSize, root: home),
            group(.apps, apps, size: apps.reduce(0) { $0 + remaining($1) }, root: "/Applications"),
            group(.shared, shared, size: shared.reduce(0) { $0 + remaining($1) }, root: nil),
            OtherDataGroup(
                kind: .managed, size: managed.reduce(0) { $0 + $1.size },
                rows: managed.map {
                    OtherDataRow(id: $0.id, name: $0.title, detail: $0.detail, size: $0.size, path: $0.path)
                }.sorted { $0.size > $1.size }),
            OtherDataGroup(
                kind: .trash, size: trashSize,
                rows: [OtherDataRow(
                    id: "trash", name: "Trash", detail: "Empty it to get this space back.", size: trashSize, path: nil)]),
        ]

        // What is left of the disk is macOS itself, plus whatever it does not let anyone read.
        var systemRows = system.compactMap(scan.node).map { node in
            OtherDataRow(
                id: node.path, name: node.path == "/private/var" ? "Working files of macOS" : "Downloads of macOS",
                detail: node.path, size: remaining(node), path: node.path)
        }
        let rest = total - groups.reduce(0) { $0 + $1.size } - systemRows.reduce(0) { $0 + $1.size }
        systemRows.append(OtherDataRow(
            id: "rest", name: "macOS itself", detail: "Also virtual memory and places macOS lets no app read.",
            size: rest, path: nil))
        systemRows = systemRows.filter { $0.size > 0 }.sorted { $0.size > $1.size }
        groups.append(OtherDataGroup(kind: .system, size: systemRows.reduce(0) { $0 + $1.size }, rows: systemRows))
        return groups.filter { $0.size > 1_000_000 }.sorted { $0.size > $1.size }
    }

    private func group(_ kind: OtherDataGroup.Kind, _ folders: [DirNode], size: Int64, root: String?) -> OtherDataGroup {
        var rows = folders.flatMap { split($0) }.filter { remaining($0.folder) >= Self.smallestRow }
            .sorted { remaining($0.folder) > remaining($1.folder) }
            .prefix(Self.rowLimit)
            .map { folder, name in
                let culprit = narrow(folder)
                return OtherDataRow(
                    id: folder.path, name: name,
                    detail: culprit.path.hasPrefix(home + "/") ? "~" + culprit.path.dropFirst(home.count) : culprit.path,
                    size: remaining(folder), path: culprit.path)
            }
        let rest = size - rows.reduce(0) { $0 + $1.size }
        if rest > 1_000_000 {
            rows.append(OtherDataRow(
                id: "rest-" + kind.rawValue, name: rows.isEmpty ? "Small files and folders" : "Everything smaller",
                detail: "Many small things together.", size: rest, path: root))
        }
        return OtherDataGroup(kind: kind, size: size, rows: rows)
    }

    /// Folders that only hold other things say little by themselves, so their contents are shown instead.
    /// The name keeps the folder around it when that says whose it is, as in "Claude · vm_bundles".
    private func split(_ folder: DirNode, owner: String? = nil) -> [(folder: DirNode, name: String)] {
        let containers = [
            "Documents", "Desktop", "Downloads", "Movies", "Music", "Pictures", "Applications", "Library",
            "Library/Application Support", "Library/Containers", "Library/Group Containers", ".cache",
        ]
        let isContainer = containers.contains { folder.path == home + "/" + $0 || folder.path == "/" + $0 }
        let canSplit = remaining(folder) > Self.splitSize && !isPackage(folder.name) && narrow(folder) === folder
        let inside = folder.children.reduce(0) { $0 + remaining($1) }
        let ownName = ["/opt", "/usr/local"].contains(folder.path) ? folder.path
            : folder.name.hasSuffix(".app") ? String(folder.name.dropLast(4)) : folder.name
        let name = [owner, ownName].compactMap(\.self).joined(separator: " · ")
        guard isContainer || (canSplit && inside > remaining(folder) / 2) else { return [(folder, name)] }
        return folder.children.flatMap { split($0, owner: isContainer ? nil : folder.name) }
    }

    private func isPackage(_ name: String) -> Bool {
        ["app", "bundle", "framework", "photoslibrary", "musiclibrary", "tvlibrary", "fcpbundle"]
            .contains((name as NSString).pathExtension)
    }

    /// Follows the folder that holds nearly everything, to point at the real cause.
    private func narrow(_ folder: DirNode) -> DirNode {
        var current = folder
        while !isPackage(current.name), let largest = current.children.max(by: { remaining($0) < remaining($1) }),
              Double(remaining(largest)) > Double(remaining(current)) * 0.85,
              largest.name.range(of: "^[0-9A-Fa-f-]{20,}$", options: .regularExpression) == nil {
            current = largest
        }
        return current
    }
}
