import Foundation
import NetworkExtension
#if TUNNEL_EXTENSION
final class PacketTunnelProvider: NEPacketTunnelProvider {
    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        // Diagnostic only: no DNS, routes, packet reads or forwarding.
        completionHandler(NSError(domain: "BloomTunnelLab.ProviderReached", code: 101,
            userInfo: [NSLocalizedDescriptionKey: "Lab provider reached; deliberately stopped without changing routes."]))
    }
    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}
#else
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = LabController()
        window?.makeKeyAndVisible()
        return true
    }
}

final class LabController: UIViewController {
    private let logView = UITextView()
    private let runButton = UIButton(type: .system)
    private let saveButton = UIButton(type: .system)
    private let removeButton = UIButton(type: .system)
    private let marker = "BloomTunnelLab-0.1"
    private var providerID: String?
    private var busy = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let title = UILabel()
        title.text = "BloomTunnel Lab 0.2"
        title.font = .systemFont(ofSize: 25, weight: .bold)
        let subtitle = UILabel()
        subtitle.text = "Entitlement Lab · perfil y firma. Sin iniciar VPN ni solicitar credenciales."
        subtitle.font = .preferredFont(forTextStyle: .subheadline)
        subtitle.textColor = .secondaryLabel
        subtitle.numberOfLines = 0
        logView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        logView.isEditable = false
        logView.backgroundColor = .secondarySystemBackground
        logView.layer.cornerRadius = 12
        runButton.setTitle("1. Comprobar permisos", for: .normal)
        saveButton.setTitle("2. Probar guardar perfil Lab", for: .normal)
        removeButton.setTitle("3. Eliminar solo perfil Lab", for: .normal)
        runButton.addTarget(self, action: #selector(probe), for: .touchUpInside)
        saveButton.addTarget(self, action: #selector(saveProfile), for: .touchUpInside)
        removeButton.addTarget(self, action: #selector(removeProfile), for: .touchUpInside)
        let copy = UIButton(type: .system)
        copy.setTitle("Copiar / compartir log", for: .normal)
        copy.addTarget(self, action: #selector(share), for: .touchUpInside)
        let portal = UIButton(type: .system)
        portal.setTitle("Abrir portal oficial de Apple", for: .normal)
        portal.addTarget(self, action: #selector(openPortal), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [title, subtitle, runButton, saveButton, removeButton, portal, logView, copy])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: safe.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -16)
        ])
        title.setContentCompressionResistancePriority(.required, for: .vertical)
        subtitle.setContentCompressionResistancePriority(.required, for: .vertical)
        append("UI ready. Pulsa Comprobar permisos para comenzar.")
    }

    private func append(_ line: String) {
        DispatchQueue.main.async {
            self.logView.text = (self.logView.text ?? "") + line + "\n"
            self.logView.scrollRangeToVisible(NSRange(location: self.logView.text.utf16.count, length: 0))
        }
    }
    private func errorText(_ error: Error) -> String {
        let e = error as NSError
        return "\(e.domain) code=\(e.code): \(e.localizedDescription)"
    }
    private func setBusy(_ value: Bool) {
        busy = value
        [runButton, saveButton, removeButton].forEach { $0.isEnabled = !value }
    }
    private func finish() { DispatchQueue.main.async { self.setBusy(false) } }

    private func profileReport(_ bundle: Bundle, label: String) {
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let bytes = try? Data(contentsOf: url),
              let begin = bytes.range(of: Data("<?xml".utf8)),
              let end = bytes.range(of: Data("</plist>".utf8), options: [], in: begin.lowerBound..<bytes.endIndex),
              let profile = try? PropertyListSerialization.propertyList(from: bytes[begin.lowerBound..<end.upperBound], options: [], format: nil),
              let dict = profile as? [String: Any], let ent = dict["Entitlements"] as? [String: Any] else {
            append("\(label): embedded profile unavailable (not proof of absence)"); return
        }
        for key in ["com.apple.developer.networking.networkextension", "com.apple.developer.networking.vpn.api", "com.apple.developer.kernel.increased-memory-limit"] {
            append("\(label) profile \(key): \(ent[key].map { String(describing: $0) } ?? "absent")")
        }
        append("\(label): profile grants are not proof of runtime entitlements")
    }

    @objc private func openPortal() {
        guard let url = URL(string: "https://developer.apple.com/account/resources/identifiers/list") else { return }
        UIApplication.shared.open(url)
    }

    // Read only the current bundle's on-disk Mach-O signature. No private APIs.
    // This is not a kernel/runtime entitlement query.
    private func signatureReport(_ bundle: Bundle, label: String) {
        guard let url = bundle.executableURL,
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            append("\(label) signature: executable unavailable"); return
        }
        func u32(_ o: Int, big: Bool = false) -> UInt32? {
            guard o >= 0, o <= data.count - 4 else { return nil }
            let b = (0..<4).map { UInt32(data[o + $0]) }
            if big { return (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3] }
            return b[0] | (b[1] << 8) | (b[2] << 16) | (b[3] << 24)
        }
        // The lab is built as thin arm64. Fat or transformed files are reported unknown.
        guard u32(0) == 0xfeedfacf, let n = u32(16), let bytes = u32(20),
              n <= 8192, Int(bytes) <= data.count - 32 else {
            append("\(label) signature: unsupported Mach-O layout"); return
        }
        let commandEnd = 32 + Int(bytes)
        var offset = 32
        var region: (Int, Int)?
        for _ in 0..<Int(n) {
            guard offset <= commandEnd - 8, let kind = u32(offset), let size = u32(offset + 4),
                  size >= 8, Int(size) <= commandEnd - offset else { break }
            if kind == 0x1d, size >= 16, let start = u32(offset + 8), let count = u32(offset + 12),
               Int(start) <= data.count, Int(count) <= data.count - Int(start) {
                region = (Int(start), Int(count)); break
            }
            offset += Int(size)
        }
        guard let (base, size) = region, size >= 12,
              u32(base, big: true) == 0xfade0cc0, let length = u32(base + 4, big: true),
              Int(length) <= size, length >= 12, let slots = u32(base + 8, big: true),
              slots <= (length - 12) / 8 else {
            append("\(label) signature: no readable superblob"); return
        }
        var entitlements: [String: Any]?
        var der = false
        for i in 0..<Int(slots) {
            let index = base + 12 + i * 8
            guard let kind = u32(index, big: true), let relative = u32(index + 4, big: true),
                  relative <= length - 8 else { continue }
            let blob = base + Int(relative)
            guard let magic = u32(blob, big: true), let blobLength = u32(blob + 4, big: true),
                  blobLength >= 8, blobLength <= length - relative else { continue }
            if kind == 7 && magic == 0xfade7172 { der = true }
            if kind == 5 && magic == 0xfade7171 {
                let payload = data.subdata(in: (blob + 8)..<(blob + Int(blobLength)))
                entitlements = (try? PropertyListSerialization.propertyList(from: payload, options: [], format: nil)) as? [String: Any]
            }
        }
        append("\(label) signature DER slot: \(der ? "present" : "not found")")
        guard let ent = entitlements else {
            append("\(label) signature XML entitlements: unavailable; permission unknown"); return
        }
        for key in ["com.apple.developer.networking.networkextension", "com.apple.developer.networking.vpn.api", "com.apple.developer.kernel.increased-memory-limit"] {
            append("\(label) signature \(key): \(ent[key].map { String(describing: $0) } ?? "absent")")
        }
        append("\(label): disk signature is not proof of runtime authorization")
    }

    @objc private func probe() {
        guard !busy else { return }
        setBusy(true)
        logView.text = ""
        append("BloomTunnel Lab 0.2 | iOS \(UIDevice.current.systemVersion)")
        let main = Bundle.main
        append("Reported bundle: \(main.bundleIdentifier ?? "unknown")")
        let plugs = main.builtInPlugInsURL.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        let provider = plugs.filter { $0.pathExtension == "appex" }.compactMap { Bundle(url: $0) }.first {
            ($0.infoDictionary?["NSExtension"] as? [String: Any])?["NSExtensionPointIdentifier"] as? String == "com.apple.networkextension.packet-tunnel" &&
            $0.object(forInfoDictionaryKey: "BloomTunnelLabMarker") as? String == marker
        }
        providerID = provider?.bundleIdentifier
        append("Lab extension: \(providerID ?? "NOT FOUND")")
        profileReport(main, label: "App")
        signatureReport(main, label: "App")
        if let provider = provider {
            profileReport(provider, label: "Extension")
            signatureReport(provider, label: "Extension")
        }
        append("Portal check: use SideStore > Developer Portal > App IDs to inspect these two IDs.")
        append("Capability request: only via supported Apple account tools. No request sent by Lab.")
        NETunnelProviderManager.loadAllFromPreferences { managers, error in
            if let error = error { self.append("Tunnel manager read: FAIL \(self.errorText(error))") }
            else { self.append("Tunnel manager read: OK (\(managers?.count ?? 0) visible); read success does not establish write permission") }
            self.finish()
        }
    }

    @objc private func saveProfile() {
        guard !busy else { return }
        guard let id = providerID else {
            append("Save skipped: Lab extension not found. Guest mode cannot establish extension registration; install independently via SideStore."); return
        }
        setBusy(true)
        NETunnelProviderManager.loadAllFromPreferences { managers, error in
            if let error = error { self.append("Save/read: FAIL \(self.errorText(error))"); self.finish(); return }
            let manager = managers?.first { self.isLab($0, id: id) } ?? NETunnelProviderManager()
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = id
            proto.serverAddress = "BloomTunnel Lab (no connection)"
            proto.providerConfiguration = ["labMarker": self.marker]
            manager.protocolConfiguration = proto
            manager.localizedDescription = "BloomTunnel Lab"
            manager.isEnabled = false
            manager.isOnDemandEnabled = false
            manager.saveToPreferences { error in
                if let error = error { self.append("Save profile: FAIL \(self.errorText(error))") }
                else { self.append("Save profile: OK (disabled Lab profile only; provider launch not tested)") }
                self.finish()
            }
        }
    }

    private func isLab(_ manager: NETunnelProviderManager, id: String) -> Bool {
        guard let proto = manager.protocolConfiguration as? NETunnelProviderProtocol else { return false }
        return proto.providerBundleIdentifier == id && proto.providerConfiguration?["labMarker"] as? String == marker
    }

    @objc private func removeProfile() {
        guard !busy, let id = providerID else { return }
        setBusy(true)
        NETunnelProviderManager.loadAllFromPreferences { managers, error in
            if let error = error { self.append("Cleanup/read: FAIL \(self.errorText(error))"); self.finish(); return }
            let own = (managers ?? []).filter { self.isLab($0, id: id) }
            guard !own.isEmpty else { self.append("Cleanup: no Lab profile"); self.finish(); return }
            let group = DispatchGroup()
            for manager in own {
                group.enter()
                manager.removeFromPreferences { error in
                    if let error = error { self.append("Cleanup: FAIL \(self.errorText(error))") }
                    else { self.append("Cleanup: OK") }
                    group.leave()
                }
            }
            group.notify(queue: .main) { self.setBusy(false) }
        }
    }

    @objc private func share() {
        let text = logView.text ?? ""
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("BloomTunnel-Lab.log")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            activity.popoverPresentationController?.sourceView = view
            activity.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            present(activity, animated: true)
        } catch { UIPasteboard.general.string = text }
    }
}
#endif
