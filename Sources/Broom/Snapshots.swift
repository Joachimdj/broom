#if DEBUG
import AppKit
import BroomCore

/// Add `--demo` to use made-up items instead of a scan.
/// Debug builds started with `--snapshots <folder>` scan, save a picture of every screen and quit.
/// With "none" as the folder it only walks through the screens. Nothing is removed. It lets the interface be checked without clicking through it.
@MainActor
enum Snapshots {
    static func runIfAsked(_ model: AppModel) async {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--snapshots"), arguments.count > flag + 1 else { return }
        let folder = arguments[flag + 1]
        await save("01-start", to: folder)
        if arguments.contains("--demo") {
            await loadDemo(model)
        } else {
            model.startScan()
            try? await Task.sleep(for: .seconds(6))
            await save("02-scanning", to: folder)
            while model.phase == .scanning { try? await Task.sleep(for: .milliseconds(300)) }
        }
        await save("03-overview", to: folder)
        for category in CleanupCategory.allCases {
            model.screen = .category(category)
            await save("04-\(category.rawValue)", to: folder)
        }
        model.screen = .apps
        await save("05-apps", to: folder)
        model.selectedApp = model.apps.first { $0.app.name == "Docker" }?.id ?? model.apps.first?.id
        try? await Task.sleep(for: .seconds(2))
        await save("05-apps-detail", to: folder)
        model.screen = .explorer
        await save("06-explorer", to: folder)
        if let home = model.explorer.entries.first { model.explorer.open(home) }
        await save("07-explorer-home", to: folder)
        model.screen = .other
        await save("07-other", to: folder)
        if let path = model.otherData.first(where: { $0.kind == .files })?.rows.first?.path { model.show(path) }
        await save("07-other-opened", to: folder)
        model.screen = .trash
        await save("08-trash", to: folder)
        model.screen = .overview
        let simulators = model.category(.developer)?.sections.flatMap(\.items).filter(\.item.isPermanent).prefix(2) ?? []
        model.askToClean(model.categories.flatMap(\.selectedItems) + simulators.map(\.item))
        await save("09-confirm", to: folder)
        model.request = nil
        NSApp.appearance = NSAppearance(named: .aqua)
        NSApp.windows.first { $0.isVisible }?.setContentSize(NSSize(width: 900, height: 600))
        await save("10-light-small", to: folder)
        model.screen = .category(.developer)
        await save("11-light-small-list", to: folder)
        NSApp.terminate(nil)
    }

    private static func demoItem(_ index: Int, _ category: CleanupCategory) -> CleanupItem {
        let isRuntime = category == .developer && index % 5 == 0
        let size = Int64(400 - index) * 5_000_000
        return CleanupItem(
            title: "Example \(index)", detail: "Made up for a demo.", path: "/nowhere/\(category.rawValue)/\(index).zip",
            size: size, category: category, group: "Group \(index % 3)", safety: index % 4 == 0 ? .safe : .review,
            action: isRuntime ? .deleteRuntime(id: "demo") : nil, modified: .now)
    }

    private static func loadDemo(_ model: AppModel) async {
        var items: [CleanupCategory: [CleanupItem]] = [:]
        for category in CleanupCategory.allCases {
            items[category] = (1...300).map { demoItem($0, category) }
        }
        model.show(items)
        if let scan = await DirectoryScanner().scan(["/usr/share", "/Library/Fonts"]) {
            model.explorer.load(scan, usedSpace: scan.totalSize)
        }
    }

    private static func save(_ name: String, to folder: String) async {
        FileHandle.standardError.write(Data("screen \(name)\n".utf8))
        try? await Task.sleep(for: .seconds(1))
        guard folder != "none" else { return }
        guard let main = NSApp.windows.first(where: { $0.isVisible && $0.sheetParent == nil }),
              let view = (main.attachedSheet ?? main).contentView?.superview,
              let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }
}
#endif
