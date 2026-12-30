import SwiftUI

/// Sheet dùng chung cho thêm và sửa loại file.
struct CategoryEditor: View {
    @State var category: Category
    let isNew: Bool
    let save: (Category) -> Void

    @State private var extensions: String
    @Environment(\.dismiss) private var dismiss

    private static let symbols: [(name: String, label: String)] = [
        ("doc", "Tài liệu"), ("paintpalette", "Thiết kế"), ("cube", "3D"), ("chevron.left.forwardslash.chevron.right", "Mã nguồn"),
        ("textformat", "Phông chữ"), ("book", "Sách"), ("tablecells", "Bảng tính"), ("camera", "Máy ảnh"),
        ("waveform", "Âm thanh"), ("app", "Ứng dụng"), ("terminal", "Dòng lệnh"), ("externaldrive", "Ổ đĩa"),
    ]

    init(category: Category, isNew: Bool, save: @escaping (Category) -> Void) {
        _category = State(initialValue: category)
        _extensions = State(initialValue: category.extensions.joined(separator: ", "))
        self.isNew = isNew
        self.save = save
    }

    private var title: String { category.title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let parsed = FileExtension.parse(extensions)
        Form {
            Section {
                TextField("Tên", text: $category.title, prompt: Text("Thiết kế"))
                TextField("Đuôi file", text: $extensions, prompt: Text("psd, ai, fig"))
            } header: {
                Text(isNew ? "Thêm loại file" : "Sửa loại file")
            } footer: {
                if parsed.invalid.isEmpty {
                    Text("Ngăn cách các đuôi bằng dấu phẩy hoặc khoảng trắng.").foregroundStyle(.secondary)
                } else {
                    Label("Không dùng được: \(parsed.invalid.joined(separator: ", ")). Mỗi đuôi tối đa 16 ký tự, không dấu.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }
            Section("Biểu tượng") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 8) {
                    ForEach(Self.symbols, id: \.name) { symbolButton($0.name, label: $0.label) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Hủy", role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Lưu") {
                    category.title = title
                    category.extensions = parsed.valid
                    save(category)
                    dismiss()
                }
                .disabled(title.isEmpty || parsed.valid.isEmpty || !parsed.invalid.isEmpty)
            }
        }
    }

    private func symbolButton(_ name: String, label: String) -> some View {
        let selected = category.symbol == name
        return Button { category.symbol = name } label: {
            Image(systemName: name)
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: 32)
                .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
