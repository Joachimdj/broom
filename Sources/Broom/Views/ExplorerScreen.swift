import BroomCore
import SwiftUI

struct ExplorerScreen: View {
    let model: AppModel
    let explorer: ExplorerModel

    var body: some View {
        Group {
            if explorer.entries.isEmpty && explorer.trail.isEmpty {
                NeedsScan(model: model, title: "Space Explorer", symbol: "chart.bar.doc.horizontal")
            } else {
                List(explorer.entries) { entry in
                    ExplorerRow(
                        entry: entry, refusal: entry.path.flatMap(model.refusal),
                        open: { explorer.open(entry) }, remove: { remove(entry) })
                }
                .listStyle(.inset)
                .safeAreaInset(edge: .top, spacing: 0) {
                    Trail(entries: explorer.trail, size: explorer.size, go: explorer.goBack)
                }
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        Button("Up One Folder", systemImage: "chevron.left", action: explorer.goUp)
                            .disabled(explorer.trail.isEmpty)
                            .keyboardShortcut(.upArrow)
                    }
                }
            }
        }
        .navigationTitle("Space Explorer")
    }

    private func remove(_ entry: ExplorerEntry) {
        model.askToClean([CleanupItem(
            title: entry.name, detail: "", path: entry.id, size: entry.size, category: .largeFiles, safety: .review)])
    }
}

private struct Trail: View {
    let entries: [ExplorerEntry]
    let size: Int64
    let go: (ExplorerEntry?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        Button("This Mac") { go(nil) }
                        ForEach(entries) { entry in
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.compact.forward").foregroundStyle(.tertiary)
                                Button(entry.name) { go(entry) }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.headline)
                }
                .scrollIndicators(.never)
                .defaultScrollAnchor(.trailing)
                Spacer()
                Text(size.fileSize).font(.title2.bold()).monospacedDigit()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            Divider()
        }
        .background(.background)
    }
}

private struct ExplorerRow: View {
    let entry: ExplorerEntry
    /// Why Broom will not remove this, if it will not.
    let refusal: String?
    let open: () -> Void
    let remove: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                if let path = entry.path {
                    FileIcon(path: path)
                } else {
                    Image(systemName: "ellipsis.circle").font(.title2).foregroundStyle(.secondary).frame(width: 28)
                }
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(entry.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(entry.detail).font(.callout).foregroundStyle(.secondary)
                        Text(entry.size.fileSize).monospacedDigit().frame(minWidth: 76, alignment: .trailing)
                    }
                    ShareBar(share: entry.share, isFolder: entry.kind == .folder)
                }
                Image(systemName: "chevron.forward")
                    .foregroundStyle(.tertiary)
                    .opacity(entry.kind == .folder ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let path = entry.path {
                PathMenu(path: path)
                Divider()
                Button("Move to Trash…", systemImage: "trash", role: .destructive, action: remove)
                    .disabled(refusal != nil)
                if let refusal { Text(refusal) }
            }
        }
    }
}

private struct ShareBar: View {
    let share: Double
    let isFolder: Bool

    var body: some View {
        GeometryReader { area in
            Capsule()
                .fill(isFolder ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: max(3, area.size.width * share))
        }
        .frame(height: 5)
        .background(.quinary, in: .capsule)
        .accessibilityHidden(true)
    }
}
