import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// A deliberately small Debian 2.0 reader. The archive never chooses a filesystem path.
/// Only validated, inactive iOS components can leave the temporary directory.
enum BloomDebInspector {
    enum Problem: Error { case invalid, unsupported, limit, unsafe, conflict }
    static let fileLimit = 24 << 20
    static let expandedLimit = 32 << 20
    static let itemLimit = 16 << 20

    struct Component: Identifiable {
        let name: String
        let size: Int
        var id: String { name }
        fileprivate let files: [String: Data] // empty key denotes a single library
    }

    final class Review: Identifiable {
        let id = UUID()
        let package: String
        let version: String
        let architecture: String
        let dependencies: String?
        let components: [Component]
        let folder: URL

        fileprivate init(fields: [String: String], items: [Component], staging: URL) throws {
            package = fields["package"] ?? ""
            version = fields["version"] ?? ""
            architecture = fields["architecture"] ?? ""
            dependencies = fields["depends"]
            components = items
            folder = staging.appendingPathComponent("BloomDeb-" + id.uuidString, isDirectory: true)
            let fm = FileManager.default
            try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            do {
                for item in items {
                    try Task.checkCancellation()
                    let target = folder.appendingPathComponent(item.name)
                    if item.files[""] == nil {
                        try fm.createDirectory(at: target, withIntermediateDirectories: false)
                    }
                    for (leaf, bytes) in item.files {
                        let file = leaf.isEmpty ? target : target.appendingPathComponent(leaf)
                        try bytes.write(to: file, options: .withoutOverwriting)
                    }
                }
            } catch {
                try? fm.removeItem(at: folder)
                throw error
            }
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        /// Recreate from the inspected bytes, never trust a mutable staged tree.
        /// The no-replace move is the only commit, into the inactive library.
        func keep(_ name: String, in library: URL) throws {
            guard let item = components.first(where: { $0.name == name }) else { throw Problem.unsafe }
            let fm = FileManager.default
            try fm.createDirectory(at: library, withIntermediateDirectories: true)
            let fd = open(library.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw Problem.unsafe }
            defer { close(fd) }
            let fresh = try Review(fields: [:], items: [item], staging: fm.temporaryDirectory)
            let file = fresh.folder.appendingPathComponent(name)
            let result = withExtendedLifetime(fresh) { BBPublishDownload(file.path, fd, name) }
            guard result == 0 else { throw Problem.conflict }
        }
    }

    static func inspect(_ url: URL, staging: URL = FileManager.default.temporaryDirectory) throws -> Review {
        guard url.isFileURL, url.pathExtension.lowercased() == "deb" else { throw Problem.unsupported }
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw Problem.unsafe }
        let input = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & BBFileMask == BBRegular,
              info.st_size > 0, info.st_size <= fileLimit,
              let data = try input.read(upToCount: fileLimit + 1), data.count == info.st_size else { throw Problem.limit }
        var offset = 8
        guard data.starts(with: "!<arch>\n".utf8) else { throw Problem.invalid }
        func member(_ base: String, limit: Int) throws -> Data {
            guard offset <= data.count - 60 else { throw Problem.invalid }
            let header = data.subdata(in: offset..<(offset + 60))
            offset += 60
            guard header[58] == 96, header[59] == 10,
                  let count = Int(String(decoding: header[48..<58], as: UTF8.self).trimmingCharacters(in: .whitespaces)),
                  count > 0, count <= data.count - offset, count <= limit else { throw Problem.invalid }
            var name = String(decoding: header[0..<16], as: UTF8.self).trimmingCharacters(in: .whitespaces)
            if name.hasSuffix("/") { name.removeLast() }
            let bytes = data.subdata(in: offset..<(offset + count))
            offset += count
            if !count.isMultiple(of: 2) {
                guard offset < data.count, data[offset] == 10 else { throw Problem.invalid }
                offset += 1
            }
            if name == base { return bytes }
            guard base != "debian-binary" else { throw Problem.invalid }
            let filter: Int32
            switch name {
            case base + ".gz": filter = ARCHIVE_FILTER_GZIP
            case base + ".xz": filter = ARCHIVE_FILTER_XZ
            case base + ".zst": filter = ARCHIVE_FILTER_ZSTD
            default: throw Problem.unsupported
            }
            return try decompress(bytes, filter: filter, limit: limit)
        }
        guard try member("debian-binary", limit: 4) == Data("2.0\n".utf8) else { throw Problem.invalid }
        let control = try unpack(member("control.tar", limit: 1 << 20))
        // Reject maintainer scripts, triggers and other package-manager operations.
        guard Set(control.keys).isSubset(of: ["control", "md5sums"]), let manifest = control["control"],
              manifest.count <= 65536, let text = String(data: manifest, encoding: .utf8),
              !text.contains("\0") else { throw Problem.unsupported }
        var fields: [String: String] = [:]
        for line in text.split(separator: "\n") {
            if line.first == " " || line.first == "\t" { continue }
            guard let colon = line.firstIndex(of: ":") else { throw Problem.invalid }
            let key = line[..<colon].lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard fields[key] == nil, value.utf8.count <= 1024,
                  !value.unicodeScalars.contains(where: { $0.properties.generalCategory == .format || CharacterSet.controlCharacters.contains($0) })
            else { throw Problem.invalid }
            fields[key] = value
        }
        guard let package = fields["package"], validLeaf(package), let version = fields["version"], !version.isEmpty,
              ["iphoneos-arm", "iphoneos-arm64", "iphoneos-arm64e"].contains(fields["architecture"] ?? ""),
              fields["pre-depends"] == nil else { throw Problem.unsupported }
        let files = try unpack(member("data.tar", limit: expandedLimit))
        guard offset == data.count else { throw Problem.invalid }
        return try Review(fields: fields, items: components(files), staging: staging)
    }

