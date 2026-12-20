import SwiftUI

@MainActor
struct BloomDownloadRow: View {
    @ObservedObject var job: BloomDownload
    let open: (() -> Void)?
    let reveal: () -> Void
    let remove: () -> Void

    private var status: String {
        switch job.phase {
        case .queued: return downloadText("En espera", "Queued")
        case .connecting: return downloadText("Conectando…", "Connecting…")
        case .retrying: return downloadText("Reintentando…", "Retrying…")
        case .receiving: return downloadText("Descargando", "Downloading")
        case .checking: return downloadText("Verificando…", "Checking…")
        case .importing: return downloadText("Preparando ROM…", "Importing ROM…")
        case .choose: return downloadText("Elige una app para revisar", "Choose an app to review")
        case .app: return downloadText("Lista para instalar", "Ready to install")
        case .rom(let file, _): return downloadText("Guardado en ROMs", "Saved in ROMs") + " · " + file.lastPathComponent
        case .failed(let reason): return reason
        case .cancelled: return downloadText("Cancelada", "Cancelled")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(verbatim: job.name).font(.subheadline.bold()).lineLimit(2)
                Spacer()
                if job.phase.active {
                    Button(downloadText("Cancelar", "Cancel")) { BloomDownloadCenter.shared.cancel(job) }
                        .font(.caption.bold())
                } else {
                    Button(action: remove) { Image(systemName: "xmark.circle.fill").frame(width: 36, height: 36) }
                        .accessibilityLabel(downloadText("Quitar de descargas", "Remove from downloads"))
                }
            }
            HStack {
                Text(status).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if case .receiving = job.phase {
                    if let fraction = job.fraction {
                        Text(fraction, format: .percent.precision(.fractionLength(0)))
                    } else {
                        Text(ByteCountFormatter.string(fromByteCount: Int64(job.bytes), countStyle: .file))
                    }
                } else if case .app = job.phase { Text("100%") }
                else if case .rom = job.phase { Text("100%") }
            }.font(.caption.monospacedDigit())
            if job.phase.active {
                if case .receiving = job.phase, let fraction = job.fraction {
                    ProgressView(value: fraction)
                } else { ProgressView() }
            }
            switch job.phase {
            case .choose(let names, _):
                ForEach(names.indices, id: \.self) { index in
                    Button { BloomDownloadCenter.shared.choose(job, index: index) } label: {
                        Text(verbatim: names[index]).font(.footnote.monospaced()).multilineTextAlignment(.leading)
                    }.buttonStyle(.bordered)
                }
            case .app:
                if let open {
                    Button(downloadText("Revisar instalación", "Review installation"), action: open)
                        .buttonStyle(.borderedProminent)
                }
            case .rom:
                Button(downloadText("Ver carpeta ROMs", "Open ROMs folder"), action: reveal)
                    .buttonStyle(.bordered)
            default: EmptyView()
            }
        }
        .buttonStyle(.plain)
    }
}

@MainActor
struct BloomDownloadOverlay: View {
    let profile: String
    let playable: @MainActor (BloomBoxRPGGameLibrary.Game) -> Bool
    let openROM: @MainActor (BloomBoxRPGGameLibrary.Game) -> Void
    let shouldOfferRetroArch: @MainActor () -> Bool
    @ObservedObject private var center = BloomDownloadCenter.shared
    @Environment(\.bbMiniImport) private var importer
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("BloomBox.ROMs.HideRetroArchSuggestion") private var hideRetroArchSuggestion = false
    @State private var offerRetroArch = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(BBExternalStoreConsent.key) private var consent = 0
    @State private var expanded = false
    @State private var reveal = false
    @State private var visible: UUID?

    private var jobs: [BloomDownload] { center.jobs.filter { $0.profile == profile } }
    private var notice: BloomDownload? { center.notices.first { $0.profile == profile } }

    private func title(_ job: BloomDownload) -> String {
        switch job.phase {
        case .app: return downloadText("Ya puedes instalar ", "Ready to install ") + job.name
        case .rom(_, let game):
            if let game, playable(game) {
                return downloadText("Ya puedes jugar ", "Ready to play ") + job.name
            }
            return downloadText("Archivo listo · ", "File ready · ") + job.name
        case .choose: return downloadText("Elige una app · ", "Choose an app · ") + job.name
        default: return downloadText("Descarga fallida · ", "Download failed · ") + job.name
        }
    }

