import SwiftUI

/// Sheet dùng chung cho thêm và sửa loại file.
struct CategoryEditor: View {
    @State var category: Category
    let isNew: Bool
    let save: (Category) -> Void

    @State private var extensions: String
    @Environment(\.dismiss) private var dismiss

    private static let symbols: [(name: String, label: String)] = [
        ("doc", String(localized: "Documents")),
        ("paintpalette", String(localized: "Design")),
        ("cube", String(localized: "3D")),
        ("chevron.left.forwardslash.chevron.right", String(localized: "Source code")),
        ("textformat", String(localized: "Fonts")),
        ("book", String(localized: "Books")),
        ("tablecells", String(localized: "Spreadsheets")),
        ("camera", String(localized: "Camera")),
        ("waveform", String(localized: "Sound")),
        ("app", String(localized: "Apps")),
        ("terminal", String(localized: "Command line")),
        ("externaldrive", String(localized: "Drive")),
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
                TextField("Name", text: $category.title, prompt: Text("Design"))
                TextField("Extensions", text: $extensions, prompt: Text("psd, ai, fig"))
            } header: {
                isNew ? Text("Add File Type") : Text("Edit File Type")
            } footer: {
                if parsed.invalid.isEmpty {
                    Text("Separate extensions with commas or spaces.").foregroundStyle(.secondary)
                } else {
                    Label("Can’t use: \(parsed.invalid.joined(separator: ", ")). Each extension can have up to 16 characters, without accents.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }
            Section("Icon") {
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
                Button("Cancel", role: .cancel) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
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
