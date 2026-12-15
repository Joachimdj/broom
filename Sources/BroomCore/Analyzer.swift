import Foundation

/// Turns a finished scan into things worth cleaning.
///
/// Anything not recognised stays out of the suggestions. The user can still
/// find it in the space explorer.
public struct Analyzer {
    let scan: ScanResult
    let home: String
    let apps: [InstalledApp]
    let running: RunningApps
    let runtimes: [SimulatorRuntime]
    let userCache: String?
    /// Asks macOS about apps outside the usual folders.
    let isKnownToSystem: (String) -> Bool

    private var items: [CleanupItem] = []
    private var claimed: Set<String> = []
    /// How many Unity projects use each editor version.
    private var unityVersions: [String: Int] = [:]

    public init(
        scan: ScanResult, home: String = NSHomeDirectory(), apps: [InstalledApp],
        running: RunningApps = RunningApps(), runtimes: [SimulatorRuntime] = [], userCache: String? = UserCache.path,
        isKnownToSystem: @escaping (String) -> Bool = { _ in false }
    ) {
        self.scan = scan
        self.home = home
        self.apps = apps
        self.running = running
        self.runtimes = runtimes
        self.userCache = userCache
        self.isKnownToSystem = isKnownToSystem
    }

    /// The order matters: a place claimed by one step is left alone by the later ones.
    public mutating func analyze() -> [CleanupCategory: [CleanupItem]] {
        items = []
        claimed = []
        unityVersions = [:]
        addXcode()
        addSimulators()
        addAndroid()
        addPackageManagers()
        addDocker()
        addModels()
        addCaches()
        addLogs()
        addBackups()
        addProjects()
        addUnityEditors()
        addDownloads()
        addLargeFiles()
        addLeftovers()
        items = items.map { $0.checked(against: running) }
        return Dictionary(grouping: items, by: \.category).mapValues { $0.sorted { $0.size > $1.size } }
    }

    // MARK: - Helpers

    private func inHome(_ relative: String) -> String { home + "/" + relative }
    private func inLibrary(_ relative: String) -> String { home + "/Library/" + relative }
    private func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

    private mutating func add(_ item: CleanupItem) {
        guard item.size > 0 else { return }
        items.append(item)
        claimed.insert(item.path)
        if case .trash(let paths) = item.action { claimed.formUnion(paths) }
    }

    private func isClaimed(_ path: String) -> Bool {
        var current = path
        while current.count > 1 {
            if claimed.contains(current) { return true }
            current = (current as NSString).deletingLastPathComponent
        }
        return false
    }

    private mutating func addFolder(
        _ path: String, _ title: String, _ detail: String, _ category: CleanupCategory,
        group: String, _ safety: Safety = .safe, action: CleanupAction? = nil, owners: [String] = []
    ) {
        guard let node = scan.node(at: path), !isClaimed(path) else { return }
        add(CleanupItem(
            title: title, detail: detail, path: path, size: node.size, category: category,
            group: group, safety: safety, action: action, modified: node.modified, owners: owners))
    }

    private func plist(_ path: String) -> [String: Any]? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    private func appName(for identifier: String) -> String? {
        apps.filter { identifier == $0.bundleID || identifier.hasPrefix($0.bundleID + ".") }
            .max { $0.bundleID.count < $1.bundleID.count }?.name
    }

    // MARK: - Developer tools

    private mutating func addXcode() {
        let xcode = inLibrary("Developer/Xcode")
        let owners = ["com.apple.dt.Xcode", "xcodebuild"]
        addFolder(
            xcode + "/DerivedData", "Xcode build results", "Xcode builds these again.",
            .developer, group: "Xcode", owners: owners)
        addFolder(
            xcode + "/UserData/Previews", "SwiftUI preview data", "Xcode creates this again.",
            .developer, group: "Xcode", owners: owners)
        for folder in scan.children(of: xcode) where folder.name.hasSuffix(" DeviceSupport") {
            let platform = folder.name.replacingOccurrences(of: " DeviceSupport", with: "")
            for version in folder.children {
                addFolder(
                    version.path, "\(platform) support: \(version.name)",
                    "Copied again the next time you connect a device with this version.", .developer, group: "Xcode",
                    owners: owners)
            }
        }
        for day in scan.children(of: xcode + "/Archives") {
            for archive in day.children where archive.name.hasSuffix(".xcarchive") {
                addFolder(
                    archive.path, "Archive: \((archive.name as NSString).deletingPathExtension)",
                    "Needed to read crash reports from this version. It cannot be recreated.",
                    .developer, group: "Xcode", .review)
            }
        }
    }

