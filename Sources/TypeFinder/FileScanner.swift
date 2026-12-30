import Darwin
import Foundation
import UniformTypeIdentifiers

struct FileItem: Identifiable, Sendable {
    /// Do FileScanner cấp khi gom kết quả.
    var id = 0
    let folder: String
    let name: String
    let ext: String
    let size: Int64
    let modified: Date
    let isPackage: Bool

    var path: String { folder == "/" ? "/" + name : folder + "/" + name }
    var url: URL { URL(fileURLWithPath: path, isDirectory: isPackage) }
}

/// Đuôi file viết thường, đóng gói trong 16 byte để tra Set mà không phải tạo String cho từng file trên đĩa.
struct ExtensionKey: Hashable, Sendable {
    private var bytes: SIMD16<UInt8> = .zero

    /// `name` là tên file dạng C string, dài `length` byte. Tên không có đuôi (kể cả ".mp4") trả về nil.
    init?(name: UnsafePointer<UInt8>, length: Int) {
        var dot = length - 1
        let lowest = max(1, length - 17)
        while dot >= lowest, name[dot] != 0x2E { dot -= 1 }
        guard dot >= lowest, dot < length - 1 else { return nil }
        for i in 0..<(length - dot - 1) {
            let c = name[dot + 1 + i]
            bytes[i] = (0x41...0x5A).contains(c) ? c | 0x20 : c
        }
    }
}

enum FileExtension {
    /// "*.MP4", ".mp4", " mp4 " → "mp4". "tar.gz" → "gz". Trả nil nếu không phải đuôi hợp lệ.
    static func normalize(_ input: String) -> String? {
        let last = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split(separator: ".", omittingEmptySubsequences: false).last.map(String.init) ?? ""
        // shortcut: chỉ nhận ASCII tối đa 16 ký tự, mở rộng ExtensionKey nếu cần đuôi dài hơn.
        guard (1...16).contains(last.utf8.count),
              last.utf8.allSatisfy({ $0 > 0x20 && $0 < 0x7F && !"/*?:".utf8.contains($0) }) else { return nil }
        return last
    }
}

extension FileExtension {
    /// "psd, .AI fig" → các đuôi hợp lệ không trùng, và những phần không dùng được.
    static func parse(_ input: String) -> (valid: [String], invalid: [String]) {
        var valid: [String] = [], invalid: [String] = []
        for part in input.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == ";" }).map(String.init) {
            guard let ext = normalize(part) else { invalid.append(part); continue }
            if !valid.contains(ext) { valid.append(ext) }
        }
        return (valid, invalid)
    }
}

/// Duyệt cây thư mục song song bằng getattrlistbulk. Mỗi đối tượng quét một lần.
final class FileScanner: @unchecked Sendable { // mọi trạng thái thay đổi được đều nằm sau `lock`
    struct Update: Sendable {
        var items: [FileItem] = []
        var visited = 0
        var unreadable = 0
        /// Bị macOS chặn vì quyền riêng tư (EPERM), cấp Full Disk Access là đọc được.
        var blockedByPrivacy = 0
        var finished = false
    }

    static let dataVolume = "/System/Volumes/Data"

    static let performanceCores: Int = {
        var count: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let ok = sysctlbyname("hw.perflevel0.logicalcpu", &count, &size, nil, 0) == 0
        return ok && count > 0 ? Int(count) : ProcessInfo.processInfo.activeProcessorCount
    }()

    private struct Wanted { let ext: String; let isPackage: Bool }

    private let wanted: [ExtensionKey: Wanted]
    private let excluded: Set<String>
    private let lock = NSCondition()
    private var pending: [String]
    private var busy = 0
    private var workers: Int
    private var cancelled = false
    private var nextID = 0
    private var update = Update()

    init(root: String, extensions: Set<String>, excluding: Set<String> = [], threads: Int = performanceCores) {
        var wanted: [ExtensionKey: Wanted] = [:]
        for ext in extensions {
            let name = Array("x.\(ext)".utf8)
            guard let key = name.withUnsafeBufferPointer({ ExtensionKey(name: $0.baseAddress!, length: $0.count) }) else { continue }
            let isPackage = UTType(filenameExtension: ext, conformingTo: .directory)?.conforms(to: .package) ?? false
            wanted[key] = Wanted(ext: ext, isPackage: isPackage)
        }
        self.wanted = wanted
        self.excluded = excluding
        self.pending = [root]
        self.workers = threads
        for _ in 0..<threads {
            let thread = Thread { self.work() }
            thread.qualityOfService = .userInitiated
            thread.start()
        }
    }

    func cancel() {
        lock.withLock {
            cancelled = true
            pending.removeAll()
            lock.broadcast()
        }
    }

    /// Lấy các kết quả mới kể từ lần gọi trước; các con số là tổng cộng dồn.
    func drain() -> Update {
        lock.withLock {
            let result = update
            update.items = []
            return result
        }
    }

    private func work() {
        // Liệt kê thư mục iCloud không được kéo dữ liệu từ mạng về.
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: 256 * 1024, alignment: 8)
        defer { buffer.deallocate() }

