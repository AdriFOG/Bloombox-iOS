import SwiftUI

private func downloadText(_ es: String, _ en: String) -> String {
    BloomBoxL10n.isEnglish ? en : es
}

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
    @ObservedObject private var center = BloomDownloadCenter.shared
    @Environment(\.bbMiniImport) private var importer
    @Environment(\.scenePhase) private var scenePhase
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
        VStack(spacing: 12) {
            HStack {
                Text("BloomDownload").font(.headline)
                Spacer()
                Button { expanded = false } label: { Image(systemName: "chevron.down").padding(8) }
                    .accessibilityLabel(downloadText("Cerrar", "Close"))
            }
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(jobs) { job in
                        Divider()
                        BloomDownloadRow(job: job, open: { open(job) }, reveal: { reveal = true },
                                         remove: { center.remove(job) })
                        .disabled(center.opening == job.id)
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: 380, maxHeight: 420)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: 18, y: 6)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if !jobs.isEmpty {
                if expanded {
                    Color.black.opacity(0.16).ignoresSafeArea().onTapGesture { expanded = false }
                    panel.padding(14)
                } else {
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .overlay(alignment: .top) {
            if let job = notice, visible == job.id {
                Button {
                    if case .app = job.phase { open(job) }
                    else { center.acknowledge(job); expanded = true }
                } label: {
                    Label(title(job), systemImage: "arrow.down.circle.fill")
                        .font(.subheadline.bold()).lineLimit(3).padding(.horizontal, 18).padding(.vertical, 14)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
                        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
                }.buttonStyle(.plain).padding(.horizontal).padding(.top, 6)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: expanded)
        .animation(.easeInOut(duration: 0.22), value: visible)
        .sheet(isPresented: $reveal) { BloomBoxFilesView(roms: true) }
        .onChange(of: jobs.isEmpty) { if $0 { expanded = false } }
        .onChange(of: profile) { _ in expanded = false }
        .onChange(of: consent) { if !BBExternalStoreConsent.accepted($0) { center.revokeExternalConsent() } }
        .task(id: scenePhase == .active ? notice?.id : nil) {
            guard scenePhase == .active, let job = notice else { visible = nil; return }
            // Do not spend a banner's display time underneath another sheet.
            var ticks = 0
            while ticks < 24 {
                let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                    .flatMap { $0.windows }.first { $0.isKeyWindow }
                if let root = window?.rootViewController, root.presentedViewController == nil {
                    visible = job.id
                    ticks += 1
                } else { visible = nil }
                do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            }
            center.acknowledge(job)
        }
    }
}
