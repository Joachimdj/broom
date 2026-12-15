import BroomCore
import SwiftUI

/// Always shown before anything is removed.
struct ConfirmSheet: View {
    let model: AppModel
    let request: CleanRequest
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if request.items.isEmpty {
                Text("These are in use").font(.title2.bold())
            } else {
                Text("Remove \(request.items.count.counted("item")), \(request.size.fileSize)?").font(.title2.bold())
            }
            if !request.trashItems.isEmpty {
                ConfirmList(
                    title: "Moves to the Trash", symbol: "trash", color: .accentColor, items: request.trashItems)
            }
            if !request.permanentItems.isEmpty {
                ConfirmList(
                    title: "Deleted for good, without the Trash", symbol: "exclamationmark.triangle.fill",
                    color: .red, items: request.permanentItems)
            }
            if !request.inUse.isEmpty {
                ConfirmList(
                    title: "Left out, because the app is running", symbol: "app.badge", color: .orange,
                    items: request.inUse)
                Text("Quit the app and choose Clean again to include them. An app can also run without a window.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if !request.trashItems.isEmpty {
                Text("You can put things back from the Trash. The space is free once the Trash is emptied.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button(request.items.isEmpty ? "Close" : "Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if !request.items.isEmpty {
                    ConfirmButton(hasTrash: !request.trashItems.isEmpty, hasPermanent: !request.permanentItems.isEmpty) {
                        Task { await model.perform(request) }
                    }
                }
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 520)
    }
}

private struct ConfirmButton: View {
    let hasTrash: Bool
    let hasPermanent: Bool
    let action: () -> Void

    var body: some View {
        Button(hasPermanent ? (hasTrash ? "Remove" : "Delete") : "Move to Trash",
               role: hasPermanent ? .destructive : nil, action: action)
            .buttonStyle(.borderedProminent)
            .tint(hasPermanent ? Color.red : .accentColor)
    }
}

private struct ConfirmList: View {
    let title: LocalizedStringKey
    let symbol: String
    let color: Color
    let items: [CleanupItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.headline).foregroundStyle(color)
            ScrollView {
                // Not lazy: a lazy stack in a sheet this size sends the layout in circles.
                VStack(spacing: 6) {
                    ForEach(items) { item in
                        HStack {
                            Text(item.title).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(item.size.fileSize).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .help(item.path)
                    }
                }
                .padding(12)
            }
            .frame(height: min(CGFloat(items.count) * 23 + 20, 190))
            .background(.quinary, in: .rect(cornerRadius: 10))
        }
    }
}

struct OutcomeSheet: View {
    let model: AppModel
    let outcome: CleanOutcome
    @State private var isConfirmingEmpty = false
    @Environment(\.dismiss) private var dismiss

    private var report: CleanReport { outcome.report }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            OutcomeSummary(trashed: report.trashedBytes, deleted: report.deletedBytes)
            if !report.failures.isEmpty { FailureList(failures: report.failures) }
            HStack {
                if !report.records.isEmpty {
                    Button("Undo") {
                        dismiss()
                        Task { await model.restore(report.records, of: outcome.items) }
                    }
                }
                Spacer()
                if !report.records.isEmpty {
                    Button("Empty Trash…") { isConfirmingEmpty = true }
                }
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 480)
        .modifier(EmptyTrashDialog(model: model, isPresented: $isConfirmingEmpty))
    }
}

private struct OutcomeSummary: View {
    let trashed: Int64
    let deleted: Int64

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if trashed == 0 && deleted == 0 {
                Text("Nothing was removed").font(.title2.bold())
            }
            if deleted > 0 {
                Text("\(deleted.fileSize) deleted").font(.title2.bold())
            }
            if trashed > 0 {
                Text("\(trashed.fileSize) moved to the Trash").font(.title2.bold())
                Text("Empty the Trash to get the space back.").foregroundStyle(.secondary)
            }
        }
    }
}

private struct FailureList: View {
    let failures: [CleanFailure]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("\(failures.count) could not be removed", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(failures) { failure in
                        VStack(alignment: .leading, spacing: 1) {
                            Text((failure.path as NSString).lastPathComponent).lineLimit(1)
                            Text(failure.reason).font(.callout).foregroundStyle(.secondary)
                        }
                        .contextMenu { PathMenu(path: failure.path) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            .frame(maxHeight: 180)
            .background(.quinary, in: .rect(cornerRadius: 10))
        }
    }
}

struct EmptyTrashDialog: ViewModifier {
    let model: AppModel
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content.confirmationDialog("Empty the Trash?", isPresented: $isPresented) {
            Button("Empty Trash", role: .destructive) { Task { await model.emptyTrash() } }
        } message: {
            Text("This deletes everything in the Trash for good, also things you put there yourself.")
        }
    }
}
