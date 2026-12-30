import Foundation
import Testing
@testable import TypeFinder

@Test(arguments: [FileColumn.name, .folder, .size, .modified], [true, false])
func appendingMatchesArrangingFromScratch(column: FileColumn, ascending: Bool) async throws {
    let items = (0..<500).map { i in
        FileItem(id: i, folder: "/f\(i * 13 % 500)", name: "\(i % 3 == 0 ? "phim" : "ảnh") \(i * 7 % 500).mp4", ext: "mp4",
                 size: Int64(i * 11 % 500), modified: Date(timeIntervalSince1970: Double(i * 17 % 500)), isPackage: false)
    }
    let view = FinderModel.Arrangement(category: .custom("mp4"), filter: "PHIM", sort: FileSort(column: column, ascending: ascending))
    let whole = try #require(await FinderModel.arrange([items], view: view))
    let first = try #require(await FinderModel.arrange([Array(items[..<450])], view: view))
    let appended = try #require(await FinderModel.arrange([Array(items[450...])], onto: first.rows, view: view))
    #expect(whole.rows.count == 167)
    #expect(appended.rows.map(\.id) == whole.rows.map(\.id))
    #expect(appended.size == whole.size)
}

@Test func parsesManyExtensions() {
    let result = FileExtension.parse(" psd, .AI;*.fig psd\n a/b đuôi,,")
    #expect(result.valid == ["psd", "ai", "fig"])
    #expect(result.invalid == ["a/b", "đuôi"])
}

@MainActor private func withDefaults(_ body: (UserDefaults) async throws -> Void) async rethrows {
    let suite = "typefinder-test-" + UUID().uuidString
    defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
    try await body(UserDefaults(suiteName: suite)!)
}

@MainActor private func waitForScan(_ model: FinderModel, rows: Int) async throws {
    for _ in 0..<200 where model.isScanning || model.rows.count != rows { try await Task.sleep(for: .milliseconds(20)) }
    #expect(model.rows.count == rows)
}

@MainActor @Test func savedTypesSurviveRelaunchAndQuickOnesDoNot() async throws {
    let empty = FileManager.default.temporaryDirectory.appending(path: "typefinder-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: empty) }
    await withDefaults { defaults in
        let model = FinderModel(defaults: defaults)
        model.scope = .folder(empty)
        for name in ["a", "b", "c"] { model.save(Category(id: name, title: name, symbol: "doc", extensions: [name + "x"])) }
        model.moveSaved(from: [2], to: 0)
        model.remove(model.savedCategories[1])
        #expect(model.search(extension: ".psd"))
        #expect(model.search(extension: "cx"))
        #expect(model.categoryID == "c")
        #expect(model.customCategories.map(\.title) == [".psd"])

        let relaunched = FinderModel(defaults: defaults)
        #expect(relaunched.savedCategories == model.savedCategories)
        #expect(relaunched.savedCategories.map(\.id) == ["c", "b"])
        #expect(relaunched.customCategories.isEmpty)

        defaults.set(Data("hỏng".utf8), forKey: "categories")
        #expect(FinderModel(defaults: defaults).savedCategories.isEmpty)
    }
}

@MainActor @Test func editingTheSelectedTypeUpdatesItsFiles() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "typefinder-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    for name in ["1.psd", "2.ai", "3.png"] { try Data("x".utf8).write(to: root.appending(path: name)) }
    try await withDefaults { defaults in
        let model = FinderModel(defaults: defaults)
        model.scope = .folder(root)
        var design = Category(id: "d", title: "Thiết kế", symbol: "doc", extensions: ["psd"])
        model.save(design)
        try await waitForScan(model, rows: 1)
        design.extensions = ["psd", "ai", "png"]
        model.save(design)
        try await waitForScan(model, rows: 3)
        design.title = "Đồ họa"
        model.save(design)
        #expect(!model.isScanning)
        design.extensions = ["png"]
        model.save(design)
        #expect(!model.isScanning)
        try await waitForScan(model, rows: 1)
    }
}
