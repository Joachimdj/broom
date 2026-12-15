import Foundation

public enum CleanupCategory: String, CaseIterable, Identifiable, Sendable {
    case caches, logs, developer, projects, models, downloads, largeFiles, leftovers, backups

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .caches: "App Caches"
        case .logs: "Logs"
        case .developer: "Developer Tools"
        case .projects: "Project Build Files"
        case .models: "AI Models"
        case .downloads: "Downloads"
        case .largeFiles: "Large Files"
        case .leftovers: "App Leftovers"
        case .backups: "Device Backups"
        }
    }

    public var symbol: String {
        switch self {
        case .caches: "internaldrive"
        case .logs: "doc.plaintext"
        case .developer: "hammer"
        case .projects: "shippingbox"
        case .models: "brain"
        case .downloads: "arrow.down.circle"
        case .largeFiles: "doc.viewfinder"
        case .leftovers: "puzzlepiece.extension"
        case .backups: "iphone"
        }
    }

    public var summary: String {
        switch self {
        case .caches: "Temporary files that apps create again when they need them."
        case .logs: "Old activity and crash logs. Only useful when you are chasing a problem."
        case .developer: "Build results, simulators, emulators and package downloads."
        case .projects: "Dependencies and build output inside your projects. You can build them again."
        case .models: "Downloaded models. You can download them again, but they are big."
        case .downloads: "The biggest things in your Downloads folder."
        case .largeFiles: "Files over 100 MB in the rest of your home folder."
        case .leftovers: "Data from apps that no longer seem to be installed."
        case .backups: "Backups of iPhones and iPads stored on this Mac."
        }
    }
}

public enum Safety: Int, Sendable {
    /// Comes back by itself when it is needed.
    case safe
    /// The user has to decide.
    case review
    /// Another tool has to remove it.
    case manual
}

public enum CleanupAction: Hashable, Sendable {
    case trash([String])
    /// Trashes the app first, and its data only if that worked.
    case uninstall(app: String, data: [String])
    /// Removes a simulator with Apple's own tool. This does not go to the Trash.
    case deleteSimulator(udid: String)
    /// Removes a simulator system image, also for good.
    case deleteRuntime(id: String)
    /// Shown for information, with a command the user can run.
    case manual(command: String?)
}

public struct CleanupItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    /// The place to show in Finder.
    public let path: String
    public let size: Int64
    public let category: CleanupCategory
    public let group: String
    public let safety: Safety
    public let action: CleanupAction
    public let modified: Date?
    /// Names or bundle ids of the programs that use it.
    public let owners: [String]
    /// One of the owners was running at the last check.
    public private(set) var isInUse = false

    public init(
        title: String, detail: String, path: String, size: Int64, category: CleanupCategory,
        group: String = "", safety: Safety, action: CleanupAction? = nil, modified: Date? = nil,
        owners: [String] = [], id: String? = nil
    ) {
        self.id = id ?? path
        self.title = title
        self.detail = detail
        self.path = path
        self.size = size
        self.category = category
        self.group = group
        self.safety = safety
        self.action = action ?? .trash([path])
        self.modified = modified
        self.owners = owners
    }

    public func checked(against running: RunningApps) -> CleanupItem {
        var copy = self
        copy.isInUse = running.isUsing(self)
        return copy
    }

    public var isRemovable: Bool { safety != .manual }
    public var isSelectedByDefault: Bool { safety == .safe && !isInUse }
    public var isPermanent: Bool {
        switch action {
        case .deleteSimulator, .deleteRuntime: true
        case .trash, .uninstall, .manual: false
        }
    }
}