    private mutating func addSimulators() {
        for device in scan.children(of: inLibrary("Developer/CoreSimulator/Devices")) {
            guard let info = plist(device.path + "/device.plist"),
                  let name = info["name"] as? String, let udid = info["UDID"] as? String else { continue }
            let system = Simctl.systemName(info["runtime"] as? String).map { " · " + $0 } ?? ""
            add(CleanupItem(
                title: name + system, detail: "Deletes the simulator with its apps and data, not via the Trash.",
                path: device.path, size: device.size, category: .developer, group: "iOS Simulators",
                safety: .review, action: .deleteSimulator(udid: udid), modified: device.modified))
        }
        addFolder(
            inLibrary("Developer/CoreSimulator/Caches"), "Simulator caches", "Simulators create these again.",
            .developer, group: "iOS Simulators")
        for runtime in runtimes {
            add(CleanupItem(
                title: runtime.name, detail: "Simulators with this version stop working. Xcode can download it again.",
                path: runtime.path ?? "/Library/Developer/CoreSimulator", size: runtime.size, category: .developer,
                group: "Simulator Systems", safety: .review, action: .deleteRuntime(id: runtime.id),
                modified: runtime.lastUsed, id: runtime.path ?? runtime.id))
        }
    }

    private mutating func addAndroid() {
        for device in scan.children(of: inHome(".android/avd")) where device.name.hasSuffix(".avd") {
            let name = (device.name as NSString).deletingPathExtension
            let settings = inHome(".android/avd/\(name).ini")
            add(CleanupItem(
                title: "Emulator: \(name)", detail: "The virtual device with its apps and data.",
                path: device.path, size: device.size, category: .developer, group: "Android", safety: .review,
                action: .trash(exists(settings) ? [device.path, settings] : [device.path]), modified: device.modified))
        }
        let sdk = inLibrary("Android/sdk")
        for image in scan.children(of: sdk + "/system-images") {
            addFolder(
                image.path, "System image: \(image.name)",
                "Emulators with this version need it. Android Studio can download it again.",
                .developer, group: "Android", .review)
        }
        for version in scan.children(of: sdk + "/ndk") {
            addFolder(
                version.path, "Android NDK \(version.name)", "Gradle downloads it again if a project needs it.",
                .developer, group: "Android", .review)
        }
        addFolder(inHome(".android/cache"), "Android SDK cache", "Downloaded again when needed.", .developer, group: "Android")
    }

    private mutating func addPackageManagers() {
        let again = "Packages are downloaded again when a project needs them."
        let automatic: [(String, String)] = [
            (".yarn/berry/cache", "Yarn packages"), (".npm/_cacache", "npm cache"), (".npm/_npx", "npx packages"), ("Library/Caches/Yarn", "Yarn cache"),
            (".bun/install/cache", "Bun cache"), ("Library/Caches/pnpm", "pnpm metadata cache"),
            ("Library/Caches/pip", "pip cache"), (".cache/uv", "uv cache"), (".cache/pip", "pip cache"),
            ("Library/Caches/Homebrew", "Homebrew downloads"), ("Library/Caches/CocoaPods", "CocoaPods cache"),
            (".cocoapods/repos", "CocoaPods specs"), ("Library/Caches/org.swift.swiftpm", "Swift package cache"),
            (".gradle/caches", "Gradle cache"), (".gradle/wrapper/dists", "Gradle versions"),
            (".cargo/registry", "Cargo registry"), ("Library/Caches/go-build", "Go build cache"),
            ("go/pkg/mod", "Go modules"), (".nuget/packages", "NuGet packages"),
            ("Library/Caches/node-gyp", "node-gyp headers"), ("Library/Caches/typescript", "TypeScript type cache"),
            ("Library/Caches/Unity", "Unity cache"), ("Library/Unity/cache", "Unity package cache"),
        ]
        for (path, title) in automatic {
            addFolder(
                inHome(path), title, again, .developer, group: "Package Caches",
                owners: title.hasPrefix("uv ") ? ["uv"] : title.hasPrefix("Unity") ? ["Unity"] : [])
        }
        let byHand: [(String, String, String)] = [
            ("Library/pnpm/store", "pnpm store", "Shared by your projects. Files they still use free no space."),
            (".platformio/packages", "PlatformIO toolchains", "Downloaded again when you build for a board that needs them."),
            (".m2/repository", "Maven repository", "Downloaded again, except packages you built yourself."),
            (".pub-cache", "Dart package cache", "Run “dart pub get” in a project to get packages back."),
            ("Library/Caches/ms-playwright", "Playwright browsers", "Run “npx playwright install” to get them back."),
            ("Library/Caches/Cypress", "Cypress app", "Run “npx cypress install” to get it back."),
            (".cache/puppeteer", "Puppeteer browsers", "Run “npx puppeteer browsers install” to get them back."),
        ]
        for (path, title, detail) in byHand {
            addFolder(inHome(path), title, detail, .developer, group: "Package Caches", .review)
        }
    }

