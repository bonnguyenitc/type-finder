import AppKit
import Observation
import SwiftUI

struct Category: Identifiable, Hashable, Codable, Sendable {
    let id: String
    var title: String
    var symbol: String
    var extensions: [String]

    static let builtIn = [
        Category(id: "video", title: String(localized: "Video"), symbol: "film", extensions: ["mp4", "mov", "m4v", "mkv", "avi", "webm"]),
        Category(id: "pdf", title: String(localized: "PDF"), symbol: "text.document", extensions: ["pdf"]),
        Category(id: "image", title: String(localized: "Images"), symbol: "photo", extensions: ["jpg", "jpeg", "png", "heic", "gif", "webp", "tiff", "tif", "bmp"]),
        Category(id: "audio", title: String(localized: "Audio"), symbol: "music.note", extensions: ["mp3", "m4a", "wav", "aac", "flac", "aiff", "ogg"]),
        Category(id: "document", title: String(localized: "Documents"), symbol: "doc.richtext",
                 extensions: ["doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "rtf", "csv", "epub"]),
        Category(id: "archive", title: String(localized: "Archives"), symbol: "archivebox", extensions: ["zip", "rar", "7z", "gz", "tar", "dmg", "iso"]),
    ]

    static func custom(_ ext: String) -> Category {
        Category(id: "." + ext, title: "." + ext, symbol: "doc", extensions: [ext])
    }
}

enum Scope: Hashable {
    case home, computer, folder(URL)

    var root: String {
        switch self {
        case .home: NSHomeDirectory()
        case .computer: FileScanner.dataVolume
        case .folder(let url): url.path
        }
    }

    var title: String {
        switch self {
        case .home: String(localized: "Home")
        case .computer: String(localized: "This Mac")
        case .folder(let url): FileManager.default.displayName(atPath: url.path(percentEncoded: false))
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .computer: "desktopcomputer"
        case .folder: "folder"
        }
    }
}

struct FileSort: Equatable, Sendable {
    let column: FileColumn
    let ascending: Bool

    func areInOrder(_ a: FileItem, _ b: FileItem) -> Bool {
        let (a, b) = ascending ? (a, b) : (b, a)
        return switch column {
        case .name: a.name.localizedStandardCompare(b.name) == .orderedAscending
        case .folder: a.folder.localizedStandardCompare(b.folder) == .orderedAscending
        case .size: a.size < b.size
        case .modified: a.modified < b.modified
        }
    }
}

@MainActor @Observable
final class FinderModel {
    var categoryID: Category.ID? { didSet { if categoryID != oldValue { selectionChanged() } } }
    var scope = Scope.home { didSet { if scope != oldValue, !scannedExtensions.isEmpty { scan() } } }
    var filter = "" { didSet { if filter != oldValue { refresh(after: .milliseconds(150)) } } }
    var sort = FileSort(column: .modified, ascending: false) { didSet { if sort != oldValue { refresh() } } }
    var selection = Set<FileItem.ID>() {
        didSet { if selection != oldValue, previewURL != nil { previewURL = selectedItems.first?.url } }
    }
    var previewURL: URL?

    /// Loại đang mở trong sheet thêm hoặc sửa.
    var editing: Category?

    /// Loại người dùng tự tạo, được lưu lại.
    private(set) var savedCategories: [Category] {
        didSet { defaults.set(try? JSONEncoder().encode(savedCategories), forKey: Self.savedKey) }
    }
    /// Đuôi gõ nhanh trên thanh công cụ, chỉ còn đến khi thoát app.
    private(set) var customCategories: [Category] = []
    private(set) var rows: [FileItem] = []
    /// Tăng mỗi khi `rows` đổi, để bảng khỏi so sánh từng dòng.
    private(set) var revision = 0
    private(set) var totalSize: Int64 = 0
    private(set) var counts: [String: Int] = [:]
    private(set) var progress = FileScanner.Update()
    private(set) var isScanning = false
    private(set) var wasStopped = false

    private static let savedKey = "categories"
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var found: [String: [FileItem]] = [:]
    @ObservationIgnored private var scannedExtensions = Set<String>()
    /// `rows` đang ứng với cách xem nào và đã gồm bao nhiêu file nguồn.
    @ObservationIgnored private var shown: (view: Arrangement, count: Int)?
    @ObservationIgnored private var scanner: FileScanner?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        savedCategories = defaults.data(forKey: Self.savedKey).flatMap { try? JSONDecoder().decode([Category].self, from: $0) } ?? []
    }

    private var allCategories: [Category] { Category.builtIn + savedCategories + customCategories }
    var category: Category? { allCategories.first { $0.id == categoryID } }
    var selectedItems: [FileItem] { selection.isEmpty ? [] : rows.filter { selection.contains($0.id) } }

    func count(_ category: Category) -> Int { category.extensions.reduce(0) { $0 + (counts[$1] ?? 0) } }

    // MARK: Loại file tự tạo

    func beginAdding() {
        if editing == nil { editing = Category(id: UUID().uuidString, title: "", symbol: "doc", extensions: []) }
    }

    /// Thêm mới hoặc thay loại có cùng id, rồi chọn nó.
    func save(_ category: Category) {
        if let index = savedCategories.firstIndex(where: { $0.id == category.id }) {
            savedCategories[index] = category
        } else {
            savedCategories.append(category)
        }
        if categoryID == category.id { selectionChanged() } else { categoryID = category.id }
    }

    func moveSaved(from source: IndexSet, to destination: Int) { savedCategories.move(fromOffsets: source, toOffset: destination) }

    func remove(_ category: Category) {
        savedCategories.removeAll { $0.id == category.id }
        customCategories.removeAll { $0.id == category.id }
        if categoryID == category.id { categoryID = nil }
    }

    // MARK: Quét

    /// Trả về false nếu đuôi không hợp lệ.
    func search(extension input: String) -> Bool {
        guard let ext = FileExtension.normalize(input) else { return false }
        if let existing = allCategories.first(where: { $0.extensions == [ext] }) {
            categoryID = existing.id
            return true
        }
        let category = Category.custom(ext)
        customCategories.append(category)
        categoryID = category.id
        return true
    }

    func scan() {
        stop()
        wasStopped = false
        isScanning = true
        found = [:]
        counts = [:]
        progress = FileScanner.Update()
        selection = []
        showRows([])
        scannedExtensions = Set(allCategories.flatMap(\.extensions))
        let scanner = FileScanner(root: scope.root, extensions: scannedExtensions)
        self.scanner = scanner
        scanTask = Task { await follow(scanner) }
    }

    func stop() {
        guard isScanning else { return }
        scanner?.cancel()
        scanTask?.cancel()
        isScanning = false
        wasStopped = true
    }

    private func follow(_ scanner: FileScanner) async {
        while !Task.isCancelled {
            var update = scanner.drain()
            let items = update.items
            update.items = []
            progress = update
            for item in items { found[item.ext, default: []].append(item) }
            for (ext, list) in found where counts[ext] != list.count { counts[ext] = list.count }
            let added = items.filter { category?.extensions.contains($0.ext) == true }
            if !added.isEmpty || update.finished {
                refresh(adding: added)
                await refreshTask?.value
            }
            if update.finished {
                if !Task.isCancelled { isScanning = false }
                return
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func selectionChanged() {
        selection = []
        guard let category else { return showRows([]) }
        if scannedExtensions.isSuperset(of: category.extensions) { refresh() } else { scan() }
    }

    // MARK: Danh sách đang hiện

    struct Arrangement: Equatable, Sendable {
        let category: Category
        let filter: String
        let sort: FileSort
    }

    /// `added` là phần vừa quét được; nếu bảng đang hiện đủ phần còn lại thì chỉ ghép thêm thay vì làm lại từ đầu.
    private func refresh(adding added: [FileItem] = [], after delay: Duration = .zero) {
        refreshTask?.cancel()
        guard let category else { return }
        let view = Arrangement(category: category, filter: filter, sort: sort)
        let total = count(category)
        let canAppend = !added.isEmpty && shown?.view == view && shown?.count == total - added.count
        let sorted = canAppend ? rows : []
        let rest = canAppend ? [added] : category.extensions.compactMap { found[$0] }
        refreshTask = Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard let result = await Self.arrange(rest, onto: sorted, view: view), !Task.isCancelled else { return }
            showRows(result.rows, size: result.size)
            shown = (view, total)
        }
    }

    /// `sorted` phải lọc và sắp theo `view` rồi. sort() gần tuyến tính khi phần lớn dữ liệu đã có thứ tự.
    @concurrent nonisolated static func arrange(_ source: [[FileItem]], onto sorted: [FileItem] = [],
                                                view: Arrangement) async -> (rows: [FileItem], size: Int64)? {
        if Task.isCancelled { return nil }
        var rows = Array(source.joined())
        if !view.filter.isEmpty { rows.removeAll { !$0.name.localizedStandardContains(view.filter) } }
        if Task.isCancelled { return nil }
        rows = sorted + rows
        rows.sort(by: view.sort.areInOrder)
        return (rows, rows.reduce(0) { $0 + $1.size })
    }

    private func showRows(_ rows: [FileItem], size: Int64 = 0) {
        refreshTask?.cancel() // kết quả cũ đang tính không được đè lên danh sách mới
        shown = nil
        self.rows = rows
        revision += 1
        totalSize = size
    }

    // MARK: Thao tác trên file

    func open(_ items: [FileItem]) { for item in items { NSWorkspace.shared.open(item.url) } }
    func reveal(_ items: [FileItem]) { NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url)) }
    func copyPaths(_ items: [FileItem]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(items.map(\.path).joined(separator: "\n"), forType: .string)
    }
    func togglePreview() { previewURL = previewURL == nil ? selectedItems.first?.url : nil }
}
