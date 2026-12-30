import Darwin
import Foundation
import Testing
@testable import TypeFinder

private func scan(_ root: String, _ extensions: Set<String>, excluding: Set<String> = [], threads: Int = 8) async throws -> FileScanner.Update {
    let scanner = FileScanner(root: root, extensions: extensions, excluding: excluding, threads: threads)
    var all: [FileItem] = []
    while true {
        var update = scanner.drain()
        all += update.items
        if update.finished { update.items = all; return update }
        try await Task.sleep(for: .milliseconds(5))
    }
}

private func withTree(_ files: [String], _ body: (String) async throws -> Void) async throws {
    let root = NSTemporaryDirectory() + "typefinder-" + UUID().uuidString
    for file in files {
        let url = URL(fileURLWithPath: root + "/" + file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("abc".utf8).write(to: url)
    }
    defer { try? FileManager.default.removeItem(atPath: root) }
    try await body(root)
}

@Test(arguments: [("mp4", "mp4"), (" .MP4 ", "mp4"), ("*.Pdf", "pdf"), ("tar.gz", "gz"), ("7z", "7z")])
func normalizes(input: String, expected: String) { #expect(FileExtension.normalize(input) == expected) }

@Test(arguments: ["", ".", "mp4.", "a/b", "*", "đuôi", "a b", "seventeencharslong"])
func rejects(input: String) { #expect(FileExtension.normalize(input) == nil) }

@Test func findsHiddenMixedCaseAndUnicode() async throws {
    try await withTree(["a.mp4", "B.MP4", ".hidden/c.Mp4", ".d.mp4", "node_modules/x/e.mp4", "Phim hay/tập một.mp4",
                        ".mp4", "mp4", "f.mp4.txt", "g.xmp4", "h.mp4x", "i."]) { root in
        let result = try await scan(root, ["mp4"])
        #expect(Set(result.items.map(\.name)) == ["a.mp4", "B.MP4", "c.Mp4", ".d.mp4", "e.mp4", "tập một.mp4"])
        #expect(result.items.allSatisfy { $0.size == 3 && FileManager.default.fileExists(atPath: $0.path) })
        #expect(result.unreadable == 0)
    }
}

@Test func ignoresSymlinksAndExcludedFolders() async throws {
    try await withTree(["real/a.mp4", "skip/b.mp4"]) { root in
        try FileManager.default.createSymbolicLink(atPath: root + "/loop", withDestinationPath: root)
        try FileManager.default.createSymbolicLink(atPath: root + "/link.mp4", withDestinationPath: root + "/real/a.mp4")
        #expect(try await scan(root, ["mp4"], excluding: [root + "/skip"]).items.map(\.name) == ["a.mp4"])
    }
}

@Test func packagesCountButPlainFoldersDoNot() async throws {
    try await withTree(["Demo.app/inner.mp4", "folder.mp4/x.mp4"]) { root in
        let items = try await scan(root, ["app", "mp4"]).items
        #expect(Set(items.map(\.name)) == ["Demo.app", "inner.mp4", "x.mp4"])
        #expect(items.first { $0.name == "Demo.app" }?.isPackage == true)
    }
}

@Test func reportsUnreadableFolders() async throws {
    try await withTree(["ok/a.mp4", "locked/b.mp4"]) { root in
        chmod(root + "/locked", 0)
        defer { chmod(root + "/locked", 0o755) }
        let result = try await scan(root, ["mp4"])
        #expect(result.items.map(\.name) == ["a.mp4"])
        #expect(result.unreadable == 1)
        #expect(result.blockedByPrivacy == 0)
    }
}

@Test func missingRootFinishes() async throws {
    #expect(try await scan("/khong-ton-tai", ["mp4"]).items.isEmpty)
}

@Test func followsPathsLongerThanPathMax() async throws {
    try await withTree(["a.mp4"]) { root in
        let part = String(repeating: "d", count: 200)
        var fd = open(root, O_RDONLY)
        for _ in 0..<8 {
            #expect(mkdirat(fd, part, 0o755) == 0)
            let next = openat(fd, part, O_RDONLY)
            close(fd)
            fd = next
        }
        close(openat(fd, "deep.mp4", O_CREAT | O_WRONLY, 0o644))
        close(fd)
        let names = try await scan(root, ["mp4"]).items.map(\.name)
        #expect(Set(names) == ["a.mp4", "deep.mp4"])
    }
}

@Test func threadCountDoesNotChangeResultsAndCancelStops() async throws {
    try await withTree((0..<1500).map { "\($0 % 10)/\($0 % 70)/\($0).pdf" }) { root in
        let one = try await scan(root, ["pdf"], threads: 1), eight = try await scan(root, ["pdf"], threads: 8)
        #expect(one.items.count == 1500)
        #expect(Set(one.items.map(\.path)) == Set(eight.items.map(\.path)))
        #expect(one.visited == eight.visited)
    }
    let scanner = FileScanner(root: "/Applications", extensions: ["png"])
    scanner.cancel()
    for _ in 0..<200 where !scanner.drain().finished { try await Task.sleep(for: .milliseconds(10)) }
    #expect(scanner.drain().finished)
}

/// Đối chiếu với `find` trên máy thật: TYPEFINDER_COMPARE=/đường/dẫn swift test -c release -Xswiftc -enable-testing
@Test(.enabled(if: ProcessInfo.processInfo.environment["TYPEFINDER_COMPARE"] != nil))
func matchesFind() async throws {
    let root = ProcessInfo.processInfo.environment["TYPEFINDER_COMPARE"]!
    let excluded = [root + "/Library/Containers", root + "/Library/Group Containers"]
    let start = Date()
    let result = try await scan(root, ["mp4", "pdf"], excluding: Set(excluded), threads: FileScanner.performanceCores)
    print("SCAN \(Date().timeIntervalSince(start))s, \(result.visited) mục, \(result.items.count) file, \(result.unreadable) không đọc được, \(result.blockedByPrivacy) do quyền riêng tư")

    let find = Process(), pipe = Pipe()
    find.executableURL = URL(fileURLWithPath: "/usr/bin/find")
    find.arguments = ["-x", root, "(", "-path", excluded[0], "-o", "-path", excluded[1], ")", "-prune", "-o",
                      "-type", "f", "(", "-iname", "?*.mp4", "-o", "-iname", "?*.pdf", ")", "-print"]
    find.standardOutput = pipe
    find.standardError = FileHandle.nullDevice
    try find.run()
    let output = String(decoding: try pipe.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
    let expected = Set(output.split(separator: "\n").map(String.init))
    let ours = Set(result.items.map(\.path))
    let missing = expected.subtracting(ours).filter {
        // File sinh ra hoặc bị xóa trong lúc hai bên quét không tính.
        guard let born = try? FileManager.default.attributesOfItem(atPath: $0)[.creationDate] as? Date else { return false }
        return born < start
    }
    print("FIND \(expected.count) file; thiếu \(missing.count); thừa \(ours.subtracting(expected).count)")
    for path in missing { print("MISSING \(path)") }
    #expect(missing.isEmpty)
}
