import BroomCore
import SwiftUI

struct CategoryScreen: View {
    let model: AppModel
    @Bindable var content: CategoryModel

    var body: some View {
        List {
            ForEach(content.sections) { section in
                Section {
                    ForEach(section.items) { row in
                        ItemRow(row: row, clean: { model.askToClean([row.item]) })
                    }
                } header: {
                    if !section.title.isEmpty {
                        HStack {
                            Text(section.title)
                            Spacer()
                            Text(section.size.fileSize).monospacedDigit()
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
        .overlay {
            if content.sections.isEmpty { ContentUnavailableView.search(text: content.query) }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            CategoryHeader(category: content.category, size: content.removableSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SelectionBar(count: content.selectedCount, size: content.selectedSize) {
                model.askToClean(content.selectedItems)
            }
        }
        .navigationTitle(content.category.title)
        .searchable(text: $content.query, prompt: "Search this list")
        .toolbar {
            Menu("Select", systemImage: "checklist") {
                Button("Select All Shown") { content.selectVisible(true) }
                Button("Select None Shown") { content.selectVisible(false) }
                Divider()
                Button("Select Recommended", action: content.selectRecommended)
            }
            Picker("Sort By", systemImage: "arrow.up.arrow.down", selection: $content.order) {
                ForEach(ItemOrder.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
        }
    }
}

private struct CategoryHeader: View {
    let category: CleanupCategory
    let size: Int64

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                SymbolTile(symbol: category.symbol, color: category.color, size: 40)
                Text(category.summary).foregroundStyle(.secondary)
                Spacer()
                Text(size.fileSize).font(.title2.bold()).monospacedDigit()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            Divider()
        }
        .background(.background)
    }
}

private struct ItemRow: View {
    @Bindable var row: ItemModel
    let clean: () -> Void

    private var item: CleanupItem { row.item }

    var body: some View {
        HStack(spacing: 12) {
            Toggle(item.title, isOn: $row.isSelected)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(!item.isRemovable)
                .opacity(item.isRemovable ? 1 : 0)
            FileIcon(path: item.path)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1).truncationMode(.middle)
                Text(item.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1).help(item.detail)
            }
            Spacer(minLength: 12)
            if item.isInUse {
                Text("In use")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
                    .help("Broom leaves this out until the app or tool is closed.")
            }
            if case .manual(let command?) = item.action {
                Button("Copy Command") { Finder.copy(command) }
                    .controlSize(.small)
                    .help(command)
            }
            if let modified = item.modified {
                Text(modified, format: .relative(presentation: .numeric))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .help("Last changed \(modified.formatted(date: .long, time: .shortened))")
            }
            Text(item.size.fileSize)
                .monospacedDigit()
                .frame(minWidth: 72, alignment: .trailing)
        }
        .padding(.vertical, 4)
        .contextMenu {
            PathMenu(path: item.path)
            if item.isRemovable {
                Divider()
                Button("Remove…", systemImage: "trash", role: .destructive, action: clean)
            }
        }
    }
}

private struct SelectionBar: View {
    let count: Int
    let size: Int64
    let clean: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Text(count == 0 ? "Nothing selected" : "\(count) selected, \(size.fileSize)")
                    .monospacedDigit()
                    .foregroundStyle(count == 0 ? .secondary : .primary)
                Spacer()
                Button("Clean…", action: clean)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(count == 0)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(.background)
    }
}
