import Foundation
import Testing
@testable import BroomCore

@Suite struct ScannerTests {
    @Test func addsUpNestedFolders() throws {
        let fixture = try Fixture()
        try fixture.file("a/one.bin", megabytes: 3)
        try fixture.file("a/b/c/two.bin", megabytes: 12)
        try fixture.file("small/note.txt")
        let scan = try fixture.scan()

        #expect(scan.fileCount == 3)
        #expect((15_000_000...15_200_000).contains(scan.totalSize))
        #expect((12_000_000...12_100_000).contains(scan.size(of: fixture.path("a/b"))))
        #expect(scan.node(at: fixture.path("a/b/c"))?.files.map(\.name) == ["two.bin"])
        #expect(scan.node(at: fixture.path("small")) == nil, "small folders count, but are not listed")
    }

    @Test func matchesDu() throws {
        let fixture = try Fixture()
        for index in 0..<300 { try fixture.file("many/\(index % 17)/\(index % 5)/\(index).txt") }
        try fixture.file("many/big.bin", megabytes: 5)
        let du = Process()
        du.executableURL = URL(fileURLWithPath: "/usr/bin/du")
        du.arguments = ["-sk", fixture.home]
        let output = Pipe()
        du.standardOutput = output
        try du.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let expected = Int64(text.prefix { $0.isNumber })! * 1024
        #expect(abs(try fixture.scan().totalSize - expected) < 10_000)
    }

    @Test func countsHardLinksOnceAndIgnoresSymlinks() throws {
        let fixture = try Fixture()
        let original = try fixture.file("one/data.bin", megabytes: 20)
        try FileManager.default.createDirectory(atPath: fixture.path("two"), withIntermediateDirectories: true)
        try FileManager.default.linkItem(atPath: original, toPath: fixture.path("two/data.bin"))
        try FileManager.default.createSymbolicLink(atPath: fixture.path("three"), withDestinationPath: fixture.path("one"))
        #expect((20_000_000...20_100_000).contains(try fixture.scan().totalSize))
    }

    @Test func skipsAndReportsUnreadable() throws {
        let fixture = try Fixture()
        try fixture.file("skipped/data.bin", megabytes: 4)
        try fixture.file("locked/data.bin", megabytes: 4)
        chmod(fixture.path("locked"), 0)
        defer { chmod(fixture.path("locked"), 0o755) }
        let scan = try fixture.scan(skip: [fixture.path("skipped")])
        #expect(scan.totalSize < 1_000_000)
        #expect(scan.unreadable == [fixture.path("locked")])
    }
}

@Suite struct SafetyTests {
    @Test(arguments: [
        "", "Documents", "Library", "Library/Caches", "Library/Application Support", ".ssh/id_ed25519",
        "Library/Keychains/login.keychain-db", "Library/Mobile Documents/notes", "Pictures/Photos Library.photoslibrary",
        "Pictures/Photos Library.photoslibrary/originals/a.heic", "Library/Application Support/com.apple.sharedfilelist",
        "Library/Caches/com.apple.Safari", ".cache", "Documents/../Library", "Documents/./x", ".Trash/x",
    ])
    func refuses(relative: String) throws {
        let fixture = try Fixture()
        for folder in [
            "Documents", "Library/Caches", "Library/Application Support", "Library/Keychains", ".ssh", ".Trash",
            "Library/Mobile Documents", "Pictures/Photos Library.photoslibrary/originals",
        ] {
            try FileManager.default.createDirectory(atPath: fixture.path(folder), withIntermediateDirectories: true)
        }
        let path = relative.isEmpty ? fixture.home : fixture.path(relative)
        #expect(SafetyGuard(home: fixture.home, ownBundle: "/nowhere").refusal(for: path) != nil)
    }

    @Test(arguments: ["/", "/System/Library", "/usr/bin/ls", "/Applications", "/Library/Caches", "relative", "/Applications/Xcode.app/Contents"])
    func refusesOutsideHome(path: String) throws {
        let fixture = try Fixture()
        #expect(SafetyGuard(home: fixture.home, ownBundle: "/nowhere").refusal(for: path) != nil)
    }

    @Test func refusesPathsBehindLinks() throws {
        let fixture = try Fixture()
        try fixture.file("real/keep.txt")
        try FileManager.default.createSymbolicLink(atPath: fixture.path("link"), withDestinationPath: fixture.path("real"))
        let safety = SafetyGuard(home: fixture.home, ownBundle: "/nowhere")
        #expect(safety.refusal(for: fixture.path("link/keep.txt")) != nil)
        #expect(safety.refusal(for: fixture.path("real/keep.txt")) == nil)
    }