    /// Only native filters returning ARCHIVE_OK. A warning can mean an external
    /// program fallback, so fail before opening any archive in that case.
    private static func decompress(_ bytes: Data, filter: Int32, limit: Int) throws -> Data {
        guard let reader = archive_read_new() else { throw Problem.invalid }
        defer { archive_read_free(reader) }
        guard archive_read_support_filter_by_code(reader, filter) == ARCHIVE_OK,
              archive_read_support_format_raw(reader) == ARCHIVE_OK,
              archive_read_append_filter(reader, filter) == ARCHIVE_OK else { throw Problem.unsupported }
        return try bytes.withUnsafeBytes { raw in
            var entry: OpaquePointer?
            guard archive_read_open_memory(reader, raw.baseAddress, bytes.count) == ARCHIVE_OK,
                  archive_filter_count(reader) == 2, archive_filter_code(reader, 0) == filter,
                  archive_read_next_header(reader, &entry) == ARCHIVE_OK else { throw Problem.invalid }
            var result = Data()
            var buffer = [UInt8](repeating: 0, count: 32768)
            while true {
                try Task.checkCancellation()
                let n = archive_read_data(reader, &buffer, 32768)
                if n == 0 { break }
                guard n > 0, n <= limit - result.count else { throw Problem.limit }
                result.append(contentsOf: buffer.prefix(n))
            }
            guard archive_read_next_header(reader, &entry) == ARCHIVE_EOF,
                  archive_read_close(reader) == ARCHIVE_OK else { throw Problem.invalid }
            return result
        }
    }

