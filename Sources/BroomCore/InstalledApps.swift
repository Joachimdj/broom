import CoreServices
import Foundation

public struct InstalledApp: Identifiable, Hashable, Sendable {
    public let path: String
    public let bundleID: String
    public let name: String
    public let version: String

    public var id: String { path }

    public init(path: String, bundleID: String, name: String, version: String = "") {
        self.path = path
        self.bundleID = bundleID
        self.name = name
        self.version = version
    }
}

/// A folder or file an app keeps outside its own bundle.
public struct AppSupportFile: Identifiable, Hashable, Sendable {
    public let path: String
    public let size: Int64
    public var id: String { path }
}

public enum InstalledApps {
    /// Apps the user can remove, and built-in ones that only serve to recognise their data.
    public static func load(home: String = NSHomeDirectory()) -> [InstalledApp] {
        let folders = ["/Applications", home + "/Applications", "/System/Applications", "/System/Library/CoreServices"]
        return folders.flatMap { apps(in: $0, depth: 3) }
    }

    static func apps(in folder: String, depth: Int) -> [InstalledApp] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return [] }
        return names.filter { !$0.hasPrefix(".") }.flatMap { name -> [InstalledApp] in
            let path = folder + "/" + name
            if name.hasSuffix(".app") { return app(at: path).map { [$0] } ?? [] }
            guard depth > 1, !name.contains(".") else { return [] }
            return apps(in: path, depth: depth - 1)
        }
    }

    static func app(at path: String) -> InstalledApp? {
        guard let data = FileManager.default.contents(atPath: path + "/Contents/Info.plist"),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let bundleID = info["CFBundleIdentifier"] as? String else { return nil }
        return InstalledApp(
            path: path, bundleID: bundleID,
            name: ((path as NSString).lastPathComponent as NSString).deletingPathExtension,
            version: info["CFBundleShortVersionString"] as? String ?? "")
    }

    /// When Spotlight last saw the user open the file or app.
    public static func lastUsed(_ path: String) -> Date? {
        guard let item = MDItemCreate(nil, path as CFString) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }

    /// Finds what `app` stores in the Library. Only exact names count, so a
    /// sibling app such as a beta version keeps its data.
    public static func supportFiles(
        for app: InstalledApp, allApps: [InstalledApp], home: String = NSHomeDirectory()
    ) -> [AppSupportFile] {
        let otherIDs = allApps.filter { $0.bundleID != app.bundleID }.map(\.bundleID)
        let places = [
            "Application Support", "Caches", "Containers", "HTTPStorages", "Logs", "Preferences",
            "Saved Application State", "WebKit", "LaunchAgents", "Application Scripts",
        ]
        // Two apps can share a display name; then the name does not prove ownership.
        let nameIsUnique = allApps.filter { $0.name == app.name }.count == 1
        var found: [AppSupportFile] = []
        for place in places {
            let folder = home + "/Library/" + place
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] {
                let matchesID = name == app.bundleID || name.hasPrefix(app.bundleID + ".")
                let belongsToOther = otherIDs.contains {
                    $0.count > app.bundleID.count && (name == $0 || name.hasPrefix($0 + "."))
                }
                let matchesName = nameIsUnique && name == app.name
                guard (matchesID && !belongsToOther) || matchesName else { continue }
                let path = folder + "/" + name
                found.append(AppSupportFile(path: path, size: DiskUsage.size(of: path)))
            }
        }
        return found.sorted { $0.size > $1.size }
    }
}

public enum DiskUsage {
    /// Measures one file or folder that is not part of the main scan.
    public static func size(of path: String) -> Int64 {
        var info = stat()
        guard lstat(path, &info) == 0 else { return 0 }
        guard info.st_mode & S_IFMT == S_IFDIR else { return Int64(info.st_blocks) * 512 }
        return DirectoryScanner().run([path])?.totalSize ?? 0
    }

    public struct Volume: Equatable, Sendable {
        public let total: Int64
        public let free: Int64
        public var used: Int64 { total - free }

        public init(total: Int64, free: Int64) {
            self.total = total
            self.free = free
        }
    }

    /// `free` is what is really empty, without space macOS might reclaim later.
    public static func volume(at path: String = NSHomeDirectory()) -> Volume? {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return nil }
        let block = Int64(info.f_bsize)
        return Volume(total: Int64(info.f_blocks) * block, free: Int64(info.f_bavail) * block)
    }
}

public enum Permissions {
    /// Only a process with Full Disk Access can open the privacy database.
    public static func hasFullDiskAccess(home: String = NSHomeDirectory()) -> Bool {
        let fd = open(home + "/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
        guard fd >= 0 else { return false }
        close(fd)
        return true
    }

    /// Folders that would be refused, or raise one prompt after another, without Full Disk Access.
    public static func protectedFolders(home: String = NSHomeDirectory()) -> Set<String> {
        Set([
            ".Trash", "Library/Application Support/AddressBook", "Library/Application Support/CallHistoryDB",
            "Library/Application Support/CloudDocs", "Library/Application Support/FileProvider",
            "Library/Application Support/Knowledge", "Library/Application Support/MobileSync",
            "Library/Application Support/com.apple.TCC", "Library/Biome", "Library/Calendars",
            "Library/CloudStorage", "Library/Containers", "Library/Cookies", "Library/Daemon Containers",
            "Library/Group Containers", "Library/HomeKit", "Library/Mail", "Library/Messages",
            "Library/Mobile Documents", "Library/Reminders", "Library/Safari", "Library/Suggestions",
            "Music/Music", "Pictures/Photos Library.photoslibrary",
        ].map { home + "/" + $0 })
    }
}