    @Test func refusesItself() throws {
        let fixture = try Fixture()
        try fixture.file("Tools/Broom.app/Contents/x")
        let safety = SafetyGuard(home: fixture.home, ownBundle: fixture.path("Tools/Broom.app"))
        #expect(safety.refusal(for: fixture.path("Tools")) != nil)
        #expect(safety.refusal(for: fixture.path("Tools/Broom.app")) != nil)
    }

    @Test func allowsWhatTheAnalyzerSuggests() throws {
        let fixture = try Fixture()
        try fixture.file("Library/Caches/com.maker.app/data", megabytes: 2)
        try fixture.file("Library/Developer/Xcode/DerivedData/App/data", megabytes: 2)
        try fixture.file(".npm/_cacache/data", megabytes: 2)
        try fixture.file("Library/Logs/Tool/log", megabytes: 2)
        try fixture.file("Downloads/Tool.dmg", megabytes: 12)
        let safety = SafetyGuard(home: fixture.home, ownBundle: "/nowhere")
        let items = try fixture.analyze().values.flatMap { $0 }
        #expect(items.count == 5)
        for item in items { #expect(safety.refusal(for: item.path) == nil, "\(item.path)") }
    }
}

@Suite struct AnalyzerTests {
    @Test func selectsOnlySafeItemsOfClosedApps() throws {
        let fixture = try Fixture()
        try fixture.file("Library/Caches/com.maker.open/data", megabytes: 2)
        try fixture.file("Library/Caches/com.maker.closed/data", megabytes: 2)
        try fixture.file("Library/Caches/com.apple.thing/data", megabytes: 2)
        try fixture.file("Library/Caches/Cypress/data", megabytes: 2)
        let result = try fixture.analyze(
            apps: [InstalledApp(path: "/Applications/Closed.app", bundleID: "com.maker.closed", name: "Closed")],
            running: RunningApps(apps: ["com.maker.open"]))
        let caches = try #require(result[.caches])
        #expect(Set(caches.map(\.title)) == ["com.maker.open", "Closed"])
        #expect(caches.filter(\.isSelectedByDefault).map(\.title) == ["Closed"])
        #expect(result[.developer]?.first?.isSelectedByDefault == false)
    }

    @Test func projectFoldersNeedProof() throws {
        let fixture = try Fixture()
        try fixture.file("Documents/web/package.json")
        try fixture.file("Documents/web/node_modules/a/b.js", megabytes: 2)
        try fixture.file("Documents/web/node_modules/a/node_modules/c.js", megabytes: 2)
        try fixture.file("Documents/game/Library/cache", megabytes: 2)
        try fixture.file("Documents/game/Assets/a")
        try fixture.file("Documents/game/ProjectSettings/a")
        try fixture.file("Documents/books/Library/novel", megabytes: 2)
        try fixture.file("Documents/art/build/final.psd", megabytes: 2)
        let paths = Set(try fixture.analyze()[.projects, default: []].map(\.path))
        #expect(paths == [fixture.path("Documents/web/node_modules"), fixture.path("Documents/game/Library")])
    }

    @Test func neverOffersOtherLMStudioData() throws {
        let fixture = try Fixture()
        try fixture.file(".cache/lm-studio/models/maker/model/weights.gguf", megabytes: 12)
        try fixture.file(".cache/lm-studio/chats/private.json", megabytes: 12)
        let items = try fixture.analyze().values.flatMap { $0 }
        #expect(items.map(\.path) == [fixture.path(".cache/lm-studio/models/maker/model")])
    }

    @Test func largeFilesSkipPackagesAndClaimedPlaces() throws {
        let fixture = try Fixture()
        try fixture.file("Movies/film.mov", megabytes: 101)
        try fixture.file("Pictures/Photos Library.photoslibrary/originals/clip.mov", megabytes: 101)
        try fixture.file("Downloads/film.mov", megabytes: 101)
        try fixture.file("Documents/.hidden/pack", megabytes: 101)
        let result = try fixture.analyze()
        #expect(result[.largeFiles]?.map(\.path) == [fixture.path("Movies/film.mov")])
        #expect(result[.downloads]?.map(\.path) == [fixture.path("Downloads/film.mov")])
    }

    @Test func spotsDownloadedCopies() throws {
        #expect(Analyzer.copyOrigin(of: "Film (1).mp4") == "Film.mp4")
        #expect(Analyzer.copyOrigin(of: "Film copy 2.mp4") == "Film.mp4")
        #expect(Analyzer.copyOrigin(of: "Film 2024.mp4") == nil)
    }

