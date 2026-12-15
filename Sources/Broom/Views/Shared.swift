import AppKit
import BroomCore
import SwiftUI

extension Int64 {
    var fileSize: String { formatted(.byteCount(style: .file, spellsOutZero: false)) }
}

extension Int {
    /// "1 item", "2 items"
    func counted(_ noun: String) -> String { self == 1 ? "1 \(noun)" : "\(formatted()) \(noun)s" }
}

extension CleanupCategory {
    var color: Color {
        switch self {
        case .caches: .teal
        case .logs: .gray
        case .developer: .blue
        case .projects: .brown
        case .models: .purple
        case .downloads: .green
        case .largeFiles: .orange
        case .leftovers: .pink
        case .backups: .indigo
        }
    }
}

enum Finder {
    static func show(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// The icon Finder shows for a file or folder.
struct FileIcon: View {
    let path: String
    var size: CGFloat = 28

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: path))
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct SymbolTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 32

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.48, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: .rect(cornerRadius: size * 0.26))
            .accessibilityHidden(true)
    }
}

struct PathMenu: View {
    let path: String

    var body: some View {
        Button("Show in Finder", systemImage: "folder") { Finder.show(path) }
        Button("Copy Path", systemImage: "doc.on.doc") { Finder.copy(path) }
    }
}

struct NeedsScan: View {
    let model: AppModel
    let title: LocalizedStringKey
    let symbol: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text("Scan your Mac first to fill this list.")
        } actions: {
            Button("Scan", action: model.startScan)
                .buttonStyle(.borderedProminent)
                .disabled(model.phase == .scanning)
        }
    }
}