    private mutating func addDocker() {
        addFolder(
            inLibrary("Containers/com.docker.docker"), "Docker images and containers",
            "Docker has to clean this itself. The command removes stopped containers and unused images.",
            .developer, group: "Docker", .manual, action: .manual(command: "docker system prune -a"))
    }

    // MARK: - AI models

    private mutating func addModels() {
        for folder in scan.children(of: inHome(".cache/huggingface/hub")) {
            let parts = folder.name.components(separatedBy: "--")
            guard parts.count > 1 else { continue }
            addFolder(
                folder.path, parts.dropFirst().joined(separator: "/"), "Downloaded again when a program asks for it.",
                .models, group: "Hugging Face", .review)
        }
        addFolder(
            inHome(".cache/huggingface/xet"), "Hugging Face download cache", "Only speeds up downloads.",
            .models, group: "Hugging Face")
        let libraries = [
            (".cache/lm-studio/models", "LM Studio"), (".lmstudio/models", "LM Studio"), (".omlx/models", "oMLX"),
        ]
        for (base, app) in libraries {
            for publisher in scan.children(of: inHome(base)) {
                for model in publisher.children {
                    addFolder(
                        model.path, "\(publisher.name)/\(model.name)", "You can download it again in \(app).",
                        .models, group: app, .review, owners: [app])
                }
            }
        }
        for (name, title) in [("torch", "PyTorch models"), ("whisper", "Whisper models"), ("clip", "CLIP models")] {
            addFolder(
                inHome(".cache/" + name), title, "Downloaded again when a program asks for them.",
                .models, group: "Other", .review)
        }
        addFolder(
            inHome(".omlx/cache"), "oMLX cache", "Earlier prompts, kept to answer faster. Created again when needed.",
            .models, group: "oMLX", .review, owners: ["oMLX"])
        addFolder(
            inHome(".diffusionbee/downloaded_assets"), "DiffusionBee models", "You can download them again in DiffusionBee.",
            .models, group: "Other", .review, owners: ["DiffusionBee"])
        addModelFolders()
        addOllamaModels()
    }

    /// Big models come in many numbered files that are useless one by one.
    private mutating func addModelFolders() {
        var stack = userFolders
        while let folder = stack.popLast() {
            let weights = folder.files.filter { ["safetensors", "gguf"].contains(($0.name as NSString).pathExtension) }
            if weights.count > 1, weights.reduce(0, { $0 + $1.size }) > folder.size / 2 {
                addFolder(
                    folder.path, folder.name, "Model in \(weights.count) files. \(place(of: folder.path)).",
                    .models, group: "Other", .review)
            } else {
                stack += folder.children.filter { !isPackage($0.name) && !$0.name.hasPrefix(".") && $0.name != "node_modules" }
            }
        }
    }

