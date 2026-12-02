import Foundation

enum BloomBoxUpdateChannel: String, CaseIterable, Identifiable {
    case stable, beta, nightly
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

struct BloomBoxUpdateRelease: Identifiable, Decodable, Sendable {
    struct Asset: Decodable, Sendable {
        let name: String
        let browser_download_url: URL
        let digest: String?
        let size: Int64
    }
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let published_at: Date?
    let target_commitish: String?
    let body: String?
    let assets: [Asset]
    var id: String { tag_name }
    var channel: BloomBoxUpdateChannel? {
        if tag_name.range(of: #"^v[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil && !prerelease { return .stable }
        if tag_name.range(of: #"^v[0-9]+\.[0-9]+\.[0-9]+-beta\.[0-9]+$"#, options: .regularExpression) != nil && prerelease { return .beta }
        if tag_name.range(of: #"^nightly-[0-9]+-[0-9a-f]{7,40}$"#, options: .regularExpression) != nil && prerelease { return .nightly }
        return nil
    }
    var officialAsset: Asset? {
        guard !draft, channel != nil, published_at != nil else { return nil }
        let matches = assets.filter { $0.name == BloomBoxRAMRelease.assetName }
        guard matches.count == 1, let asset = matches.first,
              asset.size > 0, asset.size < 1024 * 1024 * 1024,
              let digest = asset.digest, digest.range(of: #"^sha256:[a-fA-F0-9]{64}$"#, options: .regularExpression) != nil,
              let parts = URLComponents(url: asset.browser_download_url, resolvingAgainstBaseURL: false),
              parts.scheme == "https", parts.host == "github.com", parts.port == nil,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.percentEncodedPath == "/AdriFOG/Bloombox-iOS/releases/download/\(tag_name)/\(asset.name)" else { return nil }
        return asset
    }
    var versionParts: [Int] {
        tag_name.dropFirst().split(whereSeparator: { $0 == "." || $0 == "-" }).map { Int($0) ?? 0 }
    }
    static func newer(_ a: Self, _ b: Self) -> Bool {
        if a.channel != .nightly && b.channel != .nightly && a.versionParts != b.versionParts {
            return b.versionParts.lexicographicallyPrecedes(a.versionParts)
        }
        return (a.published_at ?? .distantPast) > (b.published_at ?? .distantPast)
    }
}


/// A user's manual browsing channel never changes the announcement policy.
enum BloomBoxUpdatePolicy {
    static func isNewer(_ release: BloomBoxUpdateRelease, installedTag: String, installedCommit: String, installedDate: Date?) -> Bool {
        guard release.officialAsset != nil, let channel = release.channel,
              !installedTag.isEmpty, release.id != installedTag else { return false }
        // Stable promotion of a beta may deliberately reuse the same commit.
        if channel != .stable && !installedCommit.isEmpty && release.target_commitish == installedCommit { return false }
        if channel == .nightly {
            if installedTag.hasPrefix("nightly-") {
                let oldRun = installedTag.split(separator: "-").dropFirst().first.flatMap { Int64($0) }
                let newRun = release.id.split(separator: "-").dropFirst().first.flatMap { Int64($0) }
                if let oldRun, let newRun { return newRun > oldRun }
            }
            guard let installedDate, let published = release.published_at else { return false }
            return published > installedDate
        }
        if installedTag.hasPrefix("nightly-") {
            // Nightlies have no semantic base version in existing installations.
            // Do not advertise old public releases as updates.
            guard let installedDate, let published = release.published_at else { return false }
            return published > installedDate
        }
        guard installedTag.range(of: #"^v[0-9]+\.[0-9]+\.[0-9]+(-(alpha|beta)\.[0-9]+)?$"#, options: .regularExpression) != nil else { return false }
        let installed = installedTag.dropFirst().split(whereSeparator: { $0 == "." || $0 == "-" }).map { Int($0) ?? 0 }
        let oldBase = Array(installed.prefix(3))
        let newBase = Array(release.versionParts.prefix(3))
        if oldBase != newBase { return oldBase.lexicographicallyPrecedes(newBase) }
        if installedTag.contains("-alpha.") { return true }
        guard installedTag.contains("-beta.") else { return false }
        return channel == .stable || installed.lexicographicallyPrecedes(release.versionParts)
    }

    static func latest(in channel: BloomBoxUpdateChannel, releases: [BloomBoxUpdateRelease],
                       installedTag: String, installedCommit: String, installedDate: Date?,
                       skippedTag: String) -> BloomBoxUpdateRelease? {
        guard let newest = releases.filter({ $0.channel == channel && $0.officialAsset != nil })
            .sorted(by: BloomBoxUpdateRelease.newer).first,
            channel == .stable || newest.id != skippedTag,
            isNewer(newest, installedTag: installedTag, installedCommit: installedCommit, installedDate: installedDate) else { return nil }
        return newest
    }

    static func announcements(releases: [BloomBoxUpdateRelease], installedTag: String,
                              installedCommit: String, installedDate: Date?, skippedTag: String,
                              beta: Bool, nightly: Bool) -> [BloomBoxUpdateRelease] {
        let channels: [BloomBoxUpdateChannel] = [.stable] + (beta ? [.beta] : []) + (nightly ? [.nightly] : [])
        return channels.compactMap { latest(in: $0, releases: releases, installedTag: installedTag,
            installedCommit: installedCommit, installedDate: installedDate, skippedTag: skippedTag) }
    }
}

/// Owned update files are never placed in Caches or tmp. No guest or user files
/// are touched. The download is first moved to a private partial file and only
/// promoted to a ready IPA after the caller's full integrity validation.
enum BloomBoxUpdateStorage {
    static func directory(fileManager: FileManager = .default) throws -> URL {
        var root = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                      appropriateFor: nil, create: true)
            .appendingPathComponent("BloomBoxVerifiedUpdates", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? root.setResourceValues(values)
        return root
    }

    static func destination(_ asset: BloomBoxUpdateRelease.Asset, in root: URL) throws -> URL {
        guard let digest = asset.digest, digest.range(of: #"^sha256:[a-fA-F0-9]{64}$"#, options: .regularExpression) != nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return root.appendingPathComponent(String(digest.dropFirst(7)).lowercased() + ".ipa")
    }

    static func hasExpectedFile(_ url: URL, size: Int64) -> Bool {
        // URLResourceValues may cache metadata after the file is deleted.
        // Read fresh attributes every time, including when reusing the same URL.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let actualSize = attributes[.size] as? NSNumber else { return false }
        return actualSize.int64Value == size
    }

    static func retainDownload(_ source: URL, in root: URL, fileManager: FileManager = .default) throws -> URL {
        let partial = root.appendingPathComponent(UUID().uuidString + ".partial")
        try fileManager.moveItem(at: source, to: partial)
        return partial
    }

    static func handoffDirectory(in root: URL, fileManager: FileManager = .default) throws -> URL {
        let directory = root.appendingPathComponent("SideStoreHandoff", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func stage(_ source: URL, size: Int64, in root: URL, fileManager: FileManager = .default) throws -> URL {
        guard hasExpectedFile(source, size: size) else { throw CocoaError(.fileReadNoSuchFile) }
        let directory = try handoffDirectory(in: root, fileManager: fileManager)
        let target = directory.appendingPathComponent(UUID().uuidString + ".ipa")
        do {
            try fileManager.copyItem(at: source, to: target)
            guard hasExpectedFile(target, size: size) else { throw CocoaError(.fileReadCorruptFile) }
        } catch {
            try? fileManager.removeItem(at: target)
            throw error
        }
        return target
    }

    // Compare names, not URL equality: directory listings may return a file
    // URL with different base/reference metadata for exactly the same path.
    // Only our strictly named, regular files are eligible for deletion.
    // Call this only outside the installation/handoff flow.
    static func pruneIdle(in root: URL, preserving active: URL, fileManager: FileManager = .default,
                          now: Date = Date(), log: (String) -> Void = { _ in }) {
        let keep = active.lastPathComponent.lowercased()
        let activePath = active.standardizedFileURL.resolvingSymlinksInPath().path
        guard keep.range(of: #"^[a-f0-9]{64}\.ipa$"#, options: .regularExpression) != nil,
              active.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path ==
                  root.standardizedFileURL.resolvingSymlinksInPath().path,
              fileManager.fileExists(atPath: activePath) else {
            log("cleanup.skip reason=no_active_ipa")
            return
        }
        func prune(_ directory: URL, handoff: Bool) {
            guard let attrs = try? fileManager.attributesOfItem(atPath: directory.path),
                  attrs[.type] as? FileAttributeType == .typeDirectory else { return }
            let names: [String]
            do { names = try fileManager.contentsOfDirectory(atPath: directory.path) }
            catch { log("cleanup.list_failed " + BloomBoxUpdateLog.safeError(error)); return }
            for name in names {
                let normalized = name.lowercased()
                if !handoff && normalized == keep { continue }
                let owned: Bool
                if handoff {
                    owned = normalized.hasSuffix(".ipa") &&
                        UUID(uuidString: String(name.dropLast(4))) != nil
                } else {
                    owned = normalized.range(of: #"^[a-f0-9]{64}\.ipa$"#, options: .regularExpression) != nil
                }
                guard owned else { continue }
                let candidate = directory.appendingPathComponent(name)
                guard candidate.standardizedFileURL.resolvingSymlinksInPath().path != activePath,
                      let info = try? fileManager.attributesOfItem(atPath: candidate.path),
                      info[.type] as? FileAttributeType == .typeRegular else { continue }
                if handoff {
                    guard let modified = info[.modificationDate] as? Date,
                          now.timeIntervalSince(modified) > 7 * 86400 else { continue }
                }
                let reason = handoff ? "expired_handoff" : "obsolete_cache"
                log("cleanup.remove.start file=" + name + " reason=" + reason)
                do {
                    try fileManager.removeItem(at: candidate)
                    log("cleanup.remove.success file=" + name + " reason=" + reason)
                } catch {
                    log("cleanup.remove.error file=" + name + " reason=" + reason + " " + BloomBoxUpdateLog.safeError(error))
                }
            }
        }
        prune(root, handoff: false)
        prune(root.appendingPathComponent("SideStoreHandoff", isDirectory: true), handoff: true)
    }

    static func isOwnedHandoff(_ file: URL, in root: URL) -> Bool {
        file.isFileURL && file.pathExtension.lowercased() == "ipa" &&
        UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil &&
        file.deletingLastPathComponent().standardizedFileURL == root.appendingPathComponent("SideStoreHandoff", isDirectory: true).standardizedFileURL &&
        (try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])).map { $0.isRegularFile == true && $0.isSymbolicLink != true } == true
    }
}

/// Consume URLSession's temporary file inside its completion handler, not
/// after returning to an async caller. URLSession owns the temporary location.
enum BloomBoxUpdateTransfer {
    static func finish(file: URL?, response: URLResponse?, error: Error?, in root: URL) throws -> URL {
        if let error { throw NSError(domain: "BloomBoxUpdateTransfer", code: 1, userInfo: [NSUnderlyingErrorKey: error]) }
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "BloomBoxUpdateTransfer", code: 2)
        }
        guard http.statusCode == 200 else {
            throw NSError(domain: "BloomBoxUpdateHTTP", code: http.statusCode)
        }
        guard let file else { throw NSError(domain: "BloomBoxUpdateTransfer", code: 3) }
        do {
            return try BloomBoxUpdateStorage.retainDownload(file, in: root)
        } catch {
            throw NSError(domain: "BloomBoxUpdateTransfer", code: 4, userInfo: [NSUnderlyingErrorKey: error])
        }
    }
}

/// Local diagnostic history. Only callers' fixed event names, public release
/// tags, byte counts and numeric error codes are logged. No URLs or user paths.
enum BloomBoxUpdateLog {
    static let maximumBytes = 64 * 1024
    static func file(in root: URL) -> URL {
        root.appendingPathComponent("BloomBox-Updater.log")
    }
    static func append(_ event: String, in root: URL) throws {
        let url = file(in: root)
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let line = Data((timestamp + " " + event + "\n").utf8)
        var data = (try? Data(contentsOf: url)) ?? Data()
        data.append(line)
        if data.count > maximumBytes {
            data = Data(data.suffix(maximumBytes))
            if let newline = data.firstIndex(of: 10) {
                data = Data(data.dropFirst(newline + 1))
            }
        }
        try data.write(to: url, options: .atomic)
    }
    static func safeError(_ error: Error) -> String {
        let ns = error as NSError
        let known = ["NSCocoaErrorDomain", "NSURLErrorDomain", "NSPOSIXErrorDomain",
                     "BloomBoxUpdater", "BloomBoxUpdateTransfer", "BloomBoxUpdateHTTP", "BloomBoxRAMIPA"]
        func code(_ item: NSError) -> String {
            (known.contains(item.domain) ? item.domain : "other") + ":" + String(item.code)
        }
        var result = code(ns)
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            result += " underlying=" + code(underlying)
        }
        return result
    }
}
