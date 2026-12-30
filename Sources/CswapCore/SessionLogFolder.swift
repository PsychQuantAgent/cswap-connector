import Foundation

/// Finds the session logs that changed lately.
///
/// There can be tens of thousands of folders, so each is listed with one call that also
/// returns the change times, and several are listed at once.
package struct SessionLogFolder: Sendable {
    let root: String

    /// `CLAUDE_CONFIG_DIR` is Claude Code's own variable for its folder.
    package static func standard(environment: [String: String]) -> SessionLogFolder {
        let config = environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        return SessionLogFolder(root: (config ?? homeDirectory(environment).appendingPathComponent(".claude")).appendingPathComponent("projects").path)
    }

    /// The paths of the `.jsonl` files changed after `date`, or nil when the folder cannot be read.
    package func files(changedAfter date: Date) -> [String]? {
        guard let real = realpath(root, nil) else { return nil }
        defer { free(real) }
        let root = String(cString: real)
        let cutoff = Int(date.timeIntervalSince1970)
        var projects: [String] = []
        guard Self.list(root, { name, isFolder, _ in if isFolder { projects.append(name) } }) else { return nil }

        let found = FoundFiles()
        let names = projects, threads = 4
        DispatchQueue.concurrentPerform(iterations: threads) { thread in
            var files: [String] = []
            for index in stride(from: thread, to: names.count, by: threads) {
                Self.walk("\(root)/\(names[index])", cutoff, &files)
            }
            found.add(files)
        }
        return found.all
    }

    private final class FoundFiles: @unchecked Sendable {
        private let lock = NSLock()
        private var files: [String] = []
        func add(_ more: [String]) { lock.withLock { files += more } }
        var all: [String] { lock.withLock { files } }
    }

    private static func walk(_ folder: String, _ cutoff: Int, _ files: inout [String]) {
        var folders: [String] = []
        _ = list(folder) { name, isFolder, changed in
            if isFolder {
                folders.append("\(folder)/\(name)")
            } else if changed > cutoff, name.hasSuffix(".jsonl") {
                files.append("\(folder)/\(name)")
            }
        }
        for folder in folders { walk(folder, cutoff, &files) }
    }

    /// Calls `body` with the name, whether it is a folder, and the change time of each entry. Links are not followed.
    private static func list(_ folder: String, _ body: (String, Bool, Int) -> Void) -> Bool {
        let file = open(folder, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard file >= 0 else { return false }
        defer { close(file) }
        var wanted = attrlist()
        wanted.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        wanted.commonattr = ATTR_CMN_RETURNED_ATTRS | attrgroup_t(ATTR_CMN_NAME) | attrgroup_t(ATTR_CMN_OBJTYPE) | attrgroup_t(ATTR_CMN_MODTIME)
        let size = 64 << 10
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
        defer { buffer.deallocate() }
        while true {
            let count = getattrlistbulk(file, &wanted, buffer, size, 0)
            guard count > 0 else { return count == 0 }
            var entry = buffer
            for _ in 0..<count {
                var field = entry + MemoryLayout<UInt32>.size + MemoryLayout<attribute_set_t>.size
                let reference = field.loadUnaligned(as: attrreference_t.self)
                let name = String(cString: (field + Int(reference.attr_dataoffset)).assumingMemoryBound(to: CChar.self))
                field += MemoryLayout<attrreference_t>.size
                let type = field.loadUnaligned(as: fsobj_type_t.self)
                field += MemoryLayout<fsobj_type_t>.size
                body(name, type == VDIR.rawValue, field.loadUnaligned(as: timespec.self).tv_sec)
                entry += Int(entry.loadUnaligned(as: UInt32.self))
            }
        }
    }
}