    /// Ollama models share files, so they have to be removed with its own command.
    /// Only files that exist count: the index can list models whose data is gone.
    private mutating func addOllamaModels() {
        let models = inHome(".ollama/models")
        guard let files = FileManager.default.enumerator(atPath: models + "/manifests") else { return }
        var names: [Set<String>: [String]] = [:]
        for case let relative as String in files {
            guard let data = FileManager.default.contents(atPath: models + "/manifests/" + relative),
                  let manifest = try? JSONDecoder().decode(OllamaManifest.self, from: data) else { continue }
            // registry.ollama.ai/library/llama3/8b is known to the user as llama3:8b.
            var parts = relative.split(separator: "/").map(String.init)
            guard parts.count >= 3, let tag = parts.popLast() else { continue }
            if parts.first == "registry.ollama.ai" { parts.removeFirst() }
            if parts.first == "library" { parts.removeFirst() }
            let digests = Set(manifest.layers.map { $0.digest.replacingOccurrences(of: ":", with: "-") })
            names[digests, default: []].append(parts.joined(separator: "/") + ":" + tag)
        }
        var counted: Set<String> = []
        for (digests, tags) in names.sorted(by: { $0.value[0] < $1.value[0] }) {
            let size = digests.filter { counted.insert($0).inserted }.reduce(Int64(0)) { total, digest in
                var info = stat()
                return lstat(models + "/blobs/" + digest, &info) == 0 ? total + Int64(info.st_blocks) * 512 : total
            }
            guard size >= 1_000_000 else { continue }
            let sorted = tags.sorted()
            add(CleanupItem(
                title: sorted.joined(separator: ", "), detail: "Ollama has to remove this itself. Models can share files.",
                path: models, size: size, category: .models, group: "Ollama", safety: .manual,
                action: .manual(command: "ollama rm " + sorted.joined(separator: " ")), id: "ollama:" + sorted[0]))
        }
    }

    private struct OllamaManifest: Decodable {
        struct Layer: Decodable { let digest: String }
        let layers: [Layer]
    }

    // MARK: - Caches and logs

    private static let systemCaches: Set<String> = [
        "CloudKit", "FamilyCircle", "GeoServices", "PassKit", "SiriTTS", "familycircled", "askpermissiond",
    ]

    private mutating func addCaches() {
        for folder in scan.children(of: inLibrary("Caches")) where !isClaimed(folder.path) {
            guard !folder.name.hasPrefix("com.apple."), !Self.systemCaches.contains(folder.name) else { continue }
            let isUpdate = folder.name.hasSuffix(".ShipIt")
            let name = appName(for: folder.name) ?? folder.name
            add(CleanupItem(
                title: isUpdate ? "\(name) update files" : name,
                detail: isUpdate ? "Left over from app updates." : "Created again when the app needs it.",
                path: folder.path, size: folder.size, category: .caches, group: "Apps", safety: .safe,
                modified: folder.modified, owners: [folder.name, name]))
        }
        for container in scan.children(of: inLibrary("Containers")) where !container.name.hasPrefix("com.apple.") {
            let paths = scan.children(of: container.path + "/Data/Library/Caches").filter {
                !$0.name.hasPrefix("com.apple.") && !isClaimed($0.path)
            }
            addGroup(paths, title: appName(for: container.name) ?? container.name, owner: container.name)
        }
        // Apps built on a web browser keep its caches among their own data.
        let webCaches: Set<String> = [
            "Cache", "Code Cache", "GPUCache", "CachedData", "CachedExtensionVSIXs", "DawnGraphiteCache",
            "DawnWebGPUCache", "ShaderCache", "component_crx_cache",
        ]
        for folder in scan.children(of: inLibrary("Application Support")) where !folder.name.hasPrefix("com.apple.") {
            let paths = folder.children.filter { webCaches.contains($0.name) }
            addGroup(paths, title: "\(appName(for: folder.name) ?? folder.name) web cache", owner: folder.name)
        }
        if let userCache {
            for folder in scan.children(of: userCache) where !folder.name.hasPrefix("com.apple.") {
                let name = appName(for: folder.name) ?? folder.name
                add(CleanupItem(
                    title: name, detail: "Graphics and other caches in a hidden system folder. Created again when needed.",
                    path: folder.path, size: folder.size, category: .caches, group: "Hidden Caches", safety: .safe,
                    modified: folder.modified, owners: [folder.name, name]))
            }
        }
        for folder in scan.children(of: inHome(".cache"))
        where !isClaimed(folder.path) && !["huggingface", "lm-studio"].contains(folder.name) {
            addFolder(
                folder.path, folder.name, "Cache of a command line tool. Check that you know the tool.",
                .caches, group: "Command Line", .review)
        }
    }

