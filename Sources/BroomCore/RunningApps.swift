import Darwin
import Foundation

/// What is running right now, background processes included.
///
/// The list of open apps that AppKit offers leaves out apps that run without a
/// window, such as a render started from a script. Those use their caches too.
public struct RunningApps: Sendable {
    /// Bundle ids and names of apps.
    private let apps: Set<String>
    /// Single words of those, in lower case.
    private let words: Set<String>
    /// Names of programs that are not part of an app.
    private let tools: Set<String>

    public init(apps: Set<String> = [], tools: Set<String> = []) {
        self.apps = apps
        self.tools = tools
        words = Set(apps.flatMap { $0.lowercased().split(whereSeparator: { $0 == " " || $0 == "." }).map(String.init) })
    }

    public static func current() -> RunningApps {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 256)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        var bundles: Set<String> = [], tools: Set<String> = []
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        for pid in pids.prefix(Int(max(0, count))) where pid != getpid() {
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { continue }
            let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if let end = path.range(of: ".app/") {
                bundles.insert(String(path[..<end.lowerBound]) + ".app")
            } else {
                tools.insert((path as NSString).lastPathComponent)
            }
        }
        let apps = bundles.compactMap(InstalledApps.app).flatMap { [$0.bundleID, $0.name] }
        return RunningApps(apps: Set(apps), tools: tools)
    }

    /// Whether `name` is, or belongs to, something that is running. Folder names are often only
    /// part of the whole: "Code" for Visual Studio Code, "Google" for com.google.Chrome.
    func includes(_ name: String) -> Bool {
        tools.contains(name) || words.contains(name.lowercased())
            || apps.contains { name == $0 || name.hasPrefix($0 + ".") }
    }

    /// Looks at the current state of things, so it can be asked again right before cleaning.
    public func isUsing(_ item: CleanupItem) -> Bool {
        if case .deleteSimulator = item.action {
            let state = FileManager.default.contents(atPath: item.path + "/device.plist").flatMap {
                try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
            }?["state"] as? Int
            return state == 3
        }
        if item.path.hasSuffix(".avd"), FileManager.default.fileExists(atPath: item.path + "/hardware-qemu.ini.lock") {
            return true
        }
        return item.owners.contains(where: includes)
    }
}