    @Test func leftoversAreCautious() throws {
        let fixture = try Fixture()
        try fixture.file("Library/Application Support/com.gone.app/data", megabytes: 2)
        try fixture.file("Library/HTTPStorages/com.gone.app/data", megabytes: 2)
        try fixture.file("Library/Application Support/com.maker.helper/data", megabytes: 2)
        try fixture.file("Library/Application Support/com.apple.thing/data", megabytes: 2)
        try fixture.file("Library/Application Support/Some Tool/data", megabytes: 2)
        let items = try fixture.analyze(
            apps: [InstalledApp(path: "/Applications/Main.app", bundleID: "com.maker.main", name: "Main")])[.leftovers, default: []]
        #expect(items.map(\.title) == ["com.gone.app"])
        guard case .trash(let paths)? = items.first?.action else { Issue.record("expected trash"); return }
        #expect(paths.count == 2)
    }

    @Test func readsBundleIdentifiers() {
        #expect(Analyzer.bundleIdentifier(from: "group.com.maker.app") == "com.maker.app")
        #expect(Analyzer.bundleIdentifier(from: "AB12CD34EF.com.maker.app") == "com.maker.app")
        #expect(Analyzer.bundleIdentifier(from: "Some Tool") == nil)
        #expect(Analyzer.bundleIdentifier(from: "v1.2.3") == nil)
    }

    @Test func ollamaCountsOnlyFilesThatExist() throws {
        let fixture = try Fixture()
        func manifest(_ name: String, _ digests: [String]) throws {
            let path = try fixture.file(".ollama/models/manifests/registry.ollama.ai/library/" + name)
            let layers = digests.map { #"{"digest":"sha256:\#($0)","size":9000000000}"# }.joined(separator: ",")
            try Data(#"{"layers":[\#(layers)]}"#.utf8).write(to: URL(fileURLWithPath: path))
        }
        try manifest("llama3/8b", ["aa", "bb"])
        try manifest("llama3/latest", ["aa", "bb"])
        try manifest("gone/latest", ["cc"])
        try fixture.file(".ollama/models/blobs/sha256-aa", megabytes: 3)
        let items = try fixture.analyze()[.models, default: []]
        #expect(items.map(\.title) == ["llama3:8b, llama3:latest"])
        #expect((3_000_000...3_100_000).contains(items[0].size))
        #expect(!items[0].isRemovable)
        #expect(items[0].action == .manual(command: "ollama rm llama3:8b llama3:latest"))
    }

    @Test func splitModelsAreOneItem() throws {
        let fixture = try Fixture()
        for part in 1...3 { try fixture.file("models/big/model-\(part).safetensors", megabytes: 101) }
        let result = try fixture.analyze()
        #expect(result[.models]?.map(\.path) == [fixture.path("models/big")])
        #expect(result[.largeFiles] == nil)
    }

    @Test func findsHiddenCachesButNotApples() throws {
        let fixture = try Fixture()
        try fixture.file("hidden/org.maker.draw/shaders", megabytes: 2)
        try fixture.file("hidden/com.apple.metal/shaders", megabytes: 2)
        let items = try fixture.analyze()[.caches, default: []]
        #expect(items.map(\.title) == ["org.maker.draw"])
        let safety = SafetyGuard(home: "/elsewhere", ownBundle: "/nowhere", userCache: fixture.path("hidden"))
        #expect(safety.refusal(for: items[0].path) == nil)
        #expect(safety.refusal(for: fixture.path("hidden/com.apple.metal")) != nil)
        #expect(safety.refusal(for: fixture.path("hidden")) != nil)
    }

    @Test func findsCachesInContainersButNotTheirData() throws {
        let fixture = try Fixture()
        try fixture.file("Library/Containers/com.maker.notes/Data/Library/Caches/images/a", megabytes: 2)
        try fixture.file("Library/Containers/com.maker.notes/Data/Documents/notes", megabytes: 2)
        let maker = InstalledApp(path: "/Applications/Notes.app", bundleID: "com.maker.notes", name: "Notes")
        let result = try fixture.analyze(apps: [maker])
        #expect(result.values.flatMap { $0 }.map(\.action) == [
            .trash([fixture.path("Library/Containers/com.maker.notes/Data/Library/Caches/images")]),
        ])
    }

    @Test func recognisesOpenAppsByPartOfTheName() throws {
        let fixture = try Fixture()
        try fixture.file("Library/Caches/Google/data", megabytes: 2)
        try fixture.file("Library/Application Support/Code/Cache/data", megabytes: 2)
        try fixture.file("Library/Caches/Other/data", megabytes: 2)
        let items = try fixture.analyze(running: RunningApps(apps: ["com.google.Chrome", "Visual Studio Code"]))[.caches, default: []]
        #expect(Set(items.filter(\.isInUse).map(\.title)) == ["Google", "Code web cache"])
    }

