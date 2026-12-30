import SwiftUI

@main
struct TypeFinderApp: App {
    @State private var model = FinderModel()
    @State private var language = AppLanguage.current

    var body: some Scene {
        Window("TypeFinder", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 760, minHeight: 440)
        }
        .defaultSize(width: 1100, height: 700)
        .onChange(of: language) { language.apply() }
        .commands {
            SidebarCommands()
            CommandMenu("Search") {
                Button("Add File Type…", systemImage: "plus") { model.beginAdding() }
                    .keyboardShortcut("n")
                Divider()
                Button("Scan Again", systemImage: "arrow.clockwise") { model.scan() }
                    .keyboardShortcut("r")
                Button("Stop", systemImage: "stop.fill") { model.stop() }
                    .keyboardShortcut(".")
                    .disabled(!model.isScanning)
            }
            CommandMenu("Item") {
                FileActions(model: model, shortcuts: true)
            }
            CommandMenu("Language") {
                Picker("Language", selection: $language) {
                    ForEach(AppLanguage.allCases, id: \.self) { $0.title }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        }
    }
}

/// Các lệnh trên file đang chọn, dùng chung cho menu "Item" và menu chuột phải.
struct FileActions: View {
    let model: FinderModel
    var shortcuts = false

    var body: some View {
        Group {
            Button("Open", systemImage: "arrow.up.forward.app") { model.open(model.selectedItems) }
                .keyboardShortcut(shortcuts ? KeyboardShortcut("o") : nil)
            Button("Quick Look", systemImage: "eye") { model.previewURL = model.selectedItems.first?.url }
                .keyboardShortcut(shortcuts ? KeyboardShortcut("y") : nil)
            Button("Show in Finder", systemImage: "finder") { model.reveal(model.selectedItems) }
                .keyboardShortcut(shortcuts ? KeyboardShortcut("r", modifiers: [.command, .shift]) : nil)
            Divider()
            Button("Copy Path", systemImage: "document.on.document") { model.copyPaths(model.selectedItems) }
                .keyboardShortcut(shortcuts ? KeyboardShortcut("c", modifiers: [.command, .option]) : nil)
        }
        .disabled(model.selection.isEmpty)
    }
}
