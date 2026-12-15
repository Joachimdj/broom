import AppKit
import BroomCore
import Observation

enum Screen: Hashable {
    case overview, category(CleanupCategory), apps, explorer, other, trash
}

struct AppEntry: Identifiable, Hashable {
    let app: InstalledApp
    let size: Int64
    let lastUsed: Date?
    var id: String { app.id }
}

/// Something the user is asked to confirm.
struct CleanRequest: Identifiable {
    let id = UUID()
    let items: [CleanupItem]
    /// Left out, because the app that uses them is running.
    let inUse: [CleanupItem]

    init(_ items: [CleanupItem], running: RunningApps) {
        let checked = items.filter(\.isRemovable).map { $0.checked(against: running) }
        self.items = checked.filter { !$0.isInUse }
        inUse = checked.filter(\.isInUse)
    }

    var trashItems: [CleanupItem] { items.filter { !$0.isPermanent } }
    var permanentItems: [CleanupItem] { items.filter(\.isPermanent) }
    var size: Int64 { items.reduce(0) { $0 + $1.size } }
}

struct CleanOutcome: Identifiable {
    let id = UUID()
    let items: [CleanupItem]
    let report: CleanReport
}

/// Changes many times a second, so it lives apart from the rest.
@MainActor @Observable
final class ProgressModel {
    var fraction = 0.0
    var count = 0
    var detail = ""
}

@MainActor @Observable
final class AppModel {
    enum Phase { case idle, scanning, ready }

    private(set) var phase = Phase.idle
    private(set) var isCleaning = false
    private(set) var volume = DiskUsage.volume()
    private(set) var hasFullDiskAccess = Permissions.hasFullDiskAccess()
    private(set) var categories: [CategoryModel] = []
    private(set) var apps: [AppEntry] = []
    private(set) var history: [TrashRecord] = []
    private(set) var trashSize: Int64?
    private(set) var otherData: [OtherDataGroup] = []

    var screen: Screen? = .overview
    var selectedApp: String?
    var request: CleanRequest?
    var outcome: CleanOutcome?
    var message: String?

    let progress = ProgressModel()
    let explorer = ExplorerModel()

    @ObservationIgnored private var allApps: [InstalledApp] = []
    @ObservationIgnored private var removed: [String: Int64] = [:]
    @ObservationIgnored private var scan: ScanResult?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    private let cleaner: Cleaner
    private let safety: SafetyGuard
    private let store: HistoryStore

    private let currentlyRunning: () -> RunningApps

    init(
        cleaner: Cleaner = Cleaner(), safety: SafetyGuard = SafetyGuard(), store: HistoryStore = HistoryStore(),
        currentlyRunning: @escaping () -> RunningApps = RunningApps.current
    ) {
        self.currentlyRunning = currentlyRunning
        self.cleaner = cleaner
        self.safety = safety
        self.store = store
        history = store.load()
        Task { await updateTrashSize() }
    }

    var selectedSize: Int64 { categories.reduce(0) { $0 + $1.selectedSize } }
    var selectedCount: Int { categories.reduce(0) { $0 + $1.selectedCount } }
    var removableSize: Int64 { categories.reduce(0) { $0 + $1.removableSize } }
    var manualSize: Int64 { categories.reduce(0) { $0 + $1.manualSize } }

    func category(_ category: CleanupCategory) -> CategoryModel? {
        categories.first { $0.category == category }
    }

    // MARK: - Scanning

    func startScan() {
        guard phase != .scanning, !isCleaning else { return }
        let previous = phase
        phase = .scanning
        progress.fraction = 0
        progress.count = 0
        progress.detail = ""
        scanTask = Task {
            phase = await runScan() ? .ready : previous
        }
    }

    func cancelScan() { scanTask?.cancel() }

    private func runScan() async -> Bool {
        hasFullDiskAccess = Permissions.hasFullDiskAccess()
        volume = DiskUsage.volume()
        let used = volume?.used ?? 0
        let scanner = DiskScan.scanner(hasFullDiskAccess: hasFullDiskAccess)
        let polling = Task {
            while !Task.isCancelled {
                let now = scanner.snapshot()
                progress.count = now.files
                progress.detail = now.currentPath
                progress.fraction = used > 0 ? min(0.97, Double(now.bytes) / Double(used)) : 0
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
        defer { polling.cancel() }
        guard let scan = await scanner.scan(DiskScan.roots()) else { return false }
        polling.cancel()
        progress.detail = "Sorting the results…"
        progress.fraction = 0.98

        let safety = safety
        let found = await Task.detached(priority: .userInitiated) {
            let installed = InstalledApps.load()
            var analyzer = Analyzer(
                scan: scan, apps: installed, running: .current(), runtimes: Simctl.runtimes(),
                isKnownToSystem: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil })
            let items = analyzer.analyze()
            let entries = installed.filter { !$0.path.hasPrefix("/System/") && safety.refusal(for: $0.path) == nil }
                .map { app in
                    AppEntry(
                        app: app, size: scan.node(at: app.path)?.size ?? DiskUsage.size(of: app.path),
                        lastUsed: InstalledApps.lastUsed(app.path))
                }
                .sorted { $0.size > $1.size }
            return (items, installed, entries)
        }.value
        guard !Task.isCancelled else { return false }

        show(found.0)
        allApps = found.1
        apps = found.2
        removed = [:]
        self.scan = scan
        explorer.load(scan, usedSpace: used)
        await updateOtherData()
        return true
    }

    func show(_ items: [CleanupCategory: [CleanupItem]]) {
        categories = CleanupCategory.allCases.compactMap { category in
            items[category].map { CategoryModel(category, items: $0) }
        }
    }

    func isRunning(_ app: InstalledApp) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
    }

