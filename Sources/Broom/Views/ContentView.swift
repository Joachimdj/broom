import BroomCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
        } detail: {
            DetailView(model: model)
        }
        .sheet(item: $model.request) { request in
            ConfirmSheet(model: model, request: request)
        }
        .sheet(item: $model.outcome) { outcome in
            OutcomeSheet(model: model, outcome: outcome)
        }
        .overlay {
            if model.isCleaning { CleaningOverlay(progress: model.progress) }
        }
        .modifier(MessageAlert(model: model))
    }
}

private struct DetailView: View {
    let model: AppModel

    var body: some View {
        switch model.screen ?? .overview {
        case .overview:
            OverviewScreen(model: model)
        case .category(let category):
            if let content = model.category(category) {
                CategoryScreen(model: model, content: content)
                    .id(category)
            } else {
                EmptyCategory(model: model, category: category)
            }
        case .apps:
            AppsScreen(model: model)
        case .explorer:
            ExplorerScreen(model: model, explorer: model.explorer)
        case .other:
            OtherDataScreen(model: model)
        case .trash:
            TrashScreen(model: model)
        }
    }
}

private struct EmptyCategory: View {
    let model: AppModel
    let category: CleanupCategory

    var body: some View {
        Group {
            if model.phase == .ready {
                ContentUnavailableView(
                    "Nothing to Clean", systemImage: "checkmark.circle", description: Text(category.summary))
            } else {
                NeedsScan(model: model, title: LocalizedStringKey(category.title), symbol: category.symbol)
            }
        }
        .navigationTitle(category.title)
    }
}

private struct Sidebar: View {
    @Bindable var model: AppModel

    var body: some View {
        List(selection: $model.screen) {
            Label("Overview", systemImage: "gauge.with.dots.needle.33percent").tag(Screen.overview)
            Section("Clean Up") {
                ForEach(CleanupCategory.allCases) { category in
                    CategoryLabel(category: category, size: model.category(category)?.removableSize ?? 0)
                        .tag(Screen.category(category))
                }
            }
            Section("Look Around") {
                Label("Applications", systemImage: "square.grid.2x2").tag(Screen.apps)
                Label("Space Explorer", systemImage: "chart.bar.doc.horizontal").tag(Screen.explorer)
                Label("Other Data", systemImage: "circle.dashed").tag(Screen.other)
            }
            Section("Afterwards") {
                Label("Trash and Undo", systemImage: "trash").tag(Screen.trash)
            }
        }
    }
}

private struct CategoryLabel: View {
    let category: CleanupCategory
    let size: Int64

    var body: some View {
        HStack {
            Label(category.title, systemImage: category.symbol)
            Spacer(minLength: 8)
            if size > 0 {
                Text(size.fileSize)
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct CleaningOverlay: View {
    let progress: ProgressModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Cleaning…").font(.headline)
            ProgressView(value: progress.fraction)
            Text(progress.detail.isEmpty ? " " : progress.detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(width: 320)
        .padding(24)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .shadow(radius: 20, y: 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.15))
    }
}

private struct MessageAlert: ViewModifier {
    @Bindable var model: AppModel

    func body(content: Content) -> some View {
        content.alert("Broom", isPresented: $model.isShowingMessage) {
            Button("OK") {}
        } message: {
            Text(model.message ?? "")
        }
    }
}

extension AppModel {
    var isShowingMessage: Bool {
        get { message != nil }
        set { if !newValue { message = nil } }
    }
}
