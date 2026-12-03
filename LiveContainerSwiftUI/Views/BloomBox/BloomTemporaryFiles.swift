import Foundation
import Darwin

enum BloomTemporaryFiles {
    static func owned(_ name: String) -> Bool {
        for (prefix, suffix) in [("BloomBox-Diagnostics-", ".txt"), ("BloomBox-GetMoreRam-", ".ipa")] {
            if name.hasPrefix(prefix), name.hasSuffix(suffix),
               UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(suffix.count))) != nil {
                return true
            }
        }
        return false
    }

    // A single flat pass. unlinkat cannot recursively remove a directory.
    // Require old creation AND modification times. Fail closed on missing metadata.
    static func clean(in root: URL = FileManager.default.temporaryDirectory,
                      now: Date = Date()) -> Int {
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { return 0 }
        defer { close(fd) }
        let cutoff = Int(now.timeIntervalSince1970) - 7 * 86400
        var removed = 0
        for name in (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] where owned(name) {
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
                  info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), info.st_nlink == 1,
                  info.st_birthtimespec.tv_sec > 0, info.st_birthtimespec.tv_sec < cutoff,
                  info.st_mtimespec.tv_sec > 0, info.st_mtimespec.tv_sec < cutoff else { continue }
            if unlinkat(fd, name, 0) == 0 { removed += 1 }
        }
        return removed
    }
}
