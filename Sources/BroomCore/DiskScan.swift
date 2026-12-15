import Foundation

/// One complete look at this Mac: what to scan, and what to leave out without permission.
public enum DiskScan {
    public static func roots(home: String = NSHomeDirectory()) -> [String] {
        [home, "/Applications", "/Library", "/opt", "/usr/local", "/private/var", "/System/Library/AssetsV2", "/Users/Shared"]
            .filter { FileManager.default.fileExists(atPath: $0) }
    }

    public static func scanner(hasFullDiskAccess: Bool, home: String = NSHomeDirectory()) -> DirectoryScanner {
        var options = DirectoryScanner.Options()
        if !hasFullDiskAccess { options.skip = Permissions.protectedFolders(home: home) }
        return DirectoryScanner(options: options)
    }
}
