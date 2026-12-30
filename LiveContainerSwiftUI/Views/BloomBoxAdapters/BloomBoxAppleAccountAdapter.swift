import Foundation
import SwiftUI
import Darwin
import UIKit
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

    static func openGuest() { LCUtils.openSideStore() }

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

enum SideStoreWidgetDates {
    static func readPublishedApps() -> SideStoreWidgetApps? {
        guard let groupID = LCSharedUtils.appGroupID(),
              let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
        else { return nil }
        let file = directory.appendingPathComponent("widget_data.json")
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink == false,
              let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: SideStoreWidgetApps.maximumBytes + 1) else { return nil }
        return SideStoreWidgetApps.decode(data)
    }
}

/// Launch the existing embedded signer, never the external URL handler.
/// The caller owns the staged file until the signer has consumed it.
@MainActor
enum SideStoreGuestInstall {
    static func submit(_ file: URL, delegate: LCAppModelDelegate? = nil) async throws {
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
              let link = SideStoreInstallLink.link(for: file) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let signer = LCAppModel(appInfo: BuiltInSideStoreAppInfo.shared, delegate: delegate)
        try await signer.runApp(multitask: false, bundleIdOverride: "builtinSideStore", urlStr: link.absoluteString)
    }
}