    private mutating func addGroup(_ folders: [DirNode], title: String, owner: String) {
        guard let first = folders.first else { return }
        add(CleanupItem(
            title: title, detail: "Created again when the app needs it.", path: first.path,
            size: folders.reduce(0) { $0 + $1.size }, category: .caches, group: "Apps", safety: .safe,
            action: .trash(folders.map(\.path)), modified: folders.map(\.modified).max(),
            owners: [owner, appName(for: owner)].compactMap(\.self)))
    }

    private mutating func addLogs() {
        for folder in scan.children(of: inLibrary("Logs")) where !folder.name.hasPrefix("com.apple.") {
            addFolder(folder.path, appName(for: folder.name) ?? folder.name, "Old logs.", .logs, group: "")
        }
        addFolder(inHome(".npm/_logs"), "npm logs", "Old logs.", .logs, group: "")
    }

    private mutating func addBackups() {
        for folder in scan.children(of: inLibrary("Application Support/MobileSync/Backup")) {
            let info = plist(folder.path + "/Info.plist")
            addFolder(
                folder.path, info?["Device Name"] as? String ?? "Device backup",
                "You cannot restore the device from this backup once it is gone.", .backups, group: "", .review)
        }
    }

    // MARK: - Projects

    private struct BuildFolder {
        let name: String
        let label: String
        /// One of these has to sit next to the folder, or inside it when `isInside` is set.
        let proof: [String]
        var needsAll = false
        var isInside = false
    }

    private static let buildFolders = [
        BuildFolder(name: "node_modules", label: "Node packages", proof: ["package.json"]),
        BuildFolder(name: "Library", label: "Unity import cache", proof: ["Assets", "ProjectSettings"], needsAll: true),
        BuildFolder(name: ".build", label: "Swift build", proof: ["Package.swift"]),
        BuildFolder(name: "Pods", label: "CocoaPods", proof: ["Podfile"]),
        BuildFolder(name: "target", label: "Rust build", proof: ["Cargo.toml"]),
        BuildFolder(name: ".next", label: "Next.js build", proof: ["package.json"]),
        BuildFolder(name: ".nuxt", label: "Nuxt build", proof: ["package.json"]),
        BuildFolder(name: ".turbo", label: "Turborepo cache", proof: ["package.json"]),
        BuildFolder(name: "build", label: "Gradle build", proof: ["build.gradle", "build.gradle.kts"]),
        BuildFolder(name: ".gradle", label: "Gradle project cache", proof: ["settings.gradle", "settings.gradle.kts"]),
        BuildFolder(name: ".venv", label: "Python environment", proof: ["pyvenv.cfg"], isInside: true),
        BuildFolder(name: "venv", label: "Python environment", proof: ["pyvenv.cfg"], isInside: true),
    ]

    private static let packageExtensions: Set<String> = [
        "app", "photoslibrary", "musiclibrary", "tvlibrary", "fcpbundle", "imovielibrary", "logicx", "band",
        "xcarchive", "utm", "pvm", "vmwarevm", "sparsebundle", "bundle", "framework", "xcodeproj",
    ]