    @Test func parsesSimulatorRuntimes() {
        let json = #"""
        {"A": {"identifier": "A", "runtimeIdentifier": "com.apple.CoreSimulator.SimRuntime.iOS-17-2", 
               "build": "21C62", "sizeBytes": 7000, "deletable": true, "lastUsedAt": "2026-12-11T20:53:05Z"},
         "B": {"identifier": "B", "sizeBytes": 1, "deletable": false}}
        """#
        let runtimes = Simctl.parse(Data(json.utf8))
        #expect(runtimes.map(\.name) == ["iOS 17.2 (21C62)"])
        #expect(runtimes.first?.lastUsed != nil)
        #expect(Simctl.systemName("com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4") == "iOS 27.2")
        #expect(Simctl.systemName("com.apple.CoreSimulator.SimRuntime.xrOS-27-2") == "visionOS 27.2")
    }

    @Test func seesProcessesWithoutAWindow() throws {
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["20"]
        try sleeper.run()
        defer { sleeper.terminate() }
        #expect(RunningApps.current().includes("sleep"))
        #expect(!RunningApps.current().includes("no-such-tool"))
    }
}

@Suite struct OtherDataTests {
    private func groups(_ fixture: Fixture, used: Int64 = 2_000_000_000, removed: [String: Int64] = [:], trash: Int64 = 0)
        throws -> [OtherDataGroup.Kind: OtherDataGroup] {
        let items = try fixture.analyze().values.flatMap { $0 }
        let groups = OtherData.groups(
            scan: try fixture.scan(), home: fixture.home, items: items, removed: removed, usedSpace: used, trashSize: trash)
        // Whatever happens, the parts add up to what the overview shows.
        let listed = items.filter(\.isRemovable).reduce(0) { $0 + $1.size }
        #expect(abs(groups.reduce(0) { $0 + $1.size } - (used - listed)) < 3_000_000)
        return Dictionary(uniqueKeysWithValues: groups.map { ($0.kind, $0) })
    }

    @Test func leavesOutWhatIsInTheLists() throws {
        let fixture = try Fixture()
        try fixture.file("Library/Caches/com.maker.app/data", megabytes: 150)
        try fixture.file("Library/Application Support/Maker/data", megabytes: 120)
        try fixture.file("recordings/2026/12/cam.bin", megabytes: 60)
        try fixture.file("recordings/2026/12/cam2.bin", megabytes: 60)
        try fixture.file(".tool/data", megabytes: 110)
        let found = try groups(fixture)
        #expect(found[.appData]?.rows.map(\.name) == ["Maker"])
        #expect(found[.hidden]?.rows.first?.name == ".tool")
        let recordings = try #require(found[.files]?.rows.first)
        #expect(recordings.name == "recordings")
        #expect(recordings.detail == "~/recordings/2026/12", "points at the folder that holds it all")
        #expect(recordings.path == fixture.path("recordings/2026/12"))
    }

    @Test func stopsAtPackagesAndIDs() throws {
        let fixture = try Fixture()
        try fixture.file("Applications/Tool.app/Contents/MacOS/Tool", megabytes: 110)
        // Two files, because one of over 100 MB would be in the Large Files list.
        for part in 1...2 {
            try fixture.file("mailbox/store/00000000-1111-2222-3333-444444444444/\(part)", megabytes: 60)
        }
        let found = try groups(fixture)
        #expect(found[.apps]?.rows.first?.name == "Tool")
        #expect(found[.apps]?.rows.first?.path == fixture.path("Applications/Tool.app"))
        #expect(found[.files]?.rows.first?.detail == "~/mailbox/store")
    }

    @Test func followsWhatWasCleaned() throws {
        let fixture = try Fixture()
        try fixture.file("recordings/cam.bin", megabytes: 60)
        try fixture.file("recordings/cam2.bin", megabytes: 60)
        let size = try fixture.scan().size(of: fixture.path("recordings"))
        let found = try groups(fixture, removed: [fixture.path("recordings"): size], trash: size)
        #expect(found[.files] == nil)
        #expect(found[.trash]?.size == size)
    }
}

@Suite struct CleanerTests {
    @Test func movesToTrashAndBack() throws {
        let fixture = try Fixture()
        try fixture.file("Library/Caches/com.maker.app/data", megabytes: 2)
        let items = try fixture.analyze()[.caches, default: []]
        let cleaner = fixture.cleaner()
        let report = cleaner.clean(items)
        #expect(report.failures.isEmpty)
        #expect(report.cleanedItems == Set(items.map(\.id)))
        #expect(report.trashedBytes >= 2_000_000)
        #expect(!fixture.exists("Library/Caches/com.maker.app"))

        try cleaner.restore(report.records[0])
        #expect(fixture.exists("Library/Caches/com.maker.app/data"))
        #expect(throws: (any Error).self) { try cleaner.restore(report.records[0]) }
    }

    @Test func refusalsDoNotStopTheRest() throws {
        let fixture = try Fixture()
        try fixture.file("Library/Keychains/login", megabytes: 1)
        let good = try fixture.file("Documents/old.bin", megabytes: 1)
        func item(_ path: String) -> CleanupItem {
            CleanupItem(title: path, detail: "", path: path, size: 1, category: .largeFiles, safety: .review)
        }
        let report = fixture.cleaner().clean([item(fixture.path("Library/Keychains")), item(good)])
        #expect(report.failures.count == 1)
        #expect(report.cleanedItems == [good])
        #expect(fixture.exists("Library/Keychains/login"))
    }

    @Test func simulatorsUseTheirOwnTool() throws {
        let fixture = try Fixture()
        func item(_ action: CleanupAction) -> CleanupItem {
            CleanupItem(
                title: "iPhone", detail: "", path: fixture.path("device"), size: 42, category: .developer,
                safety: .review, action: action)
        }
        let id = UUID().uuidString
        let cleaner = fixture.cleaner { #expect($0 == ["runtime", "delete", id]) }
        #expect(cleaner.clean([item(.deleteRuntime(id: id))]).deletedBytes == 42)

        struct Broken: Error {}
        let failed = fixture.cleaner { _ in throw Broken() }.clean([item(.deleteSimulator(udid: id))])
        #expect(failed.deletedBytes == 0 && failed.cleanedItems.isEmpty && failed.failures.count == 1)

        // "simctl delete all" would remove every simulator.
        let refused = fixture.cleaner { _ in Issue.record("must not run") }.clean([item(.deleteSimulator(udid: "all"))])
        #expect(refused.failures.count == 1)
    }

    @Test func uninstallKeepsDataWhenTheAppStays() throws {
        let fixture = try Fixture()
        let app = try fixture.file("Apps/Tool.app/Contents/Info.plist")
        let data = try fixture.file("Library/Application Support/Tool/data")
        func item(_ app: String) -> CleanupItem {
            CleanupItem(
                title: "Tool", detail: "", path: app, size: 1, category: .leftovers, safety: .review,
                action: .uninstall(app: app, data: [(data as NSString).deletingLastPathComponent]))
        }
        let refused = fixture.cleaner().clean([item("/System/Applications/Mail.app")])
        #expect(refused.failures.count == 1 && refused.records.isEmpty)
        #expect(fixture.exists("Library/Application Support/Tool/data"))

        let bundle = ((app as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent
        #expect(fixture.cleaner().clean([item(bundle)]).records.count == 2)
        #expect(!fixture.exists("Library/Application Support/Tool"))
    }

    /// Uses the real Trash, with a file of its own. Run with BROOM_REAL_TRASH=1.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BROOM_REAL_TRASH"] != nil))
    func realTrashRoundTrip() throws {
        let path = NSHomeDirectory() + "/Downloads/broom-test-\(UUID().uuidString).bin"
        try Data(count: 1_000_000).write(to: URL(fileURLWithPath: path))
        defer { try? FileManager.default.removeItem(atPath: path) }
        let item = CleanupItem(title: "test", detail: "", path: path, size: 1_000_000, category: .downloads, safety: .review)
        let cleaner = Cleaner(safety: SafetyGuard(ownBundle: "/nowhere"))
        let report = cleaner.clean([item])
        #expect(report.failures.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: path))
        let record = try #require(report.records.first)
        #expect(record.trashed.hasPrefix(NSHomeDirectory() + "/.Trash/"))
        try cleaner.restore(record)
        #expect(FileManager.default.fileExists(atPath: path))
    }

    @Test func historyForgetsWhatLeftTheTrash() throws {
        let fixture = try Fixture()
        let kept = try fixture.file("trash/kept")
        let store = HistoryStore(home: fixture.home)
        let records = [kept, fixture.path("trash/gone")].map {
            TrashRecord(id: UUID(), original: "/x", trashed: $0, size: 1, date: Date())
        }
        try store.save(records)
        #expect(store.load().map(\.trashed) == [kept])
    }
}
