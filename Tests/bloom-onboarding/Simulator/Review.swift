import SwiftUI

/// The simulator target includes production views but no accounts, extensions or live services.
@main
struct Review: App {
    @State private var progress = BBWizardProgress(step: .wifi, provider: "side")
    @State private var showCleanup = false
    @State private var staged = "Preparando…"

    init() {
        let trash = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents/ROMs/.Trash")
        try! FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        try! Data(repeating: 17, count: 8192).write(to: trash.appendingPathComponent("Fixture.rom"))
    }

    private static func verifyStaging() throws {
        let fm = FileManager.default
        let source = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ipa")
        let input = Data(repeating: 0x41, count: 30_000_000)
        try input.write(to: source)
        defer { try? fm.removeItem(at: source) }
        for representation in [false, true] {
            let token = UUID().uuidString
            let dest = try LocalFiles.location("Inbox", token: token)
            defer { try? fm.removeItem(at: dest) }
            try LocalFiles.stage(source, token: token, representation: representation)
            guard try Data(contentsOf: dest) == input else { throw CocoaError(.fileReadCorruptFile) }
        }
        let empty = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".tipa")
        try Data().write(to: empty)
        defer { try? fm.removeItem(at: empty) }
        do {
            try LocalFiles.stage(empty, token: UUID().uuidString)
            throw CocoaError(.fileWriteUnknown)
        } catch let error as CocoaError where error.code == .fileReadCorruptFile {}
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                if CommandLine.arguments.contains("-providerFixture") {
                    ProviderFixture()
                } else if staged != "OK" {
                    Text(staged).task {
                        do {
                            try await Task.detached { try Self.verifyStaging() }.value
                            staged = "OK"
                        } catch {
                            staged = "Error de transferencia " + String((error as NSError).code)
                        }
                    }
                } else if showCleanup {
                    BloomStorageCleanupView(trashRoot: "ROMs", didChange: {})
                } else {
                    BBWizardPreferences(progress: $progress, tint: .indigo, onBack: {}, onNext: {
                        showCleanup = true
                    })
                }
            }
        }
    }
}
