import BroomCore
import Foundation
import Observation

/// One row with its checkbox. Kept as an object so ticking it only redraws that row.
@MainActor @Observable
final class ItemModel: Identifiable {
    nonisolated let id: String
    let item: CleanupItem
    @ObservationIgnored weak var owner: CategoryModel?
    var isSelected: Bool {
        didSet { if isSelected != oldValue { owner?.updateSelection() } }
    }

    init(_ item: CleanupItem, owner: CategoryModel) {
        id = item.id
        self.item = item
        self.owner = owner
        isSelected = item.isSelectedByDefault
    }
}

struct ItemSection: Identifiable {
    let title: String
    let size: Int64
    let items: [ItemModel]
    var id: String { title }
}

enum ItemOrder: String, CaseIterable, Identifiable {
    case size, oldest, name

    var id: String { rawValue }
    var title: String {
        switch self {
        case .size: "Size"
        case .oldest: "Oldest First"
        case .name: "Name"
        }
    }
}

@MainActor @Observable
final class CategoryModel: Identifiable {
    nonisolated let category: CleanupCategory
    private(set) var sections: [ItemSection] = []
    /// What Broom can remove itself.
    private(set) var removableSize: Int64 = 0
    /// What only another tool can remove.
    private(set) var manualSize: Int64 = 0
    private(set) var itemCount = 0
    private(set) var selectedSize: Int64 = 0
    private(set) var selectedCount = 0

    var query = "" { didSet { if query != oldValue { arrange() } } }
    var order = ItemOrder.size { didSet { if order != oldValue { arrange() } } }

    @ObservationIgnored private var items: [ItemModel] = []
    @ObservationIgnored private var isBatching = false

    nonisolated var id: String { category.id }

    init(_ category: CleanupCategory, items: [CleanupItem]) {
        self.category = category
        self.items = items.map { ItemModel($0, owner: self) }
        refresh()
    }

    var allItems: [CleanupItem] { items.map(\.item) }
    var selectedItems: [CleanupItem] { items.filter(\.isSelected).map(\.item) }

    /// Changes what is visible now, so a search narrows it down.
    func selectVisible(_ isSelected: Bool) {
        batch {
            for row in sections.flatMap(\.items) where row.item.isRemovable { row.isSelected = isSelected }
        }
    }

    func selectRecommended() {
        batch { for row in items { row.isSelected = row.item.isSelectedByDefault } }
    }

    /// Also drops items inside a folder that was removed as a whole.
    func remove(_ ids: Set<String>, insideOf folders: [String] = []) {
        items.removeAll { row in
            ids.contains(row.id) || folders.contains { row.item.path == $0 || row.item.path.hasPrefix($0 + "/") }
        }
        refresh()
    }

    /// Puts items back after an undo, unticked so they are not removed again by accident.
    func insert(_ restored: [CleanupItem]) {
        let known = Set(items.map(\.id))
        for item in restored where !known.contains(item.id) {
            let row = ItemModel(item, owner: self)
            row.isSelected = false
            items.append(row)
        }
        refresh()
    }

    func updateSelection() {
        guard !isBatching else { return }
        let selected = items.filter(\.isSelected)
        selectedCount = selected.count
        selectedSize = selected.reduce(0) { $0 + $1.item.size }
    }

    private func batch(_ change: () -> Void) {
        isBatching = true
        change()
        isBatching = false
        updateSelection()
    }

    private func refresh() {
        itemCount = items.count
        removableSize = items.filter(\.item.isRemovable).reduce(0) { $0 + $1.item.size }
        manualSize = items.filter { !$0.item.isRemovable }.reduce(0) { $0 + $1.item.size }
        updateSelection()
        arrange()
    }

    private func arrange() {
        let visible = query.isEmpty ? items : items.filter {
            $0.item.title.localizedStandardContains(query) || $0.item.path.localizedStandardContains(query)
        }
        let sorted = visible.sorted { first, second in
            switch order {
            case .size: first.item.size > second.item.size
            case .oldest: (first.item.modified ?? .distantFuture) < (second.item.modified ?? .distantFuture)
            case .name: first.item.title.localizedStandardCompare(second.item.title) == .orderedAscending
            }
        }
        sections = Dictionary(grouping: sorted, by: \.item.group)
            .map { ItemSection(title: $0.key, size: $0.value.reduce(0) { $0 + $1.item.size }, items: $0.value) }
            .sorted { first, second in
                // What Broom cannot remove goes last.
                let canRemove = (first.items.contains(where: \.item.isRemovable), second.items.contains(where: \.item.isRemovable))
                return canRemove.0 == canRemove.1 ? first.size > second.size : canRemove.0
            }
    }
}
