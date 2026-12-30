import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Ephemeral plan, never exported. Only selected, unchanged entries can be removed.
/// All traversal is descriptor-relative, including during the final unlink.
enum BloomStorageCleanup {
    enum Kind: CaseIterable { case temporary, cache, empty, trash }
    struct Entry: Identifiable {
        let id = UUID()
        let kind: Kind
        let folder: [String]
        let name: String
        fileprivate let nodes: [Node]
        var bytes: Int64 { nodes.reduce(0) { $0 + $1.bytes } }
    }

    fileprivate struct Node: Equatable {
        let path: [String]
        let directory: Bool
        let device: dev_t
        let inode: ino_t
        let size: Int64
        let bytes: Int64
        let modified: Int
        let nanos: Int
        let changed: Int
        let changeNanos: Int
        init?(_ parent: Int32, _ path: [String]) {
            var s = stat()
            guard let leaf = path.last, leaf != ".", leaf != "..", !leaf.contains("/"),
                  fstatat(parent, leaf, &s, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
            directory = s.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR)
            guard directory || (s.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) && s.st_nlink == 1) else { return nil }
            self.path = path
            device = s.st_dev
            inode = s.st_ino
            size = Int64(s.st_size)
            bytes = directory ? 0 : Int64(s.st_blocks) * 512
            #if canImport(Darwin)
            modified = s.st_mtimespec.tv_sec
            nanos = s.st_mtimespec.tv_nsec
            changed = s.st_ctimespec.tv_sec
            changeNanos = s.st_ctimespec.tv_nsec
            #else
            modified = s.st_mtim.tv_sec
            nanos = s.st_mtim.tv_nsec
            changed = s.st_ctim.tv_sec
            changeNanos = s.st_ctim.tv_nsec
            #endif
        }
    }

    private static let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
    private static func directory(_ home: URL, _ components: [String]) -> Int32 {
        var fd = open(home.path, flags)
        for part in components {
            guard fd >= 0 else { return -1 }
            let next = openat(fd, part, flags)
            close(fd)
            fd = next
        }
        return fd
    }

    private static func children(_ fd: Int32) -> [String]? {
        let copy = openat(fd, ".", flags)
        guard copy >= 0 else { return nil }
        guard let dir = fdopendir(copy) else { close(copy); return nil }
        defer { closedir(dir) }
        var names = [String]()
        while true {
            errno = 0
            guard let item = readdir(dir) else { return errno == 0 ? names.sorted() : nil }
            guard let name = withUnsafeBytes(of: &item.pointee.d_name, { raw in
                String(bytes: raw.prefix { $0 != 0 }, encoding: .utf8)
            }) else { return nil }
            if name != "." && name != ".." { names.append(name) }
        }
    }

    private static func collect(_ fd: Int32, _ node: Node, _ nodes: inout [Node]) -> Bool {
        guard node.path.count < 96, nodes.count < 100_000, !Task.isCancelled else { return false }
        if node.directory {
            guard let leaf = node.path.last else { return false }
            let child = openat(fd, leaf, flags)
            guard child >= 0 else { return false }
            defer { close(child) }
            guard let names = children(child) else { return false }
            for name in names {
                guard let next = Node(child, node.path + [name]), next.device == node.device,
                      collect(child, next, &nodes) else { return false }
            }
        }
        nodes.append(node)
        return true
    }

    static func plan(home: URL, now: Date = Date()) -> [Entry] {
        var entries = [Entry]()
        func inspect(_ folder: [String], _ kind: Kind, _ accept: (String, Node) -> Bool) {
            let fd = directory(home, folder)
            guard fd >= 0 else { return }
            defer { close(fd) }
            for name in children(fd) ?? [] {
                guard let node = Node(fd, folder + [name]), accept(name, node) else { continue }
                var nodes = [Node]()
                if kind == .empty {
                    let child = openat(fd, name, flags)
                    guard child >= 0 else { continue }
                    defer { close(child) }
                    guard children(child)?.isEmpty == true else { continue }
                    nodes.append(node)
                } else if !collect(fd, node, &nodes) { continue }
                entries.append(Entry(kind: kind, folder: folder, name: name, nodes: nodes))
            }
        }
        for root in ["ROMs", "BloomBox Files", "Manzana Files"] {
            inspect(["Documents", root, ".Trash"], .trash) { _, _ in true }
            if root != "ROMs" {
                inspect(["Documents", root], .empty) { !$0.hasPrefix(".") && $1.directory }
            }
        }
        let cutoff = Int(now.timeIntervalSince1970) - 6 * 3600
        func old(_ node: Node) -> Bool { node.modified > 0 && node.modified < cutoff && node.changed < cutoff }
        inspect(["tmp", "BloomBoxSideStoreHandoff"], .temporary) { name, node in
            !node.directory && old(node) && name.hasSuffix(".ipa") && UUID(uuidString: String(name.dropLast(4))) != nil
        }
        inspect(["tmp"], .temporary) { name, node in
            guard old(node) else { return false }
            for (prefix, suffix) in [("BloomBoxInstall-", ""), ("BloomBox-Husk-Import-", ""),
                                     ("BloomBox-GetMoreRam-", ".ipa"), ("BloomBox-Diagnostics-", ".txt")] {
                if name.hasPrefix(prefix), name.hasSuffix(suffix),
                   UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(suffix.count))) != nil {
                    return suffix.isEmpty == node.directory
                }
            }
            return false
        }
        for (folder, suffix) in [("BloomBoxNewsFeeds", ".json"), ("BloomBoxNewsGIF", ".gif")] {
            inspect(["Library", "Caches", folder], .cache) { name, node in
                !node.directory && name.hasSuffix(suffix)
            }
        }
        return entries.filter { $0.kind != .temporary || $0.nodes.allSatisfy(old) }
    }

    /// Return false on a stale preview or a partial removal. Never recursively
    /// delete a path; even a new child arriving during cleanup survives.
    static func remove(_ entry: Entry, home: URL) -> Bool {
        let fd = directory(home, entry.folder)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var current = [Node]()
        guard let root = Node(fd, entry.folder + [entry.name]),
              collect(fd, root, &current), current == entry.nodes else { return false }
        for node in current {
            let parent = directory(home, Array(node.path.dropLast()))
            guard parent >= 0 else { return false }
            defer { close(parent) }
            guard let checked = Node(parent, node.path), checked.inode == node.inode,
                  checked.device == node.device, checked.directory == node.directory,
                  node.directory || checked == node, let name = node.path.last,
                  unlinkat(parent, name, node.directory ? AT_REMOVEDIR : 0) == 0 else { return false }
        }
        return true
    }
}
