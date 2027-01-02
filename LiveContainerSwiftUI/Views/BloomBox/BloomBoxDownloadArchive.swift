import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Only called with a completed, confirmed transfer in private staging.
/// The archive reader never installs anything or recursively opens its output.
enum BBDownloadArchive {
    enum Problem: Error {
        case damaged, encrypted, unsafe, limit, space, noPackage, publish, invalidPackage, cancelled
    }

    struct Failure: Error {
        let problem: Problem
        let saved: String?

        func message(english en: Bool) -> String {
            let reason: String
            switch problem {
            case .damaged: reason = en ? "Incomplete, damaged or unsupported archive." : "Archivo incompleto, dañado o incompatible."
            case .encrypted: reason = en ? "Encrypted archives aren’t supported." : "No se admiten archivos cifrados."
            case .unsafe: reason = en ? "Unsafe or duplicate archive entry." : "El archivo contiene una entrada insegura o repetida."
            case .limit: reason = en ? "The archive exceeds the extraction limits." : "El archivo supera los límites de extracción."
            case .space: reason = en ? "Not enough space to extract." : "Falta espacio para extraer."
            case .noPackage: reason = en ? "No compatible app was found." : "No se encontró ninguna app compatible."
            case .publish: reason = en ? "Could not save the download." : "No se pudo guardar la descarga."
            case .invalidPackage: reason = en ? "The selected app failed verification. Check its format, ID and checksum." :
                "La app elegida no pasó la revisión. Comprueba el formato, el identificador y la huella."
            case .cancelled: reason = en ? "Extraction cancelled." : "Extracción cancelada."
            }
            if let saved { return reason + (en ? " Original saved in " : " Original guardado en ") + saved }
            return reason + (en ? " Could not save the original." : " No se pudo guardar el original.")
        }
    }

    struct Limits {
        var entries = 20_000
        var item: Int64 = 8 << 30
        var expanded: Int64 = 16 << 30
        var reserve: Int64 = 128 << 20
    }

    struct Package: Identifiable, Sendable {
        let id: String   // Relative path, including parent folders for disambiguation.
        let url: URL
        let kind: BBMiniDownloadKind
    }

    // The chooser holds this object after the transfer's temporary directory closes.
    final class Apps: Sendable {
        let candidates: [Package]
        let folder: URL
        let original: URL
        let documents: URL

        fileprivate init(_ candidates: [Package], folder: URL, original: URL, documents: URL) {
            self.candidates = candidates
            self.folder = folder
            self.original = original
            self.documents = documents
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        func review<T>(_ package: Package, allowed: @Sendable () async -> Bool,
                       check: (URL, BBMiniDownloadKind) throws -> T) async throws -> T {
            guard candidates.contains(where: { $0.url == package.url && $0.kind == package.kind }) else {
                throw Problem.unsafe
            }
            do {
                try Task.checkCancellation()
                return try check(package.url, package.kind)
            } catch {
                let reason: Problem
                if error is CancellationError { reason = .cancelled }
                else if let issue = error as? Problem { reason = issue }
                else { reason = .invalidPackage }
                throw await preserve(original, name: original.lastPathComponent, documents: documents, problem: reason, allowed: allowed)
            }
        }
    }

    private static let fm = FileManager.default