    private func isPackage(_ name: String) -> Bool {
        Self.packageExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// The user's own folders: no Library, no hidden folders.
    private var userFolders: [DirNode] {
        scan.children(of: home).filter { !$0.name.hasPrefix(".") && !["Library", "Applications"].contains($0.name) }
    }

    private mutating func addProjects() {
        var stack = userFolders
        while let folder = stack.popLast() {
            for child in folder.children {
                if let kind = Self.buildFolders.first(where: { $0.name == child.name && proves($0, child, in: folder) }) {
                    addFolder(
                        child.path, "\(folder.name) · \(child.name)", "\(kind.label). \(Self.rebuildHint(kind.name))",
                        .projects, group: "", .review, owners: kind.name == "Library" ? ["Unity"] : [])
                    if kind.name == "Library" { noteUnityVersion(of: folder.path) }
                    if let last = items.last, last.path == child.path {
                        items[items.count - 1] = last.with(modified: lastChange(of: folder.path, ignoring: child.name))
                    }
                } else if !isPackage(child.name), child.name != ".git" {
                    stack.append(child)
                }
            }
        }
    }

    private mutating func noteUnityVersion(of project: String) {
        let file = project + "/ProjectSettings/ProjectVersion.txt"
        guard let text = try? String(contentsOfFile: file, encoding: .utf8),
              let line = text.split(separator: "\n").first(where: { $0.hasPrefix("m_EditorVersion: ") }) else { return }
        unityVersions[line.dropFirst("m_EditorVersion: ".count).trimmingCharacters(in: .whitespaces), default: 0] += 1
    }

    private mutating func addUnityEditors() {
        for editor in scan.children(of: "/Applications/Unity/Hub/Editor") {
            let version = editor.name.split(separator: "-").first.map(String.init) ?? editor.name
            let count = unityVersions[version] ?? 0
            let usage = count == 0 ? "No project was found that uses it."
                : count == 1 ? "1 project uses this version." : "\(count) projects use this version."
            addFolder(
                editor.path, "Unity \(editor.name)", "\(usage) Remove it in Unity Hub, under Installs.",
                .developer, group: "Unity", .manual, action: .manual(command: nil))
        }
    }

    private static func rebuildHint(_ name: String) -> String {
        switch name {
        case "node_modules": "Run the install command to get them back."
        case "Library": "Unity imports everything again, which can take a while."
        case ".venv", "venv": "You have to set it up and install its packages again."
        case "Pods": "Run “pod install” to get them back."
        default: "Created again by the next build."
        }
    }

    private func proves(_ kind: BuildFolder, _ folder: DirNode, in parent: DirNode) -> Bool {
        let base = kind.isInside ? folder.path : parent.path
        let found = kind.proof.filter { exists(base + "/" + $0) }
        return kind.needsAll ? found.count == kind.proof.count : !found.isEmpty
    }

    /// When the project itself was last worked on, judged by its top level.
    private func lastChange(of project: String, ignoring name: String) -> Date? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: project)) ?? []
        let generated = Set(Self.buildFolders.map(\.name)).union([name, ".DS_Store"])
        return names.filter { !generated.contains($0) }.compactMap {
            var info = stat()
            guard lstat(project + "/" + $0, &info) == 0 else { return nil }
            return Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec))
        }.max()
    }

    // MARK: - Files

    private static let installers: Set<String> = ["dmg", "pkg", "mpkg", "xip", "iso"]
    private static let archives: Set<String> = ["zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "zst"]
    private static let videos: Set<String> = ["mp4", "mov", "m4v", "mkv", "avi", "webm"]

    private mutating func addDownloads() {
        guard let downloads = scan.node(at: inHome("Downloads")) else { return }
        let folderNames = Set(downloads.children.map(\.name))
        let originals = Dictionary(downloads.files.map { ($0.name, $0.size) }, uniquingKeysWith: { first, _ in first })
        for file in downloads.files {
            let kind = (file.name as NSString).pathExtension.lowercased()
            var base = (file.name as NSString).deletingPathExtension
            if base.hasSuffix(".tar") { base = (base as NSString).deletingPathExtension }
            let group: String
            var detail: String
            if Self.installers.contains(kind) {
                group = "Installers"
                detail = "Not needed once the app is installed."
            } else if Self.archives.contains(kind) {
                group = "Archives"
                detail = folderNames.contains(base) ? "There is a folder with the same name next to it." : "Compressed files."
            } else if Self.videos.contains(kind) {
                group = "Videos"
                detail = "Video."
            } else {
                group = "Other Files"
                detail = "File."
            }
            if let original = Self.copyOrigin(of: file.name), originals[original] == file.size {
                detail = "Same size as “\(original)”, so probably a copy."
            }
            add(CleanupItem(
                title: file.name, detail: detail, path: file.path, size: file.size, category: .downloads,
                group: group, safety: .review, modified: file.modified))
        }
        for folder in downloads.children where folder.size >= 10_000_000 && !isClaimed(folder.path) {
            addFolder(
                folder.path, folder.name, folder.fileCount == 1 ? "Folder with 1 file." : "Folder with \(folder.fileCount.formatted()) files.",
                .downloads, group: "Folders", .review)
        }
    }

    /// "Film (1).mp4" was most likely downloaded after "Film.mp4".
    static func copyOrigin(of name: String) -> String? {
        let kind = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        guard let match = base.range(of: #"( \(\d+\)| copy( \d+)?)$"#, options: .regularExpression) else { return nil }
        let original = String(base[..<match.lowerBound])
        return original.isEmpty ? nil : kind.isEmpty ? original : original + "." + kind
    }

    private mutating func addLargeFiles() {
        let minimum: Int64 = 100_000_000
        var files = scan.node(at: home)?.files ?? []
        var stack = userFolders
        while let folder = stack.popLast() {
            guard !claimed.contains(folder.path) else { continue }
            if isPackage(folder.name) {
                // Files inside a package belong together, and media libraries have their own apps.
                let kind = (folder.name as NSString).pathExtension.lowercased()
                if folder.size >= minimum, !["photoslibrary", "musiclibrary", "tvlibrary", "app", "framework", "bundle"].contains(kind) {
                    addFolder(folder.path, folder.name, place(of: folder.path), .largeFiles, group: "", .review)
                }
                continue
            }
            files += folder.files
            stack += folder.children.filter { !$0.name.hasPrefix(".") }
        }
        for file in files where file.size >= minimum && !file.name.hasPrefix(".") && !isClaimed(file.path) {
            add(CleanupItem(
                title: file.name, detail: place(of: file.path), path: file.path, size: file.size,
                category: .largeFiles, safety: .review, modified: file.modified))
        }
    }

    private func place(of path: String) -> String {
        "In " + (path as NSString).deletingLastPathComponent.replacingOccurrences(of: home, with: "~")
    }

    // MARK: - Leftovers

    private mutating func addLeftovers() {
        let places = ["Application Support", "Containers", "Group Containers", "HTTPStorages", "WebKit"]
        var found: [String: [DirNode]] = [:]
        for place in places {
            for folder in scan.children(of: inLibrary(place)) where !isClaimed(folder.path) {
                guard let identifier = Self.bundleIdentifier(from: folder.name), isLeftover(identifier) else { continue }
                found[identifier, default: []].append(folder)
            }
        }
        for (identifier, folders) in found {
            let sorted = folders.sorted { $0.size > $1.size }
            add(CleanupItem(
                title: identifier, detail: "No installed app matches this name. Check that you do not need it.",
                path: sorted[0].path, size: sorted.reduce(0) { $0 + $1.size }, category: .leftovers,
                safety: .review, action: .trash(sorted.map(\.path)), modified: sorted.map(\.modified).max()))
        }
    }

    /// Reads "com.maker.app" out of a folder name, also behind "group." or a team id.
    static func bundleIdentifier(from name: String) -> String? {
        var parts = name.split(separator: ".").map(String.init)
        if parts.first == "group" { parts.removeFirst() }
        if let first = parts.first, first.count == 10, first.allSatisfy({ $0.isUppercase || $0.isNumber }) {
            parts.removeFirst()
        }
        if parts.first == "group" { parts.removeFirst() }
        guard parts.count >= 3, let domain = parts.first, (2...3).contains(domain.count),
              domain.allSatisfy(\.isLowercase), !name.contains(" ") else { return nil }
        return parts.joined(separator: ".")
    }

    /// Careful on purpose: one installed app from the same maker is enough to leave the data alone.
    private func isLeftover(_ identifier: String) -> Bool {
        let maker = identifier.split(separator: ".").prefix(2).joined(separator: ".").lowercased()
        guard maker != "com.apple" else { return false }
        let hasSibling = apps.contains {
            $0.bundleID.split(separator: ".").prefix(2).joined(separator: ".").lowercased() == maker
        }
        return !hasSibling && !running.includes(identifier) && !isKnownToSystem(identifier)
    }
}

extension CleanupItem {
    func with(modified: Date?) -> CleanupItem {
        CleanupItem(
            title: title, detail: detail, path: path, size: size, category: category, group: group,
            safety: safety, action: action, modified: modified, owners: owners, id: id)
    }
}
