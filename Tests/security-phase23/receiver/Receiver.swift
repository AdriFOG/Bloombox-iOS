import SwiftUI

// Offline receiver. Only inspect the fixed synthetic fixture and never persist input.
@main
struct Receiver: App {
    @State private var result = "Esperando la prueba de BloomBox"
    @State private var count = 0

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 24) {
                Text("BloomBox Receiver").font(.title)
                Text(result)
                Text("Entregas: \(count)")
            }
            .padding()
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                count += 1
                result = activity.webpageURL?.absoluteString == "https://example.org/watch?v=BloomBox%2BTest&t=42#chapter"
                    ? "HTTPS exacto · actividad web" : "Actividad web distinta"
            }
            .onOpenURL { url in
                count += 1
                guard url.isFileURL else { result = "URL ordinaria, sin actividad web"; return }
                let folder = url.deletingLastPathComponent()
                guard url.lastPathComponent == "BloomBox.txt",
                      UUID(uuidString: folder.lastPathComponent) != nil,
                      folder.deletingLastPathComponent().lastPathComponent == "BloomBoxShare-v1"
                else { result = "Ruta distinta de la copia esperada"; return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    let file = try FileHandle(forReadingFrom: url)
                    defer { try? file.close() }
                    let data = try file.read(upToCount: 64) ?? Data()
                    result = data == Data("BloomBox fixture 424\n".utf8)
                        ? "Copia TXT exacta" : "TXT distinto"
                } catch { result = "Copia inaccesible" }
            }
        }
    }
}
