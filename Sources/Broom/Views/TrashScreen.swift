import BroomCore
import SwiftUI

struct TrashScreen: View {
    let model: AppModel
    @State private var isConfirmingEmpty = false

    var body: some View {
        List(model.history) { record in
            HistoryRow(original: record.original, trashed: record.trashed, size: record.size, date: record.date) {
                Task { await model.restore([record]) }
            }
        }
        .listStyle(.inset)
        .overlay {
            if model.history.isEmpty {
                ContentUnavailableView(
                    "Nothing to Undo", systemImage: "arrow.uturn.backward",
                    description: Text("What Broom moves to the Trash shows up here, so you can put it back."))
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            TrashHeader(size: model.trashSize, open: model.openTrash) { isConfirmingEmpty = true }
        }
        .modifier(EmptyTrashDialog(model: model, isPresented: $isConfirmingEmpty))
        .navigationTitle("Trash and Undo")
    }
}

private struct TrashHeader: View {
    let size: Int64?
    let open: () -> Void
    let empty: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                SymbolTile(symbol: "trash", color: .gray, size: 40)
                if let size {
                    Text(size == 0 ? "The Trash is empty." : "\(size.fileSize) in the Trash").font(.headline)
                } else {
                    Text("Without Full Disk Access, Broom cannot see how much is in the Trash.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Open Trash", action: open)
                Button("Empty Trash…", action: empty).disabled(size == 0)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            Divider()
        }
        .background(.background)
    }
}

private struct HistoryRow: View {
    let original: String
    let trashed: String
    let size: Int64
    let date: Date
    let restore: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            FileIcon(path: trashed)
            VStack(alignment: .leading, spacing: 2) {
                Text((original as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text((original as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(date, format: .relative(presentation: .named)).font(.callout).foregroundStyle(.secondary)
            Text(size.fileSize).monospacedDigit().frame(minWidth: 72, alignment: .trailing)
            Button("Put Back", action: restore)
        }
        .padding(.vertical, 4)
    }
}
