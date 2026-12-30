import Foundation
import Testing
@testable import TypeFinder

private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// Các tham số trong câu theo thứ tự chuẩn, ví dụ "%2$@ %1$lld" → ["lld", "@"].
private func arguments(_ text: String) -> [String] {
    text.matches(of: /%(?:(\d+)\$)?(lld|@)/).enumerated()
        .map { (position: $1.1.flatMap { Int($0) } ?? $0 + 1, type: String($1.2)) }
        .sorted { $0.position < $1.position }.map(\.type)
}

private func values(_ node: Any) -> [String] {
    guard let node = node as? [String: Any] else { return [] }
    if let unit = node["stringUnit"] as? [String: String] { return [unit["value"] ?? ""] }
    return node.values.flatMap(values)
}

@Test func everyStringIsTranslated() throws {
    let catalog = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: root.appending(path: "Localizable.xcstrings"))) as? [String: Any])
    let strings = try #require(catalog["strings"] as? [String: [String: Any]])
    for (key, entry) in strings where entry["shouldTranslate"] as? Bool != false {
        let localizations = entry["localizations"] as? [String: Any] ?? [:]
        for language in ["en", "vi", "zh-Hans"] {
            let texts = values(localizations[language] ?? [:])
            #expect(!texts.isEmpty, "\(language) thiếu: \(key)")
            for text in texts { #expect(!text.isEmpty && arguments(text) == arguments(key), "\(language): \(key)") }
        }
    }

    // Dùng chính bộ trích chuỗi của Xcode để so chữ trong code với catalog.
    let output = FileManager.default.temporaryDirectory.appending(path: "typefinder-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: output) }
    let sources = try FileManager.default.contentsOfDirectory(at: root.appending(path: "Sources/TypeFinder"), includingPropertiesForKeys: nil)
    let tool = try Process.run(URL(filePath: "/usr/bin/xcrun"), arguments: ["xcstringstool", "extract", "--SwiftUI", "--modern-localizable-strings",
                                                                            "-o", output.path] + sources.map(\.path))
    tool.waitUntilExit()
    #expect(tool.terminationStatus == 0)
    var used = Set<String>()
    for file in try FileManager.default.contentsOfDirectory(at: output, includingPropertiesForKeys: nil) {
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        let tables = json?["tables"] as? [String: [[String: Any]]] ?? [:]
        used.formUnion(tables.values.joined().compactMap { $0["key"] as? String })
    }
    let known = Set(strings.keys.map { $0.replacing(/%(lld|@)/, with: "%arg") })
    #expect(used.subtracting(known).isEmpty, "Code dùng nhưng chưa dịch")
    #expect(known.subtracting(used).isEmpty, "Có bản dịch nhưng code không dùng")
}

@Test(arguments: [("vi", AppLanguage.vietnamese), ("vi-VN", .vietnamese), ("zh-Hans-CN", .chinese), ("en-US", .english),
                  ("zh-Hant-TW", .system), ("vie", .system), ("", .system)])
func matchesSavedLanguage(code: String, expected: AppLanguage) { #expect(AppLanguage.matching(code) == expected) }
