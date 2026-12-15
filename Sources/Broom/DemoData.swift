#if DEBUG
import BroomCore
import Foundation

/// Invented results for pictures of the app, so nobody has to show what is on their own disk.
enum DemoData {
    static let volume = DiskUsage.Volume(total: 500_000_000_000, free: 18_400_000_000)

    static var items: [CleanupCategory: [CleanupItem]] {
        // Pretends one app is open, to show how that looks.
        let running = RunningApps(apps: ["Lantern"])
        return Dictionary(grouping: all.map { $0.checked(against: running) }, by: \.category)
    }

    private static let all: [CleanupItem] = [
        item(.caches, "Apps", "Lantern", "Created again when the app needs it.", 3.4, .safe, days: 0),
        item(.caches, "Apps", "Paper Trail", "Created again when the app needs it.", 2.1, .safe, days: 12),
        item(.caches, "Apps", "Tidepool web cache", "Created again when the app needs it.", 1.6, .safe, days: 40),
        item(.caches, "Apps", "Orchard update files", "Left over from app updates.", 0.9, .safe, days: 21),
        item(.logs, "", "Orchard", "Old logs.", 0.4, .safe, days: 3),
        item(.logs, "", "Paper Trail", "Old logs.", 0.2, .safe, days: 12),
        item(.developer, "Package Caches", "npm cache", "Packages are downloaded again when a project needs them.", 5.2, .safe, days: 9),
        item(.developer, "Package Caches", "Gradle cache", "Packages are downloaded again when a project needs them.", 4.7, .safe, days: 2),
        item(.developer, "Package Caches", "Homebrew downloads", "Packages are downloaded again when a project needs them.", 1.3, .safe, days: 30),
        item(.developer, "Package Caches", "Playwright browsers", "Run “npx playwright install” to get them back.", 1.1, .review, days: 75),
        item(.developer, "Xcode", "Xcode build results", "Xcode builds these again.", 6.8, .safe, days: 1),
        item(.developer, "Xcode", "iOS support: iPhone17,1 26.4", "Copied again the next time you connect a device with this version.", 3.9, .safe, days: 64),
        simulator("iPhone 17 · iOS 26.4", 4.4, days: 6),
        simulator("iPad Air 13-inch · iOS 26.4", 3.1, days: 120),
        item(.developer, "Docker", "Docker images and containers", "Docker has to clean this itself. The command removes stopped containers and unused images.", 9.6, .manual,
             days: 4, action: .manual(command: "docker system prune -a")),
        item(.projects, "", "weather-app · node_modules", "Node packages. Run the install command to get them back.", 1.8, .review, days: 210),
        item(.projects, "", "space-game · Library", "Unity import cache. Unity imports everything again, which can take a while.", 12.7, .review, days: 95),
        item(.projects, "", "recipes · .build", "Swift build. Created again by the next build.", 0.7, .review, days: 33),
        item(.models, "Hugging Face", "example/story-writer-8b", "Downloaded again when a program asks for it.", 8.3, .review, days: 88),
        item(.models, "LM Studio", "example/code-helper-12b", "You can download it again in LM Studio.", 7.4, .review, days: 51),
        item(.downloads, "Archives", "holiday-photos.zip", "There is a folder with the same name next to it.", 6.2, .review, days: 160),
        item(.downloads, "Installers", "Orchard 4.2.dmg", "Not needed once the app is installed.", 1.4, .review, days: 45),
        item(.downloads, "Videos", "Lecture 3 (1).mp4", "Same size as “Lecture 3.mp4”, so probably a copy.", 2.6, .review, days: 70),
        item(.largeFiles, "", "Band practice.mov", "In ~/Movies", 5.5, .review, days: 300),
        item(.largeFiles, "", "scan-archive.tar", "In ~/Documents/Old laptop", 3.2, .review, days: 700),
        item(.leftovers, "", "com.example.notepad", "No installed app matches this name. Check that you do not need it.", 0.3, .review, days: 500),
        item(.backups, "", "Alex’s iPhone", "You cannot restore the device from this backup once it is gone.", 14.9, .review, days: 260),
    ]

    private static func item(
        _ category: CleanupCategory, _ group: String, _ title: String, _ detail: String, _ gigabytes: Double,
        _ safety: Safety, days: Double, action: CleanupAction? = nil
    ) -> CleanupItem {
        let isFile = category == .downloads || category == .largeFiles
        return CleanupItem(
            title: title, detail: detail, path: isFile ? "/nowhere/" + title : "/usr/share",
            size: Int64(gigabytes * 1_000_000_000), category: category, group: group, safety: safety, action: action,
            modified: Date(timeIntervalSinceNow: -days * 86_400 - 7_200), owners: [title], id: category.rawValue + title)
    }

    private static func simulator(_ title: String, _ gigabytes: Double, days: Double) -> CleanupItem {
        item(.developer, "iOS Simulators", title, "Deletes the simulator with its apps and data, not via the Trash.",
             gigabytes, .review, days: days, action: .deleteSimulator(udid: "demo"))
    }
}
#endif
