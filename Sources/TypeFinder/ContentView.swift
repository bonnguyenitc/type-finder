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
                .searchable(text: $model.filter, prompt: "Filter by name")
        }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.scope = .folder(url) }
        }
        .alert("Invalid File Extension", isPresented: $inputIsInvalid) {} message: {
            Text("Enter one extension, such as mp4 or .pdf. Use up to 16 characters, without accents or spaces.")
        }
    }

    private func option(_ scope: Scope) -> some View {
        Label(scope.title, systemImage: scope.symbol).tag(scope)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem {
            Menu {
                Picker("Search in", selection: $model.scope) {
                    option(.home)
                    option(.computer)
                    if case .folder = model.scope { option(model.scope) }
                }
                .pickerStyle(.inline)
                Button("Choose Folder or Drive…", systemImage: "folder.badge.plus") { choosingFolder = true }
            } label: {
                Label(model.scope.title, systemImage: model.scope.symbol).labelStyle(.titleAndIcon)
            }
            .help("Search in")
        }
        ToolbarItem {
            TextField("Extensions", text: $extensionInput, prompt: Text("Other, such as .psd"))
                .textFieldStyle(.plain)
                .padding(.horizontal, 10)
                .frame(width: 170)
                .onSubmit {
                    if model.search(extension: extensionInput) { extensionInput = "" } else { inputIsInvalid = true }
                }
                .help("Type a file extension, then press Return")
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            if model.isScanning {
                Button("Stop", systemImage: "stop.fill") { model.stop() }.help("Stop scanning")
            } else {
                Button("Scan Again", systemImage: "arrow.clockwise") { model.scan() }
                    .help("Scan Again")
                    .disabled(model.category == nil)
            }
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button("Show in Finder", systemImage: "finder") { model.reveal(model.selectedItems) }
                .help("Show the selected files in Finder (⇧⌘R)")
                .disabled(model.selection.isEmpty)
        }
    }
}

private struct Sidebar: View {
    @Bindable var model: FinderModel

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: $model.categoryID) {
                Section("File Types") {
                    ForEach(Category.builtIn) { row($0) }
                }
                if !model.savedCategories.isEmpty {
                    Section("My Types") {
                        ForEach(model.savedCategories) { category in
                            row(category).contextMenu {
                                Button("Edit…", systemImage: "pencil") { model.editing = category }
                                Button("Delete", systemImage: "trash", role: .destructive) { model.remove(category) }
                            }
                        }
                        .onMove { model.moveSaved(from: $0, to: $1) }
                    }
                }
                if !model.customCategories.isEmpty {
                    Section("Other Extensions") {
                        ForEach(model.customCategories) { category in
                            row(category).contextMenu {
                                Button("Remove from List", systemImage: "minus.circle") { model.remove(category) }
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
            Button("Add File Type", systemImage: "plus") { model.beginAdding() }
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
            ContentUnavailableView("Choose a File Type", systemImage: "sidebar.left",
                                   description: Text("Pick one in the sidebar, or type any extension in the toolbar. macOS may ask for access to some folders during the first scan."))
        } else if model.rows.isEmpty {
            if model.isScanning {
                ProgressView("Scanning…")
            } else if !model.filter.isEmpty {
                ContentUnavailableView.search(text: model.filter)
            } else {
                ContentUnavailableView("No Files", systemImage: "doc.questionmark",
                                       description: model.wasStopped ? Text("The scan was stopped before it finished.") : Text("Nothing found in \(model.scope.title)."))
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
            Text("\(model.rows.count) files, \(model.totalSize.formatted(.byteCount(style: .file)))")
            Spacer()
            if model.progress.unreadable > 0, !model.isScanning {
                Button("Results Are Incomplete", systemImage: "exclamationmark.triangle") { showingBlocked = true }
                    .buttonStyle(.borderless)
                    .popover(isPresented: $showingBlocked) { blockedDetails }
            }
            state.foregroundStyle(.secondary)
        }
        .font(.callout)
        .monospacedDigit()
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var state: Text {
        let visited = model.progress.visited
        if model.isScanning { return Text("Scanning, \(visited) items checked") }
        return model.wasStopped ? Text("Stopped after \(visited) items") : Text("\(visited) items checked")
    }

    private var blockedDetails: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(model.progress.unreadable) folders couldn’t be read").font(.headline)
            if model.progress.blockedByPrivacy > 0 {
                Text("macOS blocked \(model.progress.blockedByPrivacy) of them to protect your privacy. Turn on TypeFinder in Full Disk Access, reopen the app, then scan again.")
                Button("Open System Settings") {
                    openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text("Your account doesn’t have the required permission.")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 300, alignment: .leading)
        .padding()
    }
}
