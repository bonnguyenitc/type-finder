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
