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
                } else if CommandLine.arguments.contains("-wizardFixture") {
                    WizardFixture()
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

// The simulator has no host preferences, pairing, signer or game library.
enum LiveContainerPreferencesAdapter { static let defaults = UserDefaults.standard }
enum BloomBoxWizardPalette { static func color(_ hex: String) -> Color { .indigo } }
enum BloomBoxL10n {
    static let isEnglish = false
    static let isBrazilianPortuguese = false
    static func pick(_ es: String, _ en: String, useEnglish: Bool) -> String { useEnglish ? en : es }
}

private struct WizardFixture: View {
    @State private var step = BBWizardProgress.Step.welcome
    @State private var destination: String?
    private var preview: Bool { CommandLine.arguments.contains("-previewFixture") }
    var body: some View {
        if let destination {
            Button(destination) { self.destination = nil }
                .accessibilityIdentifier("mock." + destination)
        } else if step == .welcome {
            BloomBoxWizardWelcomeView(isPreview: preview, accentHex: "8A6CF4",
                                      onFinish: { step = .performance }, onClosePreview: {})
        } else {
            BBWizardPlayPage(page: step == .performance ? .performance : .summary(launcher: "Minimal", provider: "BariStore", deferred: false),
                             preview: preview, english: false, accent: .indigo, ink: .white,
                             paired: true, ramConfirmed: false, ramDetail: "Pendiente",
                             openJIT: { destination = "jit" }, openRAM: { destination = "ram" },
                             back: { step = .performance },
                             next: {
                                 if step == .performance { step = .ready }
                                 else { destination = "home" }
                             },
                             guide: { destination = "tour" })
                .id(step)
        }
    }
}
