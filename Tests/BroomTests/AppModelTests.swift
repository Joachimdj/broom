import BroomCore
import Foundation
import Testing
@testable import Broom

@MainActor @Suite struct AppModelTests {
    let base: String
    let model: AppModel

    init() throws {
        let path = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "broom-model-" + UUID().uuidString).path
        try FileManager.default.createDirectory(atPath: path + "/home/Documents", withIntermediateDirectories: true)
        let resolved = realpath(path, nil)!
        defer { free(resolved) }
        let base = String(cString: resolved)
        self.base = base
        let safety = SafetyGuard(home: base + "/home", ownBundle: "/nowhere")
        let cleaner = Cleaner(safety: safety, moveToTrash: { url in
            let target = URL(fileURLWithPath: base + "/" + UUID().uuidString)
            try FileManager.default.moveItem(at: url, to: target)
            return target
        }, simctl: { _ in })
        model = AppModel(cleaner: cleaner, safety: safety, store: HistoryStore(home: base + "/home"), currentlyRunning: {
            RunningApps(apps: ["org.maker.draw"])
        })
    }

    private func item(_ name: String, size: Int64, safety: Safety = .review) throws -> CleanupItem {
        let path = base + "/home/Documents/" + name
        try Data([1]).write(to: URL(fileURLWithPath: path))
        return CleanupItem(title: name, detail: "", path: path, size: size, category: .largeFiles, safety: safety)
    }

    @Test func selectionAddsUp() throws {
        model.show([.largeFiles: [
            try item("safe", size: 5, safety: .safe), try item("review", size: 7), try item("manual", size: 100, safety: .manual),
        ]])
        let category = try #require(model.category(.largeFiles))
        #expect(model.selectedSize == 5)
        #expect(category.removableSize == 12 && category.manualSize == 100)
        category.selectVisible(true)
        #expect(model.selectedSize == 12 && model.selectedCount == 2, "manual items are never selected")
        category.query = "safe"
        category.selectVisible(false)
        #expect(model.selectedSize == 7, "only visible rows change")
        category.selectRecommended()
        #expect(model.selectedSize == 5)
    }

    @Test func cleanAndUndo() async throws {
        let first = try item("first", size: 5, safety: .safe)
        model.show([.largeFiles: [first, try item("second", size: 7)]])
        model.askToCleanSelection()
        let request = try #require(model.request)
        #expect(request.items == [first])
        await model.perform(request)

        let outcome = try #require(model.outcome)
        #expect(outcome.report.trashedBytes == 5)
        #expect(!FileManager.default.fileExists(atPath: first.path))
        #expect(model.category(.largeFiles)?.itemCount == 1)
        #expect(HistoryStore(home: base + "/home").load().count == 1)

        await model.restore(outcome.report.records, of: outcome.items)
        #expect(FileManager.default.fileExists(atPath: first.path))
        #expect(model.category(.largeFiles)?.itemCount == 2)
        #expect(model.selectedCount == 0, "restored items must not be ticked")
        #expect(model.history.isEmpty && model.message == nil)
    }

    @Test func removingAFolderDropsTheItemsInside() async throws {
        let folder = base + "/home/Documents/folder"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let inside = try item("folder/inside", size: 5), outside = try item("outside", size: 7)
        model.show([.largeFiles: [inside, outside]])
        await model.perform(CleanRequest([CleanupItem(
            title: "folder", detail: "", path: folder, size: 5, category: .largeFiles, safety: .review)], running: RunningApps()))
        #expect(model.category(.largeFiles)?.allItems.map(\.title) == ["outside"])
    }

    @Test func explorerJumpsToAFolder() async throws {
        _ = try item("file", size: 1)
        let deep = base + "/home/Documents/a/b"
        try FileManager.default.createDirectory(atPath: deep, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 3_000_000).write(to: URL(fileURLWithPath: deep + "/data"))
        let scan = try #require(await DirectoryScanner().scan([base + "/home"]))
        model.explorer.load(scan, usedSpace: scan.totalSize)
        model.explorer.open(path: deep)
        #expect(model.explorer.trail.map(\.id) == ["", "/Documents", "/Documents/a", "/Documents/a/b"].map { base + "/home" + $0 })
    }

    /// The app may have been started after the scan.
    @Test func leavesOutWhatStartedSinceTheScan() async throws {
        let free = try item("free", size: 5, safety: .safe)
        let path = base + "/home/Documents/busy"
        try Data([1]).write(to: URL(fileURLWithPath: path))
        let busy = CleanupItem(
            title: "busy", detail: "", path: path, size: 9, category: .largeFiles, safety: .safe, owners: ["org.maker.draw"])
        #expect(!busy.isInUse)
        model.show([.largeFiles: [free, busy]])
        model.askToCleanSelection()
        let request = try #require(model.request)
        #expect(request.items.map(\.title) == ["free"])
        #expect(request.inUse.map(\.title) == ["busy"])
        await model.perform(request)
        #expect(FileManager.default.fileExists(atPath: path))
    }

    @Test func manualItemsAreNeverCleaned() throws {
        model.askToClean([try item("manual", size: 1, safety: .manual)])
        #expect(model.request == nil)
    }
}
