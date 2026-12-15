import Foundation

/// A simulator system image, such as iOS 17.2. They are stored outside the home
/// folder, and only `simctl` can remove them.
public struct SimulatorRuntime: Hashable, Sendable {
    public let id: String
    public let name: String
    public let size: Int64
    public let lastUsed: Date?
    public let path: String?

    public init(id: String, name: String, size: Int64, lastUsed: Date?, path: String? = nil) {
        self.path = path
        self.id = id
        self.name = name
        self.size = size
        self.lastUsed = lastUsed
    }
}

public enum Simctl {
    public struct Failure: LocalizedError {
        let message: String
        public var errorDescription: String? { message }
    }

    /// Without Xcode, `xcrun` would ask the user to install developer tools.
    public static var isAvailable: Bool {
        FileManager.default.fileExists(atPath: "/Library/Developer/CoreSimulator")
            && (try? run("/usr/bin/xcode-select", ["-p"])).map { String(decoding: $0, as: UTF8.self).contains(".app/") } == true
    }

    @Sendable public static func perform(_ arguments: [String]) throws {
        _ = try run("/usr/bin/xcrun", ["simctl"] + arguments)
    }

    public static func runtimes() -> [SimulatorRuntime] {
        guard isAvailable, let data = try? run("/usr/bin/xcrun", ["simctl", "runtime", "list", "-j"]) else { return [] }
        return parse(data)
    }

    private struct Entry: Decodable {
        let identifier: String
        let runtimeIdentifier: String?
        let build: String?
        let sizeBytes: Int64?
        let deletable: Bool?
        let lastUsedAt: String?
        let path: String?
    }

    /// Turns "com.apple.CoreSimulator.SimRuntime.iOS-27-2" into "iOS 27.2". Some names carry a device
    /// after that, as in "iOS-27-2-iPhone19-4".
    static func systemName(_ identifier: String?) -> String? {
        guard let parts = identifier?.split(separator: ".").last?.split(separator: "-"), let system = parts.first else {
            return nil
        }
        let version = parts.dropFirst().prefix { $0.allSatisfy(\.isNumber) }.joined(separator: ".")
        return (system == "xrOS" ? "visionOS" : String(system)) + " " + version
    }

    static func parse(_ data: Data) -> [SimulatorRuntime] {
        guard let entries = try? JSONDecoder().decode([String: Entry].self, from: data) else { return [] }
        return entries.values.filter { $0.deletable == true }.map { entry in
            let system = systemName(entry.runtimeIdentifier) ?? "Simulator system"
            let name = [system, entry.build.map { "(\($0))" }].compactMap(\.self).joined(separator: " ")
            return SimulatorRuntime(
                id: entry.identifier, name: name, size: entry.sizeBytes ?? 0,
                lastUsed: entry.lastUsedAt.flatMap { try? Date($0, strategy: .iso8601) }, path: entry.path)
        }.sorted { $0.size > $1.size }
    }

    private static func run(_ tool: String, _ arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        // Read errors on the side, so a full pipe can never block the tool.
        nonisolated(unsafe) var errorData = Data()
        let finished = DispatchSemaphore(value: 0)
        try process.run()
        DispatchQueue.global().async {
            errorData = errors.fileHandleForReading.readDataToEndOfFile()
            finished.signal()
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        finished.wait()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Failure(message: String(decoding: errorData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return data
    }
}

public enum UserCache {
    /// The hidden per-user folder where macOS puts, among other things, graphics caches.
    public static let path: String? = {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_CACHE_DIR, &buffer, buffer.count) > 0 else { return nil }
        return SafetyGuard.realPath(String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
    }()
}