    func supportFiles(for app: InstalledApp) async -> [AppSupportFile] {
        let all = allApps, safety = safety
        return await Task.detached(priority: .userInitiated) {
            InstalledApps.supportFiles(for: app, allApps: all).filter { safety.refusal(for: $0.path) == nil }
        }.value
    }

    // MARK: - Cleaning

    /// Looks again at what is running, because the scan may be old by now.
    func askToClean(_ items: [CleanupItem]) {
        let new = CleanRequest(items, running: currentlyRunning())
        if !new.items.isEmpty || !new.inUse.isEmpty { request = new }
    }

    func askToCleanSelection() { askToClean(categories.flatMap(\.selectedItems)) }

    func refusal(for path: String) -> String? { safety.refusal(for: path) }

    func perform(_ request: CleanRequest) async {
        self.request = nil
        guard !isCleaning, !request.items.isEmpty else { return }
        isCleaning = true
        let items = request.items, cleaner = cleaner, progress = progress
        progress.fraction = 0
        let report = await Task.detached(priority: .userInitiated) {
            cleaner.clean(items) { done, title in
                Task { @MainActor in
                    progress.fraction = Double(done) / Double(items.count)
                    progress.detail = title
                }
            }
        }.value
        let gone = report.records.map(\.original)
        for category in categories { category.remove(report.cleanedItems, insideOf: gone) }
        for record in report.records { removed[record.original] = record.size }
        for item in items where item.isPermanent && report.cleanedItems.contains(item.id) && item.id == item.path {
            removed[item.path] = item.size
        }
        explorer.update(removed: removed)
        apps.removeAll { removed[$0.app.path] != nil }
        remember(report.records + history)
        isCleaning = false
        refreshSpace()
        outcome = CleanOutcome(items: items, report: report)
    }

    /// Puts trashed things back where they were.
    func restore(_ records: [TrashRecord], of items: [CleanupItem] = []) async {
        let cleaner = cleaner
        let failures = await Task.detached(priority: .userInitiated) {
            records.reduce(into: [UUID: String]()) { failures, record in
                do { try cleaner.restore(record) } catch { failures[record.id] = error.localizedDescription }
            }
        }.value
        let restored = records.filter { failures[$0.id] == nil }
        for record in restored { removed[record.original] = nil }
        let ids = Set(restored.map(\.id))
        remember(history.filter { !ids.contains($0.id) })
        explorer.update(removed: removed)

        let failedPaths = Set(records.filter { failures[$0.id] != nil }.map(\.original))
        let whole = items.filter { item in
            if case .trash(let paths) = item.action { failedPaths.isDisjoint(with: paths) } else { false }
        }
        for category in categories { category.insert(whole.filter { $0.category == category.category }) }
        refreshSpace()
        if let first = failures.first, let record = records.first(where: { $0.id == first.key }) {
            let more = failures.count > 1 ? " and \(failures.count - 1) more" : ""
            message = "“\((record.original as NSString).lastPathComponent)”\(more) could not be put back. \(first.value)"
        }
    }

    func emptyTrash() async {
        isCleaning = true
        let failures = await Task.detached(priority: .userInitiated) { try? TrashCan.empty() }.value
        isCleaning = false
        outcome = nil
        if let failures {
            if let first = failures.first { message = "\(failures.count.counted("thing")) could not be deleted. \(first.reason)" }
        } else {
            message = "Without Full Disk Access, Broom cannot empty the Trash itself. Use Empty in the Finder window that just opened."
            openTrash()
        }
        history = store.load()
        refreshSpace()
    }

    func openTrash() { NSWorkspace.shared.open(URL(fileURLWithPath: TrashCan.path())) }

    private func remember(_ records: [TrashRecord]) {
        history = records
        do { try store.save(records) } catch {
            message = "The undo list could not be saved. \(error.localizedDescription)"
        }
    }

    func refreshSpace() {
        volume = DiskUsage.volume()
        Task { await updateOtherData() }
    }

    /// Apps have a screen of their own, everything else opens in the explorer.
    func show(_ path: String) {
        if apps.contains(where: { $0.id == path }) {
            selectedApp = path
            screen = .apps
        } else {
            showInExplorer(path)
        }
    }

    private func showInExplorer(_ path: String) {
        explorer.open(path: path)
        screen = .explorer
    }

    private func updateTrashSize() async {
        guard hasFullDiskAccess else { return }
        trashSize = await Task.detached { DiskUsage.size(of: TrashCan.path()) }.value
    }

    private func updateOtherData() async {
        await updateTrashSize()
        guard let scan, let used = volume?.used else { return }
        let items = categories.flatMap(\.allItems), removed = removed
        // Without access to the Trash, Broom still knows what it put there itself.
        let trash = trashSize ?? history.reduce(0) { $0 + $1.size }
        otherData = await Task.detached(priority: .userInitiated) {
            OtherData.groups(scan: scan, items: items, removed: removed, usedSpace: used, trashSize: trash)
        }.value
    }
}

#if DEBUG
extension AppModel {
    /// Shows invented results, as if a scan had just finished.
    func showDemo() {
        show(DemoData.items)
        volume = DemoData.volume
        hasFullDiskAccess = true
        phase = .ready
    }
}
#endif
