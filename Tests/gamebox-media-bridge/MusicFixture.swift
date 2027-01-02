import SwiftUI

// These three host dependencies are the only substitutes for the signed app.
enum LCSharedUtils { static func appGroupID() -> String? { nil } }
enum LiveContainerPreferencesAdapter { static let defaults = UserDefaults.standard }
enum BloomBoxL10n {
    static let isEnglish = true
    static func pick(_ es: String, _ en: String, useEnglish: Bool) -> String { useEnglish ? en : es }
}

@main
struct MusicFixture: App {
    @State private var panel = GameBoxMusicPresentation()
    @State private var game = "Selected game"
    @State private var opened: [String] = []
    private let group: URL
    private let args = ProcessInfo.processInfo.arguments
    init() {
        group = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: group, withIntermediateDirectories: false)
        try! GameBoxMusicBridge(root: group).setEnabled(true)
    }
    var body: some Scene {
        WindowGroup {
            VStack {
                GameBoxMusicButton { panel.isOpen = true }
                Button(game) { game = "Other game" }
                Text(opened.joined(separator: "|")).accessibilityIdentifier("handoffs")
                Text(GameBoxMusicBridge(root: group).command?.action ?? "No audio command").accessibilityIdentifier("mailbox")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(!panel.isOpen)
            .accessibilityHidden(panel.isOpen)
            .overlay {
                if panel.isOpen {
                    GameBoxMusicCard(folders: [:], controllerInput: panel.input,
                        controllerConnected: false, groupRoot: { group }) { panel.isOpen = false }
                }
            }
            .environment(\.openURL, OpenURLAction { url in
                opened.append(url.absoluteString)
                return args.contains("missing") && url.scheme == "bloomboxmedia" ? .discarded : .handled
            })
            .task {
                guard args.contains("playing") || args.contains("paused") else { return }
                var ticket = UUID().uuidString
                var rate = args.contains("paused") ? 0 : 1
                var receipt: String?
                let bridge = GameBoxMusicBridge(root: group)
                while !Task.isCancelled {
                    if let command = bridge.command, command.ticket == ticket {
                        rate = command.action == "pause" ? 0 : 1
                        receipt = command.id
                        ticket = UUID().uuidString
                    }
                    var fields: [String: Any] = ["version": 1, "source": GameBoxMusicSource.youtube.rawValue,
                        "title": "Fixture song", "artist": "Fixture artist", "duration": 60, "position": 10, "rate": rate,
                        "updatedAt": Date(), "positionAt": Date(), "ticket": ticket]
                    if args.contains("queue") { fields["supportedActions"] = ["pause", "play", "next"] }
                    if args.contains("metadata") { fields.removeValue(forKey: "ticket") }
                    if let receipt {
                        fields["ackID"] = receipt
                        fields["ackStatus"] = "confirmed"
                    }
                    let data = try! PropertyListSerialization.data(fromPropertyList: fields, format: .binary, options: 0)
                    try! data.write(to: group.appendingPathComponent("MediaBloomGameBoxV1.plist"), options: .atomic)
                    do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                }
            }
        }
    }
}
