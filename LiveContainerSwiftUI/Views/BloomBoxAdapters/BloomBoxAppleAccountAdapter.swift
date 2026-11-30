import Foundation
import Security

/// Check existence only, never retrieve credential values or query passwords.
@MainActor
enum BloomBoxAppleAccount {
    private static func presence(_ account: String) -> BloomBoxAccountPolicy.Presence {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.kdt.livecontainer",
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnData as String: false,
            kSecReturnAttributes as String: false,
            kSecReturnRef as String: false
        ]
        switch SecItemCopyMatching(query as CFDictionary, nil) {
        case errSecSuccess: return .present
        case errSecItemNotFound: return .absent
        default: return .unknown
        }
    }

    static func state() -> BloomBoxAccountPolicy.State {
        guard UserDefaults.sideStoreExist() else { return .unavailable }
        return BloomBoxAccountPolicy.state(available: true,
            email: presence("appleIDEmailAddress"),
            token: presence("appleIDXcodeToken"),
            adsid: presence("appleIDAdsid"))
    }

    /// Use the original bundled SideStore login and 2FA, not a replica form.
    static func open(mode: String) async throws {
        guard UserDefaults.sideStoreExist() else {
            throw NSError(domain: "BloomBoxAccount", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "SideStore is not included in this build."])
        }
        guard BloomBoxAccountPolicy.Destination(rawValue: mode) != nil else {
            throw CocoaError(.featureUnsupported)
        }
        let defaults = LCUtils.appGroupUserDefault
        let request = BloomBoxAccountPolicy.request(mode: mode)
        defaults.set(request, forKey: BloomBoxAccountPolicy.requestKey)
        defaults.synchronize()
        do {
            let app = LCAppModel(appInfo: BuiltInSideStoreAppInfo.shared)
            try await app.runApp(multitask: false, bundleIdOverride: "builtinSideStore")
        } catch {
            let current = defaults.dictionary(forKey: BloomBoxAccountPolicy.requestKey)?["id"] as? String
            if current == (request["id"] as? String) {
                defaults.removeObject(forKey: BloomBoxAccountPolicy.requestKey)
            }
            throw error
        }
    }
}


/// Only published app metadata and the existing presence-only account policy
/// cross this boundary. Do not open the signer's private database.
@MainActor
struct BloomSignEmbeddedStatusAdapter: BloomSignStatusProvider {
    func snapshot() -> BloomSignSnapshot {
        let account: BloomSignAccountStatus
        switch BloomBoxAppleAccount.state() {
        case .unavailable: account = .unavailable
        case .notLinked: account = .notLinked
        case .incomplete: account = .incomplete
        case .saved: account = .saved
        case .unknown: account = .unknown
        }
        guard account != .unavailable else {
            return BloomSignSnapshot(engineVersion: nil, account: account, publishedApps: nil)
        }
        let framework = Bundle.main.bundleURL
            .appendingPathComponent("Frameworks/SideStoreApp.framework", isDirectory: true)
        let version = Bundle(url: framework)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return BloomSignSnapshot(engineVersion: version, account: account,
                                 publishedApps: Self.readPublishedApps())
    }

    static func readPublishedApps() -> BloomSignPublishedApps? {
        guard let groupID = LCSharedUtils.appGroupID(),
              let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
        else { return nil }
        let file = directory.appendingPathComponent("widget_data.json")
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink == false,
              let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: BloomSignPublishedApps.maximumBytes + 1) else { return nil }
        return BloomSignPublishedApps.decode(data)
    }
}

/// Launch the existing embedded signer, never the external URL handler.
/// The caller owns the staged file until the signer has consumed it.
@MainActor
enum BloomSignNativeInstallAdapter {
    static func submit(_ file: URL, delegate: LCAppModelDelegate) async throws {
        guard UserDefaults.sideStoreExist() else {
            throw CocoaError(.featureUnsupported)
        }
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("BloomBoxSideStoreHandoff", isDirectory: true)
        guard file.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path,
              UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil,
              let attributes = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              attributes.isRegularFile == true, attributes.isSymbolicLink == false,
              (attributes.fileSize ?? 0) > 0,
              let link = BloomSignNativeInstallRequest.link(for: file) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let signer = LCAppModel(appInfo: BuiltInSideStoreAppInfo.shared, delegate: delegate)
        try await signer.runApp(bundleIdOverride: "builtinSideStore", urlStr: link.absoluteString)
    }
}


/// Local, non-secret receipt survives the embedded app switching processes.
@MainActor
enum BloomSignRenewalAdapter {
    private static let key = "BloomSignRenewalReceiptV1"
    private static var defaults: UserDefaults { LCUtils.appGroupUserDefault }

    static func receipt() -> BloomSignRenewalReceipt? {
        guard let data = defaults.data(forKey: key), data.count <= BloomSignPublishedApps.maximumBytes else { return nil }
        return try? JSONDecoder().decode(BloomSignRenewalReceipt.self, from: data)
    }
    static func clear() { defaults.removeObject(forKey: key) }

    static func openRenewal() async throws {
        let previous = receipt()
        // Never overwrite a still-pending baseline simply because the user
        // reopens the signing engine to finish a renewal.
        let snapshot = BloomSignEmbeddedStatusAdapter.readPublishedApps()
        if let previous, ![.verified, .expired].contains(previous.result(snapshot: snapshot)) {
            try await BloomBoxAppleAccount.open(mode: "apps")
            return
        }
        guard let snapshot, let newReceipt = BloomSignRenewalReceipt(snapshot: snapshot),
              let bytes = try? JSONEncoder().encode(newReceipt) else {
            // Allow manual renewal even without a usable baseline; do not claim success.
            try await BloomBoxAppleAccount.open(mode: "apps")
            return
        }
        defaults.set(bytes, forKey: key)
        defaults.synchronize()
        do { try await BloomBoxAppleAccount.open(mode: "apps") }
        catch {
            if receipt()?.id == newReceipt.id {
                if let previous, let old = try? JSONEncoder().encode(previous) { defaults.set(old, forKey: key) }
                else { clear() }
            }
            throw error
        }
    }
}
