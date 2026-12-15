import BroomCore
import SwiftUI

struct OverviewScreen: View {
    let model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let volume = model.volume {
                    DiskCard(volume: volume, removable: model.phase == .ready ? model.removableSize : 0) {
                        model.screen = .other
                    }
                }
                if !model.hasFullDiskAccess { AccessBanner() }
                switch model.phase {
                case .idle: StartCard(start: model.startScan)
                case .scanning: ScanningCard(progress: model.progress, cancel: model.cancelScan)
                case .ready: ResultsSection(model: model)
                }
            }
            .padding(24)
            .frame(maxWidth: 920)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Overview")
        .toolbar {
            Button("Scan Again", systemImage: "arrow.clockwise", action: model.startScan)
                .disabled(model.phase != .ready)
        }
    }
}

/// How full the disk is, and how much of that could go.
private struct DiskCard: View {
    let volume: DiskUsage.Volume
    let removable: Int64
    let showOther: () -> Void

    private var removableShare: Double { Double(min(removable, volume.used)) / Double(volume.total) }
    private var keptShare: Double { Double(volume.used) / Double(volume.total) - removableShare }
    private var isAlmostFull: Bool { Double(volume.free) / Double(volume.total) < 0.05 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(volume.free.fileSize) free").font(.title.bold())
                Text("of \(volume.total.fileSize)").font(.title3).foregroundStyle(.secondary)
                Spacer()
                if isAlmostFull {
                    Label("Almost full", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.orange)
                }
            }
            GeometryReader { area in
                HStack(spacing: 2) {
                    Rectangle().fill(.secondary.opacity(0.55)).frame(width: area.size.width * keptShare)
                    if removableShare > 0 {
                        Rectangle().fill(.tint).frame(width: area.size.width * removableShare)
                    }
                    Rectangle().fill(.quaternary)
                }
            }
            .frame(height: 14)
            .clipShape(.capsule)
            .accessibilityElement()
            .accessibilityLabel("\(volume.used.fileSize) used, \(volume.free.fileSize) free")
            HStack(spacing: 20) {
                if removable == 0 {
                    LegendEntry(label: "Used", size: volume.used, style: AnyShapeStyle(.secondary.opacity(0.55)))
                } else {
                    Button(action: showOther) {
                        HStack(spacing: 6) {
                            LegendEntry(
                                label: "Other data", size: volume.used - min(removable, volume.used),
                                style: AnyShapeStyle(.secondary.opacity(0.55)))
                            Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help("See what this is")
                    LegendEntry(label: "Worth checking", size: removable, style: AnyShapeStyle(.tint))
                }
                LegendEntry(label: "Free", size: volume.free, style: AnyShapeStyle(.quaternary))
            }
        }
        .padding(20)
        .background(.quinary, in: .rect(cornerRadius: 16))
    }
}

private struct LegendEntry: View {
    let label: LocalizedStringKey
    let size: Int64
    let style: AnyShapeStyle

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(style).frame(width: 9, height: 9)
            Text(label).foregroundStyle(.secondary)
            Text(size.fileSize).monospacedDigit()
        }
        .font(.callout)
    }
}

private struct AccessBanner: View {
    var body: some View {
        HStack(spacing: 14) {
            SymbolTile(symbol: "lock.fill", color: .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Broom cannot see everything yet").font(.headline)
                Text("Turn on Broom under Full Disk Access, then open Broom again. Until then it skips app containers, backups and the Trash.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Open Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
            }
        }
        .padding(16)
        .background(.orange.opacity(0.1), in: .rect(cornerRadius: 14))
    }
}

private struct StartCard: View {
    let start: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkle.magnifyingglass")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Find out what takes up space").font(.title2.bold())
            Text("Broom looks through your disk and suggests what you can remove.\nNothing is removed until you say so.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Scan This Mac", action: start)
                .buttonStyle(.borderedProminent)
                .controlSize(.extraLarge)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

private struct ScanningCard: View {
    let progress: ProgressModel
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text("Looking through your disk…").font(.title2.bold())
            ProgressView(value: progress.fraction).frame(maxWidth: 420)
            Text("\(progress.count.formatted()) files").monospacedDigit()
            Text(progress.detail.isEmpty ? " " : progress.detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 520)
            Button("Cancel", role: .cancel, action: cancel)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

private struct ResultsSection: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            CleanNowCard(
                size: model.selectedSize, count: model.selectedCount,
                unselected: model.removableSize - model.selectedSize, clean: model.askToCleanSelection)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14)], spacing: 14) {
                ForEach(model.categories) { content in
                    Button { model.screen = .category(content.category) } label: {
                        CategoryCard(
                            category: content.category, size: content.removableSize, selected: content.selectedSize,
                            count: content.itemCount)
                    }
                    .buttonStyle(.plain)
                }
            }
            if model.manualSize > 0 {
                Text("Another \(model.manualSize.fileSize) belongs to tools like Docker, Ollama and Unity. Broom shows how to remove it in those lists.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct CleanNowCard: View {
    let size: Int64
    let count: Int
    let unselected: Int64
    let clean: () -> Void

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(count == 0 ? "Nothing selected" : "\(size.fileSize) selected")
                    .font(.largeTitle.bold())
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("Broom ticks only things that come back by themselves, from apps that are closed. The lists hold another \(unselected.fileSize) for you to judge, and that includes your own files.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("Clean…", action: clean)
                .buttonStyle(.borderedProminent)
                .controlSize(.extraLarge)
                .disabled(count == 0)
        }
        .padding(20)
        .background(.tint.opacity(0.1), in: .rect(cornerRadius: 16))
    }
}

private struct CategoryCard: View {
    let category: CleanupCategory
    let size: Int64
    let selected: Int64
    let count: Int

    var body: some View {
        HStack(spacing: 12) {
            SymbolTile(symbol: category.symbol, color: category.color, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(category.title).font(.headline)
                Text(selected > 0 ? "\(count.counted("item")), \(selected.fileSize) selected" : count.counted("item"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(size.fileSize).font(.title3.weight(.semibold)).monospacedDigit().fixedSize()
        }
        .padding(14)
        .background(.quinary, in: .rect(cornerRadius: 14))
        .contentShape(.rect)
    }
}
