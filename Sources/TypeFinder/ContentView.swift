import QuickLook
import SwiftUI

struct ContentView: View {
    @Bindable var model: FinderModel
    @State private var extensionInput = ""
    @State private var inputIsInvalid = false
    @State private var choosingFolder = false

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 300)
        } detail: {
            Results(model: model)
                .navigationTitle(model.category?.title ?? "TypeFinder")
                .navigationSubtitle(model.scope.title)
                .toolbar { toolbar }
                .searchable(text: $model.filter, prompt: "Lọc theo tên")
        }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.scope = .folder(url) }
        }
        .alert("Đuôi file không hợp lệ", isPresented: $inputIsInvalid) {} message: {
            Text("Nhập một đuôi như mp4 hoặc .pdf, tối đa 16 ký tự, không dấu và không có khoảng trắng.")
        }
    }

    private func option(_ scope: Scope) -> some View {
        Label(scope.title, systemImage: scope.symbol).tag(scope)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem {
            Menu {
                Picker("Nơi tìm", selection: $model.scope) {
                    option(.home)
                    option(.computer)
                    if case .folder = model.scope { option(model.scope) }
                }
                .pickerStyle(.inline)
                Button("Chọn thư mục hoặc ổ…", systemImage: "folder.badge.plus") { choosingFolder = true }
            } label: {
                Label(model.scope.title, systemImage: model.scope.symbol).labelStyle(.titleAndIcon)
            }
            .help("Nơi tìm")
        }
        ToolbarItem {
            TextField("Đuôi file", text: $extensionInput, prompt: Text("Đuôi khác, ví dụ .psd"))
                .textFieldStyle(.plain)
                .padding(.horizontal, 10)
                .frame(width: 170)
                .onSubmit {
                    if model.search(extension: extensionInput) { extensionInput = "" } else { inputIsInvalid = true }
                }
                .help("Nhập đuôi file rồi nhấn Return")
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            if model.isScanning {
                Button("Dừng", systemImage: "stop.fill") { model.stop() }.help("Dừng quét")
            } else {
                Button("Quét lại", systemImage: "arrow.clockwise") { model.scan() }
                    .help("Quét lại")
                    .disabled(model.category == nil)
            }
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button("Hiện trong Finder", systemImage: "finder") { model.reveal(model.selectedItems) }
                .help("Hiện file đang chọn trong Finder (⇧⌘R)")
                .disabled(model.selection.isEmpty)
        }
    }
}

private struct Sidebar: View {
    @Bindable var model: FinderModel

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: $model.categoryID) {
                Section("Loại file") {
                    ForEach(Category.builtIn) { row($0) }
                }
                if !model.savedCategories.isEmpty {
                    Section("Của tôi") {
                        ForEach(model.savedCategories) { category in
                            row(category).contextMenu {
                                Button("Sửa…", systemImage: "pencil") { model.editing = category }
                                Button("Xóa", systemImage: "trash", role: .destructive) { model.remove(category) }
                            }
                        }
                        .onMove { model.moveSaved(from: $0, to: $1) }
                    }
                }
                if !model.customCategories.isEmpty {
                    Section("Đuôi khác") {
                        ForEach(model.customCategories) { category in
                            row(category).contextMenu {
                                Button("Bỏ khỏi danh sách", systemImage: "minus.circle") { model.remove(category) }
                            }
                        }
                    }
                }
            }
            .onChange(of: model.categoryID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
        .safeAreaBar(edge: .bottom) {
            Button("Thêm loại file", systemImage: "plus") { model.beginAdding() }
                .buttonStyle(.borderless)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
        .sheet(item: $model.editing) { category in
            CategoryEditor(category: category, isNew: !model.savedCategories.contains { $0.id == category.id }, save: model.save)
        }
    }

    private func row(_ category: Category) -> some View {
        Label(category.title, systemImage: category.symbol)
            .badge(model.count(category))
            .help(category.extensions.map { "." + $0 }.joined(separator: "  "))
    }
}

private struct Results: View {
    @Bindable var model: FinderModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        FileTable(model: model)
            .opacity(model.rows.isEmpty ? 0 : 1)
            .overlay { emptyState }
            .safeAreaBar(edge: .bottom) {
                if model.category != nil { StatusBar(model: model) }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: model.isScanning)
            .quickLookPreview($model.previewURL)
    }

    @ViewBuilder private var emptyState: some View {
        if model.category == nil {
            ContentUnavailableView("Chọn một loại file", systemImage: "sidebar.left",
                                   description: Text("Chọn ở thanh bên hoặc nhập đuôi bất kỳ trên thanh công cụ. macOS có thể hỏi quyền đọc một số thư mục trong lần quét đầu."))
        } else if model.rows.isEmpty {
            if model.isScanning {
                ProgressView("Đang quét…")
            } else if !model.filter.isEmpty {
                ContentUnavailableView.search(text: model.filter)
            } else {
                ContentUnavailableView("Không có file nào", systemImage: "doc.questionmark",
                                       description: Text(model.wasStopped ? "Lượt quét đã dừng giữa chừng." : "Không tìm thấy trong \(model.scope.title)."))
            }
        }
    }
}

private struct StatusBar: View {
    let model: FinderModel
    @Environment(\.openURL) private var openURL
    @State private var showingBlocked = false

    var body: some View {
        HStack(spacing: 8) {
            if model.isScanning { ProgressView().controlSize(.small) }
            Text("\(model.rows.count.formatted()) file, \(model.totalSize.formatted(.byteCount(style: .file)))")
            Spacer()
            if model.progress.unreadable > 0, !model.isScanning {
                Button("Kết quả chưa đủ", systemImage: "exclamationmark.triangle") { showingBlocked = true }
                    .buttonStyle(.borderless)
                    .popover(isPresented: $showingBlocked) { blockedDetails }
            }
            Text(state).foregroundStyle(.secondary)
        }
        .font(.callout)
        .monospacedDigit()
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var state: String {
        let visited = model.progress.visited.formatted()
        if model.isScanning { return "Đang quét, đã xem \(visited) mục" }
        return model.wasStopped ? "Đã dừng sau \(visited) mục" : "Đã xem \(visited) mục"
    }

    private var blockedDetails: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(model.progress.unreadable.formatted()) thư mục không đọc được").font(.headline)
            if model.progress.blockedByPrivacy > 0 {
                Text("macOS chặn \(model.progress.blockedByPrivacy.formatted()) thư mục trong số đó vì quyền riêng tư. Bật TypeFinder trong Quyền truy cập toàn bộ ổ đĩa, mở lại app rồi quét lại.")
                Button("Mở Cài đặt hệ thống") {
                    openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text("Tài khoản của bạn không có quyền đọc các thư mục này.")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 300, alignment: .leading)
        .padding()
    }
}