        while let directory = nextDirectory() {
            let found = list(directory, buffer: buffer)
            lock.withLock {
                busy -= 1
                if !cancelled { pending.append(contentsOf: found.directories) }
                for var item in found.items {
                    item.id = nextID
                    nextID += 1
                    update.items.append(item)
                }
                update.visited += found.visited
                if found.error != 0 { update.unreadable += 1 }
                if found.error == EPERM { update.blockedByPrivacy += 1 }
                if found.directories.count > 1 || (busy == 0 && pending.isEmpty) { lock.broadcast() }
            }
        }
        lock.withLock {
            workers -= 1
            if workers == 0 { update.finished = true }
        }
    }

    private func nextDirectory() -> String? {
        lock.withLock {
            while pending.isEmpty && busy > 0 && !cancelled { lock.wait() }
            guard !cancelled, let next = pending.popLast() else { return nil }
            busy += 1
            return next
        }
    }

    private struct Listing { var directories: [String] = []; var items: [FileItem] = []; var visited = 0; var error: Int32 = 0 }

    private func list(_ directory: String, buffer: UnsafeMutableRawPointer) -> Listing {
        var result = Listing()
        let fd = Self.openDirectory(directory)
        guard fd >= 0 else {
            // Thư mục vừa bị xóa trong lúc quét không phải là kết quả thiếu.
            if errno != ENOENT { result.error = errno }
            return result
        }
        defer { close(fd) }

        var request = attrlist()
        request.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        request.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrgroup_t(ATTR_CMN_NAME)
            | attrgroup_t(bitPattern: Int32(ATTR_CMN_ERROR)) | attrgroup_t(ATTR_CMN_OBJTYPE)
        request.dirattr = attrgroup_t(ATTR_DIR_MOUNTSTATUS)

        while true {
            let count = getattrlistbulk(fd, &request, buffer, 256 * 1024, 0)
            if count == 0 { break }
            if count < 0 {
                if errno == EINTR { continue }
                result.error = errno
                break
            }
            var entry = buffer
            for _ in 0..<count {
                read(entry, fd: fd, directory: directory, into: &result)
                entry += Int(entry.loadUnaligned(as: UInt32.self))
            }
        }
        return result
    }

    /// Bố cục mỗi mục: độ dài, attribute_set_t, rồi các thuộc tính có mặt theo thứ tự trong getattrlist(2).
    private func read(_ entry: UnsafeMutableRawPointer, fd: Int32, directory: String, into result: inout Listing) {
        var field = entry + 4
        let returned = field.loadUnaligned(as: attribute_set_t.self)
        field += MemoryLayout<attribute_set_t>.size
        if returned.commonattr & attrgroup_t(bitPattern: Int32(ATTR_CMN_ERROR)) != 0 { field += 4 }
        guard returned.commonattr & attrgroup_t(ATTR_CMN_NAME) != 0 else { return }
        let reference = field.loadUnaligned(as: attrreference_t.self)
        let name = UnsafeRawPointer(field + Int(reference.attr_dataoffset)).assumingMemoryBound(to: UInt8.self)
        let length = Int(reference.attr_length) - 1
        field += MemoryLayout<attrreference_t>.size
        guard returned.commonattr & attrgroup_t(ATTR_CMN_OBJTYPE) != 0 else { return }
        let type = field.loadUnaligned(as: UInt32.self)
        field += 4
        result.visited += 1

        let isDirectory = type == VDIR.rawValue
        guard isDirectory || type == VREG.rawValue else { return }

        if let key = ExtensionKey(name: name, length: length), let match = wanted[key], !isDirectory || match.isPackage {
            var info = stat()
            if fstatat(fd, UnsafeRawPointer(name).assumingMemoryBound(to: CChar.self), &info, AT_SYMLINK_NOFOLLOW) == 0 {
                let modified = Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9)
                result.items.append(FileItem(folder: directory, name: String(cString: name), ext: match.ext,
                                             size: isDirectory ? 0 : info.st_size, modified: modified, isPackage: isDirectory))
            }
        }

        guard isDirectory else { return }
        // Không sang ổ khác: ổ mạng có thể treo, ổ ngoài thì chọn riêng làm nơi tìm.
        if returned.dirattr & attrgroup_t(ATTR_DIR_MOUNTSTATUS) != 0, field.loadUnaligned(as: UInt32.self) != 0 { return }
        let path = Self.join(directory, String(cString: name))
        if !excluded.contains(path) { result.directories.append(path) }
    }

    private static func join(_ directory: String, _ name: String) -> String {
        guard directory == dataVolume else { return directory == "/" ? "/" + name : directory + "/" + name }
        // /System/Volumes/Data/Users và /Users là một; dùng đường dẫn người dùng quen thấy.
        let short = "/" + name, full = directory + "/" + name
        var a = stat(), b = stat()
        return lstat(short, &a) == 0 && lstat(full, &b) == 0 && a.st_ino == b.st_ino && a.st_dev == b.st_dev ? short : full
    }

    /// open() từ chối đường dẫn quá 1024 byte, nên khi đó đi xuống từng cấp bằng openat().
    private static func openDirectory(_ path: String) -> Int32 {
        let flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC
        let fd = open(path, flags)
        guard fd < 0, errno == ENAMETOOLONG else { return fd }
        var current = open("/", flags)
        for part in path.split(separator: "/") where current >= 0 {
            let next = openat(current, String(part), flags)
            let code = errno
            close(current)
            errno = code
            current = next
        }
        return current
    }
}
