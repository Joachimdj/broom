import BroomCore
import SwiftUI

/// What fills the disk without being in any cleanup list.
struct OtherDataScreen: View {
    let model: AppModel

    var body: some View {
        Group {
            if model.otherData.isEmpty {
                NeedsScan(model: model, title: "Other Data", symbol: "circle.dashed")
            } else {
                List {
                    ForEach(model.otherData) { group in
                        Section {
                            ForEach(group.rows) { row in
                                OtherDataRowView(row: row, symbol: group.kind.symbol) { model.show($0) }
                            }
                        } header: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(group.title)
                                    Spacer()
                                    Text(group.size.fileSize).monospacedDigit()
                                }
                                Text(group.kind.summary).font(.callout).fontWeight(.regular)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                .listStyle(.inset)
                .safeAreaInset(edge: .top, spacing: 0) {
                    OtherDataHeader(size: model.otherData.reduce(0) { $0 + $1.size })
                }
            }
        }
        .navigationTitle("Other Data")
    }
}

private struct OtherDataHeader: View {
    let size: Int64

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                SymbolTile(symbol: "circle.dashed", color: .gray, size: 40)
                Text("Everything that is not in a cleanup list. Broom has no advice here, but you may recognise something you no longer need.")
                    .foregroundStyle(.secondary)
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

private struct OtherDataRowView: View {
    let row: OtherDataRow
    let symbol: String
    let open: (String) -> Void

    var body: some View {
        Button { if let path = row.path { open(path) } } label: {
            HStack(spacing: 12) {
                if let path = row.path {
                    FileIcon(path: path)
                } else {
                    Image(systemName: symbol).font(.title2).foregroundStyle(.secondary).frame(width: 28)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name).lineLimit(1).truncationMode(.middle)
                    Text(row.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 12)
                Text(row.size.fileSize).monospacedDigit()
                Image(systemName: "chevron.forward")
                    .foregroundStyle(.tertiary)
                    .opacity(row.path == nil ? 0 : 1)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let path = row.path { PathMenu(path: path) }
        }
    }
}

private extension OtherDataGroup.Kind {
    var symbol: String {
        switch self {
        case .files: "doc"
        case .appData: "shippingbox"
        case .hidden: "eye.slash"
        case .apps: "square.grid.2x2"
        case .managed: "wrench.and.screwdriver"
        case .shared: "person.2"
        case .trash: "trash"
        case .system: "apple.logo"
        }
    }

    var summary: LocalizedStringKey {
        switch self {
        case .files: "Folders in your home folder. Broom does not know which of these you still need."
        case .appData: "What your apps store in your Library. Look inside the app before you remove anything here."
        case .hidden: "Settings and downloads of developer tools. Finder does not show these folders."
        case .apps: "Remove apps under Applications, together with their data."
        case .managed: "Their own app or command has to clean these. The cleanup lists show how."
        case .shared: "Files that apps and tools installed for every user of this Mac."
        case .trash: "Still takes up space until you empty it."
        case .system: "Belongs to macOS. Leave this alone."
        }
    }
}