    private func open(_ job: BloomDownload) {
        guard let importer, center.opening == nil else { return }
        expanded = false
        Task { await center.review(job, using: importer) }
    }

    private var panel: some View {
        GeometryReader { geometry in
            BloomDownloadSheet(jobs: jobs, opening: center.opening,
                               dismiss: { expanded = false }, review: open,
                               reveal: { reveal = true }, playable: playable,
                               openROM: { game in
                                   guard playable(game) else { return }
                                   expanded = false
                                   openROM(game)
                               }, remove: center.remove)
                .frame(height: min(610, max(0, geometry.size.height - 18)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if expanded {
                Color.black.opacity(0.32).ignoresSafeArea()
                    .onTapGesture { expanded = false }
                    .accessibilityHidden(true)
                    .transition(reduceMotion ? .identity : .opacity)
                panel.transition(reduceMotion ? .identity : .move(edge: .bottom))
            } else if !jobs.isEmpty {
                Button { expanded = true } label: {
                    Image(systemName: "arrow.down.circle.fill").font(.title2)
                        .frame(width: 52, height: 52).background(.regularMaterial, in: Circle())
                        .overlay(alignment: .topTrailing) {
                            Text(String(jobs.count)).font(.caption2.bold()).foregroundStyle(.white)
                                .padding(5).background(Color.blue, in: Circle())
                        }
                        .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
                }
                .accessibilityLabel(downloadText("Descargas", "Downloads"))
                .padding(.trailing, 16).padding(.bottom, 94)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .overlay(alignment: .top) {
            if let job = notice, visible == job.id {
                Button {
                    if case .app = job.phase { open(job) }
                    else { center.acknowledge(job); expanded = true }
                } label: {
                    Label(title(job), systemImage: "arrow.down.circle.fill")
                        .font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 18).padding(.vertical, 14)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
                        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
                }.buttonStyle(.plain).padding(.horizontal).padding(.top, 6)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.86), value: expanded)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: visible)
        .sheet(isPresented: $reveal) { BloomBoxFilesView(roms: true) }
        .confirmationDialog(downloadText("¿Con qué quieres abrir esta ROM?", "What do you want to open this ROM with?"),
                            isPresented: $offerRetroArch, titleVisibility: .visible) {
            Button(downloadText("Descargar RetroArch", "Download RetroArch")) {
                // Offer the tested upstream build; other versions are not rejected by version number.
                if let url = URL(string: "https://buildbot.libretro.com/nightly/apple/ios-arm64/2026-12-16_RetroArch.ipa") {
                    openURL(url)
                }
            }
            Button(downloadText("Usar otro emulador", "Use another emulator")) { reveal = true }
            Button(downloadText("No volver a recordar", "Don’t remind me again")) { hideRetroArchSuggestion = true }
            Button(downloadText("Ahora no", "Not now"), role: .cancel) {}
        } message: {
            Text(downloadText("La ROM ya está guardada. Puedes descargar la Nightly probada de RetroArch e importarla como app invitada, o buscar el juego en ROMs desde otro emulador.",
                              "Your ROM is saved. Download the tested RetroArch Nightly and import it as a guest app, or find the game in ROMs from another emulator."))
        }
        .onChange(of: profile) { _ in
            expanded = false
            offerRetroArch = false
        }
        .onChange(of: consent) { if !BBExternalStoreConsent.accepted($0) { center.revokeExternalConsent() } }
        .task(id: scenePhase == .active ? notice?.id : nil) {
            guard scenePhase == .active, let job = notice else { visible = nil; return }
            // Do not spend a banner's display time underneath another sheet.
            var ticks = 0
            var consideredEmulatorOffer = false
            while ticks < 24 {
                let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                    .flatMap { $0.windows }.first { $0.isKeyWindow }
                if let root = window?.rootViewController, root.presentedViewController == nil {
                    if !consideredEmulatorOffer && !offerRetroArch {
                        consideredEmulatorOffer = true
                        if !hideRetroArchSuggestion, job.profile == profile,
                           case .rom(_, .some(_)) = job.phase, shouldOfferRetroArch() {
                            offerRetroArch = true
                        }
                    }
                    visible = job.id
                    ticks += 1
                } else { visible = nil }
                do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            }
            center.acknowledge(job)
        }
    }
}
