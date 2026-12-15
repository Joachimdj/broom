import AppKit
import BroomCore

@main
enum Launcher {
    static func main() async {
        if CommandLine.arguments.contains("--report") {
            await printReport()
        } else if CommandLine.arguments.contains("--trash-test") {
            testTrash()
        } else {
            BroomApp.main()
        }
    }

    /// Moves a file of its own to the Trash and back, to see what works with the permissions Broom has.
    private static func testTrash() {
        let path = NSHomeDirectory() + "/broom-test-\(UUID().uuidString).bin"
        FileManager.default.createFile(atPath: path, contents: Data([1]))
        let cleaner = Cleaner()
        let item = CleanupItem(title: "Test", detail: "", path: path, size: 1, category: .largeFiles, safety: .review)
        let report = cleaner.clean([item])
        print("Full Disk Access: \(Permissions.hasFullDiskAccess() ? "yes" : "no")")
        print("Move to Trash: \(report.failures.first?.reason ?? "works")")
        for record in report.records {
            do {
                try cleaner.restore(record)
                print("Put back: works")
            } catch {
                print("Put back: \(error.localizedDescription)")
            }
        }
        try? FileManager.default.removeItem(atPath: path)
    }

    /// Prints what the app would suggest, without changing anything.
    private static func printReport() async {
        let access = Permissions.hasFullDiskAccess()
        guard let scan = await DiskScan.scanner(hasFullDiskAccess: access).scan(DiskScan.roots()) else { return }
        func text(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }
        print("Full Disk Access: \(access ? "yes" : "no")")
        print("\(scan.fileCount.formatted()) files, \(text(scan.totalSize)), \(scan.duration.formatted(.number.precision(.fractionLength(1)))) s, \(scan.unreadable.count) unreadable folders")
        for root in scan.roots { print("  \(text(root.size))  \(root.path)") }
        if let flag = CommandLine.arguments.firstIndex(of: "--folder"), CommandLine.arguments.count > flag + 1 {
            for child in scan.children(of: CommandLine.arguments[flag + 1]).prefix(20) { print("    \(text(child.size))  \(child.name)") }
        }
        var analyzer = Analyzer(scan: scan, apps: InstalledApps.load(), running: .current(), runtimes: Simctl.runtimes(), isKnownToSystem: {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
        })
        let result = analyzer.analyze()
        let groups = OtherData.groups(
            scan: scan, items: result.values.flatMap { $0 }, usedSpace: DiskUsage.volume()?.used ?? 0,
            trashSize: scan.size(of: TrashCan.path()))
        print("\nOther data: \(text(groups.reduce(0) { $0 + $1.size }))")
        for group in groups {
            print("  \(group.title): \(text(group.size))")
            for row in group.rows { print("    \(text(row.size))  \(row.name)  — \(row.detail)") }
        }
        let safety = SafetyGuard()
        for item in result.values.joined() {
            guard case .trash(let paths) = item.action else { continue }
            for path in paths {
                if let reason = safety.refusal(for: path) { print("Would be refused: \(path). \(reason)") }
            }
        }
        for category in CleanupCategory.allCases {
            let items = result[category] ?? []
            print("\n\(category.title): \(items.count) items, \(text(items.reduce(0) { $0 + $1.size }))")
            for item in items.prefix(CommandLine.arguments.contains("--all") ? 500 : 12) {
                let advice = switch item.safety { case .safe: "safe  "; case .review: "review"; case .manual: "manual" }
                print("  \(item.isInUse ? "in use" : advice)  \(text(item.size))  \(item.title)  — \(item.detail)")
            }
        }
    }
}
