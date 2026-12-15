import BroomCore
import SwiftUI

struct AppsScreen: View {
    @Bindable var model: AppModel
    @State private var order = AppOrder.size
    @State private var query = ""
    @State private var shown: [AppEntry] = []

    var body: some View {
        Group {
            if model.apps.isEmpty {
                NeedsScan(model: model, title: "Applications", symbol: "square.grid.2x2")
            } else {
                HStack(spacing: 0) {
                    List(shown, selection: $model.selectedApp) { entry in
                        AppRow(path: entry.app.path, name: entry.app.name, size: entry.size, lastUsed: entry.lastUsed)
                    }
                    .frame(minWidth: 300, idealWidth: 360, maxWidth: 420)
                    Divider()
                    if let entry = model.apps.first(where: { $0.id == model.selectedApp }) {
                        AppDetail(model: model, entry: entry).id(entry.id)
                    } else {
                        ContentUnavailableView(
                            "Choose an App", systemImage: "cursorarrow.click",
                            description: Text("See what it stores, and remove it with its data."))
                    }
                }
                .searchable(text: $query, prompt: "Search apps")
                .toolbar {
                    Picker("Sort By", systemImage: "arrow.up.arrow.down", selection: $order) {
                        ForEach(AppOrder.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
            }
        }
        .navigationTitle("Applications")
        .onChange(of: model.apps, initial: true) { arrange() }
        .onChange(of: order) { arrange() }
        .onChange(of: query) { arrange() }
    }

    private func arrange() {
        let visible = query.isEmpty ? model.apps : model.apps.filter { $0.app.name.localizedStandardContains(query) }
        shown = visible.sorted { first, second in
            switch order {
            case .size: first.size > second.size
            case .lastUsed: (first.lastUsed ?? .distantPast) < (second.lastUsed ?? .distantPast)
            case .name: first.app.name.localizedStandardCompare(second.app.name) == .orderedAscending
            }
        }
    }
}

private enum AppOrder: String, CaseIterable, Identifiable {
    case size, lastUsed, name
    var id: String { rawValue }
    var title: String {
        switch self {
        case .size: "Size"
        case .lastUsed: "Least Recently Used"
        case .name: "Name"
        }
    }
}

private struct AppRow: View {
    let path: String
    let name: String
    let size: Int64
    let lastUsed: Date?

    var body: some View {
        HStack(spacing: 10) {
            FileIcon(path: path, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).lineLimit(1)
                Group {
                    if let lastUsed {
                        Text("Opened \(lastUsed, format: .relative(presentation: .numeric))")
                    } else {
                        Text("No record of use")
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Text(size.fileSize).monospacedDigit()
        }
        .padding(.vertical, 3)
        .contextMenu { PathMenu(path: path) }
    }
}

private struct AppDetail: View {
    let model: AppModel
    let entry: AppEntry
    @State private var files: [AppSupportFile]?
    @State private var kept: Set<String> = []
    @State private var isRunning = false

    private var chosen: [AppSupportFile] { (files ?? []).filter { !kept.contains($0.path) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                FileIcon(path: entry.app.path, size: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.app.name).font(.title2.bold())
                    Text(entry.app.version.isEmpty ? entry.app.bundleID : "Version \(entry.app.version)")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            SupportFileList(files: files, kept: $kept)
            Spacer(minLength: 0)
            HStack {
                if isRunning {
                    Label("Quit \(entry.app.name) first.", systemImage: "app.badge").foregroundStyle(.orange)
                }
                Spacer()
                Button("Uninstall…", action: uninstall)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(files == nil || isRunning)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task {
            files = await model.supportFiles(for: entry.app)
            // Notices when the user quits the app while this is open.
            while !Task.isCancelled {
                isRunning = model.isRunning(entry.app)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func uninstall() {
        let size = chosen.reduce(entry.size) { $0 + $1.size }
        model.askToClean([CleanupItem(
            title: chosen.isEmpty ? entry.app.name : "\(entry.app.name) and \(chosen.count.counted("data item"))", detail: "", path: entry.app.path, size: size,
            category: .leftovers, safety: .review,
            action: .uninstall(app: entry.app.path, data: chosen.map(\.path)), owners: [entry.app.bundleID])])
    }
}

private struct SupportFileList: View {
    let files: [AppSupportFile]?
    @Binding var kept: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Data this app stores").font(.headline)
            if let files {
                if files.isEmpty {
                    Text("Broom found nothing outside the app itself.").foregroundStyle(.secondary)
                } else {
                    Text("Ticked items are removed together with the app.").font(.callout).foregroundStyle(.secondary)
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(files) { file in
                                SupportFileRow(file: file, isChosen: $kept[isMissing: file.path])
                            }
                        }
                        .padding(12)
                    }
                    .background(.quinary, in: .rect(cornerRadius: 10))
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
    }
}

private struct SupportFileRow: View {
    let file: AppSupportFile
    @Binding var isChosen: Bool

    var body: some View {
        HStack {
            Toggle(isOn: $isChosen) {
                Text(file.path.replacingOccurrences(of: NSHomeDirectory() + "/Library/", with: ""))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(file.size.fileSize).monospacedDigit().foregroundStyle(.secondary)
        }
        .contextMenu { PathMenu(path: file.path) }
    }
}

private extension Set {
    /// Lets a checkbox bind to "not in this set".
    subscript(isMissing element: Element) -> Bool {
        get { !contains(element) }
        set { if newValue { remove(element) } else { insert(element) } }
    }
}
