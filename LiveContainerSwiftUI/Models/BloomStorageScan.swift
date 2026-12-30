import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// An aggregate is the only part of a scan that can be persisted or shared.
struct BloomStorageTotals: Codable, Equatable {
    enum Bucket: String, CaseIterable {
        case host, packages, documents, downloads, games, tweaks, library, support, caches, temporary, group, trash, installers
    }

    private var allocated: [String: Int64] = [:]
    private var logical: [String: Int64] = [:]
    var incomplete = false

    subscript(_ bucket: Bucket) -> Int64 { allocated[bucket.rawValue] ?? 0 }
    func length(_ bucket: Bucket) -> Int64 { logical[bucket.rawValue] ?? 0 }
    var total: Int64 { Bucket.allCases.reduce(0) { $0 + self[$1] } }

    mutating func add(_ bucket: Bucket, bytes: Int64, disk: Int64) {
        allocated[bucket.rawValue, default: 0] += disk
        logical[bucket.rawValue, default: 0] += bytes
    }

    func report(since baseline: Self?) -> String {
        var rows = ["category,allocated_bytes,logical_bytes,allocated_delta_bytes,logical_delta_bytes,partial_scan,partial_baseline"]
        let previous = baseline.map { $0.incomplete ? "1" : "0" } ?? ""
        for bucket in Bucket.allCases {
            let change = baseline.map { "\(self[bucket] - $0[bucket]),\(length(bucket) - $0.length(bucket))" } ?? ","
            rows.append("\(bucket.rawValue),\(self[bucket]),\(length(bucket)),\(change),\(incomplete ? 1 : 0),\(previous)")
        }
        return rows.joined(separator: "\n")
    }
}

struct BloomStorageScan {
    typealias Bucket = BloomStorageTotals.Bucket
    private(set) var totals = BloomStorageTotals()
    // For the existing local list only. Never encode these keys or scan a model-supplied URL.
    private(set) var packages: [String: Int64] = [:]
    private struct Identity: Hashable {
        let device: dev_t
        let inode: ino_t
        init(_ info: stat) { device = info.st_dev; inode = info.st_ino }
    }
    private var seen = Set<Identity>()

    /// Inputs must come from the host and OS, never user-provided URLs or bookmarks.
    static func measure(home: URL, host: URL?, authorizedGroup: URL?) throws -> Self {
        var scan = Self()
        for (name, kind) in [("Documents", Bucket.documents), ("Library", .library), ("tmp", .temporary)] {
            try scan.root(home.appendingPathComponent(name, isDirectory: true), kind)
        }
        // The group's parent also serves other apps. Only open the host namespace.
        if let authorizedGroup {
            try scan.root(authorizedGroup.appendingPathComponent("LiveContainer", isDirectory: true), .group)
        }
        if let host { try scan.root(host, .host) }
        return scan
    }

    private mutating func root(_ url: URL, _ kind: Bucket) throws {
        let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            if errno != ENOENT { totals.incomplete = true }
            return
        }
        try walk(fd, kind: kind, depth: 0, shared: kind == .group, package: nil)
    }

    /// Takes ownership of the directory descriptor. All children are resolved relative
    /// to their already-open parent. Never open file contents or follow a link.
    private mutating func walk(_ fd: Int32, kind: Bucket, depth: Int, shared: Bool,
                               package: String?) throws {
        guard let directory = fdopendir(fd) else {
            close(fd)
            totals.incomplete = true
            return
        }
        defer { closedir(directory) }
        var parent = stat()
        guard depth < 128, fstat(fd, &parent) == 0 else {
            totals.incomplete = true
            return
        }
        guard seen.insert(Identity(parent)).inserted else { return }
        while true {
            try Task.checkCancellation()
            errno = 0
            guard let item = readdir(directory) else {
                if errno != 0 { totals.incomplete = true }
                return
            }
            let leaf = withUnsafeBytes(of: &item.pointee.d_name) { raw in
                String(bytes: raw.prefix { $0 != 0 }, encoding: .utf8)
            }
            guard let leaf else { totals.incomplete = true; continue }
            guard leaf != ".", leaf != ".." else { continue }
            let name = leaf.lowercased()
            var bucket = kind
            if depth == 0 {
                if kind == .documents || kind == .group {
                    switch name {
                    case "data", "sidestore", "baristore", "appgroup", "containers": continue
                    case "applications": bucket = .packages
                    case "tweaks": bucket = .tweaks
                    case "roms", "games": bucket = .games
                    case "downloads", "inbox": bucket = .downloads
                    default: break
                    }
                } else if kind == .library {
                    if name == "caches" { bucket = .caches }
                    if name == "application support" { bucket = .support }
                }
            }
            if depth == 1, name == ".trash", kind == .games || kind == .documents {
                bucket = .trash
            }
            if kind == .temporary, depth == 0,
               name == "bloomboxsidestorehandoff" || name.hasPrefix("bloomboxinstall-") {
                bucket = .installers
            }
            if kind != .host && ["sidestore", "baristore", "com.sidestore.sidestore"].contains(name) { continue }
            var info = stat()
            guard fstatat(fd, leaf, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                totals.incomplete = true
                continue
            }
            guard info.st_dev == parent.st_dev else { continue }
            let type = info.st_mode & mode_t(S_IFMT)
            if type == mode_t(S_IFDIR) {
                let child = openat(fd, leaf, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard child >= 0 else { totals.incomplete = true; continue }
                let key = kind == .packages && depth == 1 ? (shared ? "shared/" : "local/") + leaf : package
                try walk(child, kind: bucket, depth: depth + 1, shared: shared, package: key)
            } else if type == mode_t(S_IFREG) {
                if info.st_nlink > 1 && !seen.insert(Identity(info)).inserted { continue }
                if bucket == .documents && (name.hasSuffix(".ipa") || name.hasSuffix(".tipa") || name.hasSuffix(".part")) {
                    bucket = .downloads
                }
                if bucket == .temporary && (name.hasSuffix(".ipa") || name.hasSuffix(".tipa")) {
                    bucket = .installers
                }
                let disk = Int64(info.st_blocks) * 512
                totals.add(bucket, bytes: Int64(info.st_size), disk: disk)
                if let package { packages[package, default: 0] += disk }
            }
        }
    }
}
