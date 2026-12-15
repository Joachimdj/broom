import Foundation

/// The last check before anything is removed. Every path goes through here,
/// whichever screen it came from.
public struct SafetyGuard: Sendable {
    let home: String
    let ownBundle: String
    let userCache: String?

    /// Nothing at or below these may be touched.
    private static let lockedTrees = [
        ".ssh", ".gnupg", ".aws", ".kube", ".Trash",
        "Library/Accounts", "Library/Calendars", "Library/CloudStorage", "Library/Contacts",
        "Library/Cookies", "Library/IdentityServices", "Library/Keychains", "Library/Mail",
        "Library/Messages", "Library/Mobile Documents", "Library/Reminders", "Library/Safari",
        "Library/Application Support/AddressBook", "Library/Application Support/CloudDocs",
        "Library/Application Support/com.apple.TCC", "Library/Application Support/Broom",
    ]

    /// These may be tidied inside, but not removed themselves.
    private static let lockedFolders = [
        "Applications", "Desktop", "Documents", "Downloads", "Library", "Movies", "Music",
        "Pictures", "Public", ".config", ".local", ".cache", ".claude",
        "Library/Application Support/MobileSync/Backup",
    ]

    private static let lockedLibraries = [".photoslibrary", ".musiclibrary", ".tvlibrary"]

    public init(
        home: String = NSHomeDirectory(), ownBundle: String = Bundle.main.bundlePath,
        userCache: String? = UserCache.path
    ) {
        self.home = home
        self.userCache = userCache
        self.ownBundle = ownBundle
    }

    /// Returns why `path` must not be removed, or nil when it may be.
    public func refusal(for path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        guard path.hasPrefix("/"), !parts.isEmpty,
              !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            return "This is not a complete path."
        }
        let parent = (path as NSString).deletingLastPathComponent
        guard let resolved = Self.realPath(parent) else { return "It no longer exists." }
        guard resolved == parent else { return "It is reached through a link to another folder." }
        if contains(path, ownBundle) || path == ownBundle { return "Broom is running from here." }

        if path.hasPrefix("/Applications/") {
            return parts.count <= 3 && path.hasSuffix(".app") ? nil : "Only whole apps can be removed from Applications."
        }
        if let userCache, parent == userCache {
            return path.hasPrefix(userCache + "/com.apple.") ? "It belongs to macOS." : nil
        }
        guard path.hasPrefix(home + "/") else { return "It is outside your home folder." }

        if parts.contains(where: { part in Self.lockedLibraries.contains { part.hasSuffix($0) } }) {
            return "It belongs to a photo, music or TV library. Use that app to clean it up."
        }
        for tree in Self.lockedTrees.map({ home + "/" + $0 })
        where path == tree || contains(tree, path) || contains(path, tree) {
            return "It holds private or system data."
        }
        for folder in Self.lockedFolders.map({ home + "/" + $0 }) where path == folder || contains(path, folder) {
            return "macOS or your apps expect this folder to exist."
        }
        let relative = path.dropFirst(home.count + 1).split(separator: "/")
        if relative.first == "Library" {
            if relative.count == 2 { return "macOS or your apps expect this folder to exist." }
            if relative.count > 2, relative[1] != "Developer", relative[2].hasPrefix("com.apple.") {
                return "It belongs to macOS."
            }
        }
        return nil
    }

    private func contains(_ folder: String, _ path: String) -> Bool { path.hasPrefix(folder + "/") }

    static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