    private static func validLeaf(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 100 && !value.hasPrefix(".") &&
            value.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) ||
                (48...57).contains($0) || [43, 45, 46, 95].contains($0) }
    }

    /// Strict short-name tar subset. Reject extended headers, device nodes,
    /// sparse files, hard links and symbolic links even outside the payload.
    private static func unpack(_ archive: Data) throws -> [String: Data] {
        var files: [String: Data] = [:]
        var seen = Set<String>()
        var position = 0
        guard archive.count.isMultiple(of: 512) else { throw Problem.invalid }
        for _ in 0...256 {
            try Task.checkCancellation()
            guard position <= archive.count - 512 else { throw Problem.invalid }
            let block = archive.subdata(in: position..<(position + 512))
            if block.allSatisfy({ $0 == 0 }) {
                guard archive.count - position >= 1024, archive[position...].allSatisfy({ $0 == 0 }) else { throw Problem.invalid }
                return files
            }
            position += 512
            func field(_ range: Range<Int>) throws -> String {
                let bytes = block[range]
                let prefix = bytes.prefix { $0 != 0 }
                guard bytes.dropFirst(prefix.count).allSatisfy({ $0 == 0 || $0 == 32 }),
                      let value = String(bytes: prefix, encoding: .ascii) else { throw Problem.invalid }
                return value
            }
            func octal(_ range: Range<Int>) throws -> Int {
                let text = try field(range).trimmingCharacters(in: .whitespaces)
                guard text.utf8.allSatisfy({ (48...55).contains($0) }), let n = Int(text, radix: 8) else { throw Problem.invalid }
                return n
            }
            let sum = block.enumerated().reduce(0) { $0 + ((148..<156).contains($1.offset) ? 32 : Int($1.element)) }
            guard try octal(148..<156) == sum, block[257..<262].elementsEqual("ustar".utf8),
                  block[157..<257].allSatisfy({ $0 == 0 }), block[345..<500].allSatisfy({ $0 == 0 }) else { throw Problem.unsafe }
            let directory = block[156] == 53
            guard directory || block[156] == 48 || block[156] == 0 else { throw Problem.unsafe }
            let rawName = try field(0..<100)
            var name = rawName
            if name.hasPrefix("./") { name.removeFirst(2) }
            if directory && name.hasSuffix("/") { name.removeLast() }
            let count = try octal(124..<136)
            guard count <= itemLimit, count <= archive.count - position, !directory || count == 0 else { throw Problem.limit }
            if directory && (name == "." || name.isEmpty) {
                guard ["./", "."].contains(rawName), seen.insert(".").inserted else { throw Problem.unsafe }
                continue
            }
            let parts = name.components(separatedBy: "/")
            guard parts.count <= 10, parts.allSatisfy(validLeaf), seen.insert(name.lowercased()).inserted else { throw Problem.unsafe }
            // A file may never also be a parent, even with reversed entry order.
            let key = name.lowercased()
            guard !files.keys.contains(where: { key.hasPrefix($0.lowercased() + "/") }),
                  directory || !seen.contains(where: { $0.hasPrefix(key + "/") }) else { throw Problem.unsafe }
            if !directory {
                files[name] = archive.subdata(in: position..<(position + count))
                position += ((count + 511) / 512) * 512
            }
        }
        throw Problem.limit
    }

    private static func components(_ files: [String: Data]) throws -> [Component] {
        var groups: [String: [String: Data]] = [:]
        var filters = Set<String>()
        for (path, bytes) in files {
            let relative = path.hasPrefix("var/jb/") ? String(path.dropFirst(7)) : path
            let libraries = "Library/MobileSubstrate/DynamicLibraries/"
            let frameworks = "Library/Frameworks/"
            if relative.hasPrefix(libraries) {
                let name = String(relative.dropFirst(libraries.count))
                guard validLeaf(name), name.lowercased() != "tweakloader.dylib" else { throw Problem.unsafe }
                if name.hasSuffix(".plist") {
                    guard bytes.count <= 65536,
                          let plist = try PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String: Any],
                          plist["Filter"] is [String: Any] else { throw Problem.invalid }
                    filters.insert(String(name.dropLast(6)) + ".dylib")
                    continue
                }
                guard name.hasSuffix(".dylib"), groups[name] == nil, isIOSLibrary(bytes) else { throw Problem.unsupported }
                groups[name] = ["": bytes]
            } else if relative.hasPrefix(frameworks) {
                let parts = String(relative.dropFirst(frameworks.count)).components(separatedBy: "/")
                guard parts.count == 2, parts[0].hasSuffix(".framework"), groups[parts[0]]?[parts[1]] == nil,
                      parts[1] == "Info.plist" || parts[1] == String(parts[0].dropLast(10)) else { throw Problem.unsupported }
                groups[parts[0], default: [:]][parts[1]] = bytes
            } else { throw Problem.unsupported }
        }
        guard (1...12).contains(groups.count), Set(groups.keys.map { $0.lowercased() }).count == groups.count,
              filters.isSubset(of: Set(groups.keys)) else { throw Problem.unsupported }
        return try groups.keys.sorted().map { name in
            let contents = groups[name] ?? [:]
            if name.hasSuffix(".framework") {
                let executable = String(name.dropLast(10))
                guard executable.lowercased() != "tweakloader", let image = contents[executable], isIOSLibrary(image),
                      let data = contents["Info.plist"], data.count <= 65536,
                      let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                      plist["CFBundleExecutable"] as? String == executable,
                      plist["CFBundlePackageType"] as? String == "FMWK" else { throw Problem.unsupported }
            }
            return Component(name: name, size: contents.values.reduce(0) { $0 + $1.count }, files: contents)
        }
    }

    /// Format check only. No signing, loading, patching or invocation of the binary.
    private static func isIOSLibrary(_ data: Data) -> Bool {
        func word(_ offset: Int) -> Int {
            (0..<4).reduce(0) { $0 | (Int(data[offset + $1]) << ($1 * 8)) }
        }
        guard data.count >= 32, word(0) == 0xfeedfacf, word(4) == 0x0100000c, word(12) == 6 else { return false }
        let count = word(16), end = 32 + word(20)
        guard (1...512).contains(count), end <= data.count else { return false }
        var offset = 32, ios = false, identity = false, code = false
        for _ in 0..<count {
            guard offset <= end - 8 else { return false }
            let cmd = word(offset), size = word(offset + 4)
            guard size >= 8, size.isMultiple(of: 8), size <= end - offset else { return false }
            switch cmd {
            case 0x32:
                guard size >= 24, word(offset + 8) == 2 else { return false }
                ios = true
            case 0x25: ios = size >= 16
            case 0xd:
                guard size >= 24 else { return false }
                let start = word(offset + 8)
                guard start >= 24, start < size, data[(offset + start)..<(offset + size)].contains(0) else { return false }
                identity = true
            case 0x19:
                guard size >= 72, word(offset + 64) <= (size - 72) / 80,
                      word(offset + 44) == 0, word(offset + 52) == 0,
                      word(offset + 40) + word(offset + 48) <= data.count else { return false }
                if data[(offset + 8)..<(offset + 15)].elementsEqual("__TEXT\0".utf8) && word(offset + 48) > 0 { code = true }
            default: break
            }
            offset += size
        }
        return offset == end && ios && identity && code
    }
}
