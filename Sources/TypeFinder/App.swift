import SwiftUI

@main
struct TypeFinderApp: App {
    @State private var model = FinderModel()

    var body: some Scene {
        Window("TypeFinder", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 760, minHeight: 440)
        }
        .defaultSize(width: 1100, height: 700)
        .commands {
            SidebarCommands()
            CommandMenu("Tìm kiếm") {
                Button("Thêm loại file…", systemImage: "plus") { model.beginAdding() }
                    .keyboardShortcut("n")
                Divider()
                Button("Quét lại", systemImage: "arrow.clockwise") { model.scan() }
                    .keyboardShortcut("r")
                Button("Dừng", systemImage: "stop.fill") { model.stop() }
                    .keyboardShortcut(".")
                    .disabled(!model.isScanning)
            }
            CommandMenu("Mục") {
                FileActions(model: model, shortcuts: true)
            }
        }
    }
}

/// Các lệnh trên file đang chọn, dùng chung cho menu "Mục" và menu chuột phải.
struct FileActions: View {
    let model: FinderModel
    var shortcuts = false

    var body: some View {
        Group {
            Button("Mở", systemImage: "arrow.up.forward.app") { model.open(model.selectedItems) }
                .keyboardShortcut(shortcuts ? KeyboardShortcut("o") : nil)
            Button("Xem nhanh", systemImage: "eye") { model.previewURL = model.selectedItems.first?.url }
                .keyboardShortcut(shortcuts ? KeyboardShortcut("y") : nil)
            Button("Hiện trong Finder", systemImage: "finder") { model.reveal(model.selectedItems) }
                .keyboardShortcut(shortcuts ? KeyboardShortcut("r", modifiers: [.command, .shift]) : nil)
            Divider()
            Button("Sao chép đường dẫn", systemImage: "document.on.document") { model.copyPaths(model.selectedItems) }
                .keyboardShortcut(shortcuts ? KeyboardShortcut("c", modifiers: [.command, .option]) : nil)
        }
        .disabled(model.selection.isEmpty)
    }
}