    static func stageApps(_ file: URL, kind: BBMiniDownloadKind, allowsAPK: Bool,
                          documents: URL, limits: Limits = Limits(), filename: String? = nil,
                          allowed: @Sendable () async -> Bool) async throws -> Apps {
        guard kind.isArchive else { throw Problem.unsafe }
        let folder = fm.temporaryDirectory.appendingPathComponent("BBAppArchive-" + UUID().uuidString, isDirectory: true)
        let name = filename ?? "Download." + kind.rawValue
        guard validComponent(name), !name.hasPrefix("."),
              (name as NSString).pathExtension.lowercased() == kind.rawValue else { throw Problem.unsafe }
        let original = folder.appendingPathComponent(name)
        var moved = false
        var created = false
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            created = true
            try fm.moveItem(at: file, to: original)
            moved = true
            let extraction = try extract(original, kind: kind, into: folder.appendingPathComponent("contents"),
                                         appsOnly: true, allowsAPK: allowsAPK, limits: limits)
            guard !extraction.packages.isEmpty else { throw Problem.noPackage }
            return Apps(extraction.packages.sorted { $0.id < $1.id }, folder: folder, original: original, documents: documents)
        } catch {
            let failure = await preserve(moved ? original : file, name: name, documents: documents, problem: problem(error), allowed: allowed)
            if created { try? fm.removeItem(at: folder) }
            throw failure
        }
    }

    static func publishROM(_ file: URL, filename: String, console: String, store: BloomBoxFileStore,
                           limits: Limits = Limits(), allowed: @Sendable () async -> Bool) async throws -> URL {
        let ext = (filename as NSString).pathExtension.lowercased()
        let title = (filename as NSString).deletingPathExtension
        guard let kind = BBMiniDownloadKind(rawValue: ext), kind.isArchive,
              validComponent(title), !title.hasPrefix("."), validComponent(filename) else { throw Problem.unsafe }
        let staging = file.deletingLastPathComponent().appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        do {
            guard await allowed() else { throw CancellationError() }
            let result = try extract(file, kind: kind, into: staging, appsOnly: false, allowsAPK: false, limits: limits)
            try Task.checkCancellation()
            guard await allowed() else { throw CancellationError() }
            let folder = try store.romFolder(console: console)
            // A single wrapper already represents the game. Flat or multi-root
            // archives get a wrapper so no loose assets enter the console folder.
            let source = result.wrapper.map { staging.appendingPathComponent($0, isDirectory: true) } ?? staging
            return try await publish(source, in: folder, documents: store.root, name: title, directory: true, allowed: allowed)
        } catch {
            guard await allowed() else { throw CancellationError() }
            throw await preserve(file, name: filename, documents: store.root, problem: problem(error), allowed: allowed)
        }
    }

    private static func problem(_ error: Error) -> Problem {
        if error is CancellationError { return .cancelled }
        if (error as? CocoaError)?.code == .fileWriteOutOfSpace { return .space }
        return error as? Problem ?? .publish
    }

    // Failure recovery moves the completed original without another large copy.
    private static func preserve(_ file: URL, name: String, documents: URL, problem: Problem,
                                 allowed: @Sendable () async -> Bool) async -> Failure {
        let target = try? await publish(file, in: documents, documents: documents, name: name, directory: false, allowed: allowed)
        return Failure(problem: problem, saved: target.map { "BloomBox / " + $0.lastPathComponent })
    }

    private static func publish(_ file: URL, in folder: URL, documents: URL, name: String,
                                directory: Bool, allowed: @Sendable () async -> Bool) async throws -> URL {
        let root = documents.resolvingSymlinksInPath().standardizedFileURL
        let components = try BloomBoxHuskPathPolicy.relativeComponents(of: folder, under: root)
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        var fd = open(root.path, flags)
        guard fd >= 0 else { throw Problem.publish }
        defer { close(fd) }
        for part in components {
            guard validComponent(part) else { throw Problem.unsafe }
            let child = openat(fd, part, flags)
            guard child >= 0 else { throw Problem.publish }
            close(fd)
            fd = child
        }
        let stem = directory ? name : (name as NSString).deletingPathExtension
        let suffix = directory ? "" : "." + (name as NSString).pathExtension
        for number in 1...1000 {
            let leaf = stem + (number == 1 ? "" : " (" + String(number) + ")") + suffix
            guard validComponent(leaf), !leaf.hasPrefix(".") else { throw Problem.unsafe }
            if directory { try Task.checkCancellation() }
            guard await allowed() else { throw CancellationError() }
            if directory { try Task.checkCancellation() }
            if BBPublishDownload(file.path, fd, leaf) == 0 {
                return folder.appendingPathComponent(leaf, isDirectory: directory)
            }
            if errno != EEXIST { throw errno == ENOSPC ? Problem.space : Problem.publish }
        }
        throw Problem.publish
    }

