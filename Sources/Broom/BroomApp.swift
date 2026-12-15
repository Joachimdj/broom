import SwiftUI

struct BroomApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Broom", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 580)
                #if DEBUG
                .task { await Snapshots.runIfAsked(model) }
                #endif
        }
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Scan", action: model.startScan)
                    .keyboardShortcut("r")
            }
        }
    }
}
