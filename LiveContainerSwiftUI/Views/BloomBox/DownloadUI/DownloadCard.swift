import SwiftUI

enum DownloadCardStage: Equatable {
    case idle, receiving, paused, completed, failed
    var color: Color {
        switch self {
        case .completed: return .bbSuccess
        case .failed: return .bbDownloadWarning
        default: return .bbAccent
        }
    }
    var symbol: String {
        switch self {
        case .idle: return "clock"
        case .receiving: return "arrow.down"
        case .paused: return "pause.fill"
        case .completed: return "checkmark"
        case .failed: return "exclamationmark"
        }
    }
}

@MainActor
struct DownloadCard: View {
    let name: String
    let artwork: BloomDownloadArtwork?
    let status: String
    let stage: DownloadCardStage
    var fraction: Double? = nil
    var showsProgress = false
    var transfer: String? = nil
    var pauseOrResume: (() -> Void)? = nil
    var cancel: (() -> Void)? = nil
    var remove: (() -> Void)? = nil
    var reveal: (() -> Void)? = nil
    var open: (() -> Void)? = nil
    var openLabel = downloadText("Abrir", "Open")
    var choices: [String] = []
    var choose: ((Int) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var checkPop = false
    @State private var completionPop: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 11) {
                DownloadStoreIconView(name: name, artwork: artwork)
                    .overlay(alignment: .bottomTrailing) { badge.offset(x: 5, y: 5) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: name).font(.body.weight(.semibold))
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(status).font(.footnote)
                        .foregroundStyle(stage == .completed || stage == .failed ? stage.color : Color.bbTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
                if !typeSize.isAccessibilitySize { tools }
            }
            if typeSize.isAccessibilitySize { tools }
            if showsProgress {
                DownloadProgressBarShine(fraction: fraction, color: stage.color, moving: stage == .receiving)
                if transfer != nil || fraction != nil {
                    HStack(alignment: .firstTextBaseline) {
                        if let transfer { Text(transfer).foregroundStyle(Color.bbTextMuted) }
                        Spacer(minLength: 4)
                        if let fraction {
                            Text(fraction, format: .percent.precision(.fractionLength(0)))
                                .fontWeight(.bold)
                                .accessibilityHidden(true)
                        }
                    }
                    .font(.footnote.monospacedDigit())
                }
            }
            if let choose {
                ForEach(choices.indices, id: \.self) { index in
                    action(choices[index], icon: "doc", primary: false) { choose(index) }
                }
            }
            if reveal != nil || open != nil {
                if typeSize.isAccessibilitySize { VStack(spacing: 8) { bottomActions } }
                else { HStack(spacing: 8) { bottomActions } }
            }
        }
        .padding(16)
        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .foregroundStyle(.white)
        .onChange(of: stage) { state in
            completionPop?.cancel()
            checkPop = state == .completed && !reduceMotion && scene == .active
            guard checkPop else { return }
            completionPop = Task { @MainActor in
                do { try await Task.sleep(nanoseconds: 25_000_000) } catch { return }
                withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.52)) {
                    checkPop = false
                }
            }
        }
        .onChange(of: reduceMotion) { enabled in
            if enabled { completionPop?.cancel(); checkPop = false }
        }
        .onDisappear { completionPop?.cancel(); checkPop = false }
    }

    private var badge: some View {
        Group {
            if stage == .receiving && !reduceMotion && scene == .active {
                TimelineView(.animation(minimumInterval: 1.0 / 20)) { frame in
                    let t = frame.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.3)
                    let y = sin(t * 2 * .pi / 1.3)
                    badgeGlyph.offset(y: CGFloat(y))
                }
            } else {
                badgeGlyph
            }
        }
        .frame(width: 24, height: 24)
        .background(stage.color, in: Circle())
        .overlay { Circle().strokeBorder(Color.bbDownloadGlass, lineWidth: 2) }
        .scaleEffect(stage == .completed && checkPop ? 0.55 : 1)
        .accessibilityHidden(true)
    }

    private var badgeGlyph: some View {
        Image(systemName: stage.symbol).font(.system(size: 10, weight: .heavy)).foregroundStyle(Color.bbOnAccent)
    }

    private var tools: some View {
        HStack(spacing: 3) {
            if let pauseOrResume {
                iconButton(stage == .paused ? "play.fill" : "pause.fill",
                           label: stage == .paused ? downloadText("Reanudar", "Resume")
                                                    : downloadText("Pausar", "Pause"), action: pauseOrResume)
            }
            if let cancel { iconButton("xmark", label: downloadText("Cancelar descarga", "Cancel download"), action: cancel) }
            if let remove { iconButton("minus", label: downloadText("Quitar de la lista", "Remove from list"), action: remove) }
        }
    }

    @ViewBuilder private var bottomActions: some View {
        if let reveal { action(downloadText("Ver carpeta ROMs", "Open ROMs folder"), icon: "folder.fill", primary: true, run: reveal) }
        if let open { action(openLabel, icon: reveal == nil ? "arrow.up.right" : nil, primary: reveal == nil, run: open) }
    }

    private func iconButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.footnote.bold())
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.09), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func action(_ title: String, icon: String?, primary: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).accessibilityHidden(true) }
                Text(title).fixedSize(horizontal: false, vertical: true)
            }
            .font(.footnote.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 9).padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(primary ? Color.bbOnAccent : .white)
            .background(primary ? Color.bbAccent : .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

@MainActor
struct LiveBloomDownloadCard: View {
    @ObservedObject var job: BloomDownload
    var review: () -> Void
    var reveal: () -> Void
    var openROM: (BloomBoxRPGGameLibrary.Game) -> Void
    var canPlayROM: (BloomBoxRPGGameLibrary.Game) -> Bool
    var remove: () -> Void

    @State private var sampleTime: TimeInterval?
    @State private var sampleBytes = 0
    @State private var speed: Int64?

    private var summary: (status: String, stage: DownloadCardStage) {
        switch job.phase {
        case .queued: return (downloadText("En espera", "Queued"), .idle)
        case .connecting: return (downloadText("Conectando…", "Connecting…"), .idle)
        case .retrying: return (downloadText("Reintentando…", "Retrying…"), .idle)
        case .receiving: return (downloadText("Descargando…", "Downloading…"), .receiving)
        case .checking: return (downloadText("Verificando…", "Checking…"), .idle)
        case .importing: return (downloadText("Preparando ROM…", "Preparing ROM…"), .idle)
        case .choose: return (downloadText("Elige una app para revisar", "Choose an app to review"), .idle)
        case .app: return (downloadText("Completada · Lista para instalar", "Completed · Ready to install"), .completed)
        case .rom: return (downloadText("Completada", "Completed"), .completed)
        case .failed(let reason): return (downloadText("Falló · ", "Failed · ") + reason, .failed)
        case .cancelled: return (downloadText("Cancelada", "Cancelled"), .idle)
        }
    }

    private var transfer: String? {
        guard job.bytes > 0 else { return nil }
        func bytes(_ count: Int64) -> String { ByteCountFormatter.string(fromByteCount: count, countStyle: .file) }
        var text = bytes(Int64(job.bytes))
        if let total = job.total, total > 0 { text += " / " + bytes(Int64(total)) }
        if summary.stage == .receiving, let speed { text += " · " + bytes(speed) + "/s" }
        return text
    }

    private var choices: [String] {
        if case .choose(let names, _) = job.phase { return names }
        return []
    }

    private var romFolder: (() -> Void)? {
        if case .rom = job.phase { return reveal }
        return nil
    }

    private var open: (() -> Void)? {
        switch job.phase {
        case .app: return review
        case .rom(_, let game):
            guard let game, canPlayROM(game) else { return nil }
            return { openROM(game) }
        default: return nil
        }
    }

    var body: some View {
        let current = summary
        DownloadCard(name: job.name, artwork: job.artwork, status: current.status, stage: current.stage,
                     fraction: current.stage == .completed ? 1 : (current.stage == .receiving ? job.fraction : nil),
                     showsProgress: job.phase.active || current.stage == .completed, transfer: transfer,
                     cancel: job.phase.active ? { BloomDownloadCenter.shared.cancel(job) } : nil,
                     remove: job.phase.active ? nil : remove, reveal: romFolder, open: open,
                     openLabel: romFolder == nil ? downloadText("Revisar instalación", "Review installation") : downloadText("Abrir", "Open"),
                     choices: choices, choose: choices.isEmpty ? nil : { BloomDownloadCenter.shared.choose(job, index: $0) })
            .onAppear { resetSample() }
            .onChange(of: job.bytes) { received in
                let now = ProcessInfo.processInfo.systemUptime
                if let previous = sampleTime, received >= sampleBytes {
                    let elapsed = now - previous
                    guard elapsed >= 0.5 else { return }
                    let rate = Double(received - sampleBytes) / elapsed
                    speed = rate > 0 && rate < Double(Int64.max) ? Int64(rate) : nil
                    sampleTime = now
                    sampleBytes = received
                } else { resetSample() }
            }
            .onChange(of: current.stage) { if $0 != .receiving { resetSample() } }
    }

    private func resetSample() {
        sampleTime = ProcessInfo.processInfo.systemUptime
        sampleBytes = job.bytes
        speed = nil
    }
}