    private static func validComponent(_ part: String) -> Bool {
        !part.isEmpty && part != "." && part != ".." && part.utf8.count <= 255 &&
        !part.contains("/") && !part.contains("\\") && !part.contains(":") &&
        !part.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .format }
    }

    private struct Result {
        var wrapper: String?
        var packages: [Package] = []
    }

    // libarchive may present some Unix special entries as regular ZIP files.
    // Check the central directory before opening the reader (also bounds its index).
    private static func validateZIP(_ fd: Int32, size: Int64, limits: Limits) throws -> Int {
        func readAt(_ position: Int64, _ count: Int) throws -> [UInt8] {
            guard position >= 0, position <= size - Int64(count) else { throw Problem.damaged }
            var bytes = [UInt8](repeating: 0, count: count)
            guard pread(fd, &bytes, count, off_t(position)) == count else { throw Problem.damaged }
            return bytes
        }
        func number(_ bytes: [UInt8], _ offset: Int, _ length: Int = 2) -> Int64 {
            var value: UInt64 = 0
            for i in 0..<length { value |= UInt64(bytes[offset + i]) << (i * 8) }
            return Int64(clamping: value)
        }
        let length = min(65557, Int(size))
        let tail = try readAt(size - Int64(length), length)
        guard let end = stride(from: length - 22, through: 0, by: -1).first(where: {
            tail[$0] == 0x50 && number(tail, $0, 4) == 0x06054b50 &&
                number(tail, $0 + 20) == Int64(length - $0 - 22)
        }), number(tail, end + 4, 4) == 0 else { throw Problem.damaged }
        var entries = number(tail, end + 10)
        var offset = number(tail, end + 16, 4)
        var centralSize = number(tail, end + 12, 4)
        var boundary = size - Int64(length - end)
        if entries == 0xffff || offset == 0xffffffff || centralSize == 0xffffffff {
            let locator = try readAt(boundary - 20, 20)
            guard number(locator, 0, 4) == 0x07064b50, number(locator, 16, 4) == 1 else { throw Problem.damaged }
            boundary = number(locator, 8, 8)
            let record = try readAt(boundary, 56)
            guard number(record, 0, 4) == 0x06064b50, number(record, 16, 8) == 0 else { throw Problem.damaged }
            entries = number(record, 32, 8)
            centralSize = number(record, 40, 8)
            offset = number(record, 48, 8)
        }
        guard entries > 0, entries <= limits.entries else { throw Problem.limit }
        guard offset <= boundary, centralSize == boundary - offset else { throw Problem.damaged }
        for _ in 0..<entries {
            try Task.checkCancellation()
            let item = try readAt(offset, 46)
            guard number(item, 0, 4) == 0x02014b50 else { throw Problem.damaged }
            guard number(item, 8) & 0x41 == 0 else { throw Problem.encrypted }
            let unixType = number(item, 40) & 0xf000
            guard unixType == 0 || unixType == 0x4000 || unixType == 0x8000 else { throw Problem.unsafe }
            let size = Int(number(item, 28))
            guard size > 0, size <= 768 else { throw Problem.unsafe }
            let name = try readAt(offset + 46, size)
            guard !name.contains(0), !name.contains(92) else { throw Problem.unsafe }
            offset += 46 + Int64(size) + number(item, 30) + number(item, 32)
        }
        guard offset == boundary else { throw Problem.damaged }
        return Int(entries)
    }

    // Some readers report EOF even when a complete file is followed by a
    // missing end marker. Accept only single-volume archives with a final block.
    private static func checkRAREnd(_ fd: Int32, size: Int64, version5: Bool) throws {
        let length = min(64, Int(size))
        var tail = [UInt8](repeating: 0, count: length)
        guard length >= 8, pread(fd, &tail, length, off_t(size - Int64(length))) == length else {
            throw Problem.damaged
        }
        func checksum(_ bytes: ArraySlice<UInt8>) -> UInt32 {
            var crc = UInt32.max
            for byte in bytes {
                crc ^= UInt32(byte)
                for _ in 0..<8 { crc = (crc >> 1) ^ ((crc & 1) == 1 ? 0xedb88320 : 0) }
            }
            return ~crc
        }
        if version5 {
            let block = tail.suffix(8)
            let crc = block.prefix(4).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            guard block.suffix(4).elementsEqual([3, 5, 4, 0]) || block.suffix(4).elementsEqual([3, 5, 0, 0]),
                  checksum(block.suffix(4)) == crc else { throw Problem.damaged }
        } else {
            for start in 0...(length - 7) where tail[start + 2] == 0x7b {
                let size = Int(tail[start + 5]) | (Int(tail[start + 6]) << 8)
                let crc = UInt32(tail[start]) | (UInt32(tail[start + 1]) << 8)
                if start + size == length, tail[start + 3] & 1 == 0,
                   checksum(tail[(start + 2)...]) & 0xffff == crc { return }
            }
            throw Problem.damaged
        }
    }

    private static func extract(_ file: URL, kind: BBMiniDownloadKind, into root: URL,
                                appsOnly: Bool, allowsAPK: Bool, limits: Limits) throws -> Result {
        try Task.checkCancellation()
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw Problem.damaged }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & BBFileMask == BBRegular, info.st_size > 0 else {
            throw Problem.damaged
        }
        guard info.st_size <= limits.expanded else { throw Problem.limit }
        var header = [UInt8](repeating: 0, count: 8)
        guard pread(fd, &header, 8, 0) == 8, let reader = archive_read_new() else { throw Problem.damaged }
        defer { archive_read_free(reader) }
        var expectedCount: Int?
        let supported: Int32
        switch kind {
        case .zip where header.starts(with: [0x50,0x4b,3,4]):
            // Require a central directory so a truncated ZIP cannot succeed via streaming fallback.
            expectedCount = try validateZIP(fd, size: Int64(info.st_size), limits: limits)
            supported = archive_read_support_format_zip_seekable(reader)
        case .sevenZip where header.starts(with: [0x37,0x7a,0xbc,0xaf,0x27,0x1c]):
            supported = archive_read_support_format_7zip(reader)
        case .rar where header.starts(with: [0x52,0x61,0x72,0x21,0x1a,7,0]):
            try checkRAREnd(fd, size: Int64(info.st_size), version5: false)
            supported = archive_read_support_format_rar(reader)
        case .rar where header == [0x52,0x61,0x72,0x21,0x1a,7,1,0]:
            try checkRAREnd(fd, size: Int64(info.st_size), version5: true)
            supported = archive_read_support_format_rar5(reader)
        default: throw Problem.damaged
        }
        guard supported == ARCHIVE_OK, archive_read_open_fd(reader, fd, 65536) == ARCHIVE_OK else { throw Problem.damaged }
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var result = Result()
        var seen = Set<String>()
        var total: Int64 = 0
        var count = 0
        var files = 0
        var singleRoot = true
        var buffer = [UInt8](repeating: 0, count: 65536)
        var entry: OpaquePointer?
        while true {
            try Task.checkCancellation()
            let status = archive_read_next_header(reader, &entry)
            if status == ARCHIVE_EOF { break }
            guard status == ARCHIVE_OK, let entry else { throw Problem.damaged }
            count += 1
            guard count <= limits.entries else { throw Problem.limit }
            guard archive_entry_is_encrypted(entry) == 0 else { throw Problem.encrypted }
            let type = archive_entry_filetype(entry)
            let directory = type == BBDirectory
            guard directory || type == BBRegular,
                  archive_entry_hardlink(entry) == nil, archive_entry_symlink(entry) == nil,
                  archive_entry_sparse_count(entry) == 0,
                  let raw = archive_entry_pathname_utf8(entry) ?? archive_entry_pathname(entry),
                  var path = String(validatingUTF8: raw), path.utf8.count <= 768 else { throw Problem.unsafe }
            if directory && path.hasSuffix("/") { path.removeLast() }
            let parts = path.components(separatedBy: "/")
            guard parts.count <= 32, parts.allSatisfy(validComponent),
                  seen.insert(path.precomposedStringWithCanonicalMapping.lowercased()).inserted else { throw Problem.unsafe }
            let declared = archive_entry_size(entry)
            guard declared >= 0, declared <= limits.item, declared <= limits.expanded - total else { throw Problem.limit }
            if directory && declared != 0 { throw Problem.unsafe }
            if count == 1 { result.wrapper = parts[0] }
            if parts[0] != result.wrapper || (!directory && parts.count == 1) { singleRoot = false }
            let candidate = BBMiniDownloadKind(rawValue: (path as NSString).pathExtension.lowercased())
            let isPackage = candidate == .ipa || candidate == .tipa || (allowsAPK && candidate == .apk)
            let keep = !appsOnly || (!directory && isPackage && !parts.contains { $0.hasPrefix(".") || $0 == "__MACOSX" })
            // Never hand libarchive a destination pathname or restore archive permissions.
            let target = root.appendingPathComponent(path, isDirectory: directory)
            if keep {
                let parent = directory ? target : target.deletingLastPathComponent()
                try fm.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
            if directory { continue }
            files += 1
            if keep {
                try checkSpace(root, bytes: declared, reserve: limits.reserve)
                if appsOnly, let candidate {
                    guard result.packages.count < 100 else { throw Problem.limit }
                    result.packages.append(Package(id: path, url: target, kind: candidate))
                }
            }
            let output = keep ? open(target.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600) : -1
            guard !keep || output >= 0 else { throw errno == ENOSPC ? Problem.space : Problem.unsafe }
            var closed = false
            defer { if output >= 0 && !closed { close(output) } }
            var received: Int64 = 0
            while true {
                try Task.checkCancellation()
                let n = archive_read_data(reader, &buffer, 65536)
                guard n >= 0 else { throw Problem.damaged }
                if n == 0 { break }
                guard Int64(n) <= declared - received, Int64(n) <= limits.expanded - total else { throw Problem.limit }
                received += Int64(n)
                total += Int64(n)
                if keep {
                    try buffer.withUnsafeBytes { bytes in
                        var offset = 0
                        while offset < n {
                            let sent = write(output, bytes.baseAddress!.advanced(by: offset), n - offset)
                            guard sent > 0 else { throw errno == ENOSPC ? Problem.space : Problem.publish }
                            offset += sent
                        }
                    }
                }
            }
            if keep {
                closed = true
                guard close(output) == 0 else { throw Problem.publish }
            }
            guard received == declared else { throw Problem.damaged }
        }
        guard expectedCount == nil || expectedCount == count, files > 0, total > 0, archive_read_has_encrypted_entries(reader) <= 0,
              archive_read_close(reader) == ARCHIVE_OK else { throw Problem.damaged }
        if !singleRoot { result.wrapper = nil }
        return result
    }

    private static func checkSpace(_ folder: URL, bytes: Int64, reserve: Int64) throws {
        let attributes = try fm.attributesOfFileSystem(forPath: folder.path)
        guard let free = (attributes[.systemFreeSize] as? NSNumber)?.int64Value,
              free >= reserve, bytes <= free - reserve else { throw Problem.space }
    }
}
