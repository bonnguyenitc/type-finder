import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// NSTableView thay cho Table của SwiftUI: Table diff từng dòng ở mỗi lần cập nhật nên treo app với vài nghìn file,
/// còn reloadData() chỉ dựng các dòng đang hiện.
struct FileTable: NSViewRepresentable {
    let model: FinderModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = KeyTable()
        let coordinator = context.coordinator
        for column in FileColumn.allCases {
            let item = NSTableColumn(identifier: .init(column.rawValue))
            item.title = column.title
            item.minWidth = column.minWidth
            item.maxWidth = column.maxWidth
            item.width = column.width
            item.sortDescriptorPrototype = NSSortDescriptor(key: column.rawValue, ascending: column == .name || column == .folder)
            if column == .size { item.headerCell.alignment = .right }
            table.addTableColumn(item)
        }
        table.sortDescriptors = [NSSortDescriptor(key: model.sort.column.rawValue, ascending: model.sort.ascending)]
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.autosaveName = "files"
        table.autosaveTableColumns = true
        table.setDraggingSourceOperationMask([.copy, .link, .generic], forLocal: false)
        table.setAccessibilityLabel(String(localized: "File list"))
        table.dataSource = coordinator
        table.delegate = coordinator
        table.target = coordinator
        table.doubleAction = #selector(Coordinator.openClicked)
        table.model = model
        coordinator.table = table

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.show(model.rows, revision: model.revision, category: model.categoryID)
    }

    @MainActor final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let model: FinderModel
        weak var table: NSTableView?
        private var rows: [FileItem] = []
        private var revision = -1
        private var category: Category.ID?
        private var restoring = false

        init(model: FinderModel) { self.model = model }

        func show(_ rows: [FileItem], revision: Int, category: Category.ID?) {
            guard revision != self.revision, let table else { return }
            self.revision = revision
            self.rows = rows
            restoring = true
            table.reloadData()
            let selected = model.selection
            table.selectRowIndexes(selected.isEmpty ? [] : IndexSet(rows.indices.filter { selected.contains(rows[$0].id) }), byExtendingSelection: false)
            restoring = false
            if category != self.category {
                self.category = category
                table.scrollRowToVisible(0)
            }
        }

        @objc func openClicked() {
            guard let table, table.clickedRow >= 0 else { return }
            model.open(model.selectedItems)
        }

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? { rows[row].url as NSURL }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !restoring, let table else { return }
            model.selection = Set(table.selectedRowIndexes.map { rows[$0].id })
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard let first = tableView.sortDescriptors.first, let column = first.key.flatMap(FileColumn.init) else { return }
            model.sort = FileSort(column: column, ascending: first.ascending)
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn, let column = FileColumn(rawValue: tableColumn.identifier.rawValue) else { return nil }
            let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? NSTableCellView ?? makeCell(column)
            let item = rows[row]
            cell.textField?.stringValue = column.text(item)
            cell.toolTip = column == .folder ? item.folder : column == .name ? item.name : nil
            if column == .name { cell.imageView?.image = FileIcon.image(for: item) }
            return cell
        }

        private func makeCell(_ column: FileColumn) -> NSTableCellView {
            let cell = NSTableCellView(), text = NSTextField(labelWithString: "")
            cell.identifier = .init(column.rawValue)
            text.lineBreakMode = .byTruncatingMiddle
            text.translatesAutoresizingMaskIntoConstraints = false
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            cell.addSubview(text)
            cell.textField = text
            var leading = text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2)
            if column == .name {
                let image = NSImageView()
                image.translatesAutoresizingMaskIntoConstraints = false
                image.setAccessibilityElement(false)
                cell.addSubview(image)
                cell.imageView = image
                leading = text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6)
                NSLayoutConstraint.activate([
                    image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                    image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    image.widthAnchor.constraint(equalToConstant: 16),
                    image.heightAnchor.constraint(equalToConstant: 16),
                ])
            } else {
                text.textColor = .secondaryLabelColor
            }
            if column == .size || column == .modified {
                text.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            }
            if column == .size { text.alignment = .right }
            NSLayoutConstraint.activate([
                leading,
                text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }
    }
}

enum FileColumn: String, CaseIterable, Sendable {
    case name, folder, size, modified

    var title: String {
        switch self {
        case .name: String(localized: "Name")
        case .folder: String(localized: "Folder")
        case .size: String(localized: "Size")
        case .modified: String(localized: "Date Modified")
        }
    }

    var width: CGFloat {
        switch self {
        case .name: 240
        case .folder: 220
        case .size: 90
        case .modified: 140
        }
    }

    var minWidth: CGFloat { self == .size ? 80 : self == .modified ? 150 : 120 }
    /// Cột dung lượng và ngày không cần rộng thêm, phần dư dành cho tên và thư mục.
    var maxWidth: CGFloat {
        switch self {
        case .name, .folder: .greatestFiniteMagnitude
        case .size: 110
        case .modified: 180
        }
    }

    func text(_ item: FileItem) -> String {
        switch self {
        case .name: item.name
        case .folder: (item.folder as NSString).abbreviatingWithTildeInPath
        case .size: item.isPackage ? "--" : item.size.formatted(.byteCount(style: .file))
        case .modified: item.modified.formatted(date: .numeric, time: .shortened)
        }
    }
}

private final class KeyTable: NSTableView, NSMenuItemValidation {
    weak var model: FinderModel?

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " ", selectedRow >= 0 { model?.togglePreview() } else { super.keyDown(with: event) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let row = row(at: convert(event.locationInWindow, from: nil))
        guard row >= 0, let model else { return nil }
        if !selectedRowIndexes.contains(row) { selectRowIndexes([row], byExtendingSelection: false) }
        return NSHostingMenu(rootView: FileActions(model: model))
    }

    @objc func copy(_ sender: Any?) {
        guard let model else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(model.selectedItems.map { $0.url as NSURL })
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool { item.action != #selector(copy(_:)) || selectedRow >= 0 }
}

@MainActor private enum FileIcon {
    private static var cache: [String: NSImage] = [:]

    static func image(for item: FileItem) -> NSImage {
        let key = item.isPackage ? item.path : item.ext
        if let image = cache[key] { return image }
        let image = item.isPackage ? NSWorkspace.shared.icon(forFile: item.path)
            : NSWorkspace.shared.icon(for: UTType(filenameExtension: item.ext) ?? .data)
        cache[key] = image
        return image
    }
}
