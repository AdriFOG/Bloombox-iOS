import SwiftUI
import UIKit
import CoreImage

struct GameBoxMusicButtonAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

@available(iOS 16.0, *)
struct GameBoxMusicButton: View {
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            Image(systemName: "music.note").font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white).frame(width: 39, height: 39)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.15)))
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .anchorPreference(key: GameBoxMusicButtonAnchor.self, value: .bounds) { $0 }
        .accessibilityIdentifier("gamebox.music.open")
        .accessibilityLabel(BloomBoxL10n.pick("Música", "Music", useEnglish: BloomBoxL10n.isEnglish))
        .accessibilityHint(BloomBoxL10n.isEnglish ? "Controller Y" : "Y en el mando")
    }
}

@available(iOS 16.0, *)
struct GameBoxMusicCard: View {
    let folders: [GameBoxMusicSource: String]
    let controllerInput: Int
    let controllerConnected: Bool
    var groupRoot: () -> URL? = {
        guard let id = LCSharedUtils.appGroupID(), id != "Unknown", !id.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
    let close: () -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var bridge: GameBoxMusicBridge?
    @State private var enabled = false
    @State private var song: BloomBoxMediaBridgeSnapshot?
    @State private var cover: UIImage?
    @State private var albumTint = Color.purple
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var command: GameBoxMusicCommand?
    @State private var volumeRequest: GameBoxMusicVolumeRequest?
    @GestureState private var touchedVolume: Double? = nil
    @State private var controllerVolume: Double?
    @State private var now = Date()
    @State private var sources: [GameBoxMusicSource] = []
    @State private var companion = GameBoxCompanionLink()
    @State private var issue: String?
    @State private var focus: Action?
    @State private var ready = false
    @State private var editingLists = false
    @State private var listSource = GameBoxMusicSource.youtube
    @State private var savedList: URL?
    private var listKey: String { "GameBoxMusicPlaylist." + listSource.rawValue }
    private func loadList() {
        savedList = LiveContainerPreferencesAdapter.defaults.string(forKey: listKey).flatMap(listSource.playlistURL)
    }

    private enum Action: Hashable { case close, bridge, transport, next, companion, volume, lists, paste, openList, source(GameBoxMusicSource) }
    private func t(_ es: String, _ en: String) -> String { BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish) }
    private var playback: GameBoxMusicPlayback { song?.playback(at: now) ?? .absent }
    private var result: GameBoxMusicCommand.Status? { command?.status(song, at: now) }
    private var volumeLevel: Double? { song?.controllableVolume(at: now) }
    private var volumeStatus: GameBoxMusicCommand.Status? { volumeRequest?.status(song, at: now) }
    private var availableActions: [Action] {
        if editingLists {
            return GameBoxMusicSource.allCases.map(Action.source) + [.paste] + (savedList == nil ? [] : [.openList]) + [.lists, .close]
        }
        var items: [Action] = []
        if let song, let action = song.action(at: now), song.allows(action, after: command, at: now) {
            items.append(.transport)
        }
        if song?.allows("next", after: command, at: now) == true { items.append(.next) }
        if volumeLevel != nil && volumeStatus != .pending { items.append(.volume) }
        if playback.offersCompanion { items.append(.companion) }
        items += sources.map(Action.source)
        if bridge != nil { items.append(.bridge) }
        return items + [.lists, .close]
    }
    private var selected: Action { focus.flatMap { availableActions.contains($0) ? $0 : nil } ?? availableActions[0] }

    private func resolveSources() {
        sources = GameBoxMusicSource.allCases.filter { source in
            folders[source] != nil && UIApplication.shared.canOpenURL(GameBoxCompanionLink.home)
        }
    }
    private func refresh() {
        now = Date()
        enabled = bridge?.enabled == true
        let latest = bridge?.snapshot
        if song?.artwork != latest?.artwork {
            let image = latest?.artwork.flatMap { UIImage(data: $0) }
            cover = image
            albumTint = GameBoxAlbumTint.color(image)
        }
        if song != latest { song = latest }
        command = bridge?.command
        volumeRequest = bridge?.volumeRequest
        if volumeLevel == nil { controllerVolume = nil }
    }

    private func submitVolume(_ level: Double) {
        issue = nil
        do { try bridge?.setVolume(to: level, at: Date()) }
        catch { issue = t("No se pudo enviar el cambio de volumen.", "Couldn’t send volume change.") }
        refresh()
    }
    private func activate(_ action: Action) {
        issue = nil
        switch action {
        case .close: close()
        case .bridge:
            do { try bridge?.setEnabled(!enabled) } catch { issue = t("No se pudo cambiar el puente.", "Couldn’t change the bridge setting.") }
            refresh()
        case .transport, .next:
            let verb = action == .next ? "next" : song?.action(at: now)
            do {
                guard let song, let verb, try bridge?.submit(verb, displayed: song, at: Date()) == true else {
                    issue = t("Control no disponible", "Control unavailable")
                    refresh()
                    return
                }
            } catch { issue = t("No se pudo enviar el comando.", "Couldn’t send the command.") }
            refresh()
        case .volume:
            if let draft = controllerVolume {
                controllerVolume = nil
                submitVolume(draft)
            } else {
                controllerVolume = volumeLevel
            }
        case .companion:
            let url = companion.destination
            openURL(url) { success in
                companion.completed(url, success: success)
                if !success { issue = t("No se pudo abrir el enlace.", "Couldn’t open the link.") }
            }
        case .lists:
            editingLists.toggle()
            loadList()
            focus = editingLists ? .source(listSource) : .lists
        case .paste:
            guard let text = UIPasteboard.general.string, let link = listSource.playlistURL(text) else {
                issue = t("Copia un enlace de lista de esta fuente.", "Copy a playlist link from this source.")
                return
            }
            LiveContainerPreferencesAdapter.defaults.set(link.absoluteString, forKey: listKey)
            loadList()
            focus = .openList
        case .openList:
            guard let savedList else { return }
            let guest = folders[listSource].flatMap { listSource.guestURL(folder: $0, link: savedList) }
            let link = UIApplication.shared.canOpenURL(GameBoxCompanionLink.home) ? guest ?? savedList : savedList
            openURL(link) { ok in if !ok { issue = t("No se pudo abrir la lista.", "Couldn’t open the playlist.") } }
        case .source(let source):
            if editingLists {
                listSource = source
                loadList()
                return
            }
            guard let folder = folders[source], let url = source.guestURL(folder: folder) else { return }
            openURL(url) { success in
                if !success { issue = t("No se pudo abrir la fuente.", "Couldn’t open the source.") }
            }
        }
    }
    private func navigate(_ input: Int) {
        let items = availableActions
        let index = items.firstIndex(of: selected) ?? 0
        let key = input % 10
        if selected == .volume, let draft = controllerVolume, (0...3).contains(key) {
            let delta = key == 0 || key == 2 ? -0.05 : 0.05
            controllerVolume = min(1, max(0, draft + delta))
            return
        }
        switch key {
        case 0, 2: focus = items[(index + items.count - 1) % items.count]
        case 1, 3: focus = items[(index + 1) % items.count]
        case 4: activate(selected)
        default: break
        }
    }
    private var status: String {
        if !ready { return t("Conectando…", "Connecting…") }
        if bridge == nil { return t("Grupo compartido no disponible", "Shared group unavailable") }
        if !enabled { return t("Puente desactivado", "Bridge off") }
        switch playback {
        case .absent: return t("Sin sesión", "No session")
        case .stale: return t("Última canción · conexión caducada", "Last song · connection expired")
        case .unknown: return t("Estado desconocido", "Playback state unknown")
        case .playing, .paused:
            let source = song.flatMap { GameBoxMusicSource(rawValue: $0.source) }?.name ?? "MediaBloom"
            return source + " · " + (playback == .paused ? t("En pausa", "Paused") : t("En reproducción", "Playing"))
        }
    }
    private var commandText: String? {
        let recent = command.map { now.timeIntervalSince($0.issuedAt) < 24 } ?? false
        switch recent ? result : nil {
        case .pending: return t("Esperando al reproductor…", "Waiting for the player…")
        case .expired: return t("Comando caducado", "Command expired")
        case .unsupported: return t("Control no disponible", "Control unavailable")
        case .confirmed: return t("Confirmado por el reproductor", "Confirmed by player")
        case nil: return nil
        }
    }
    private func button<Label: View>(_ action: Action, name: String, @ViewBuilder label: () -> Label) -> some View {
        Button { activate(action) } label: {
            label().frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!availableActions.contains(action))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(controllerConnected && selected == action ? Color.accentColor : .clear, lineWidth: 2))
        .accessibilityLabel(name)
        .id(action)
    }
    private var decorativeBars: some View {
        let animate = playback == .playing && !reduceMotion && scenePhase == .active
        return TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !animate)) { tick in
            Canvas { context, size in
                let count = 18
                let step = size.width / CGFloat(count)
                let time = animate ? tick.date.timeIntervalSinceReferenceDate : 0
                for index in 0..<count {
                    let i = Double(index)
                    let rest = 0.15 + 0.17 * (sin(i * 0.73) + 1) * 0.5
                    let motion = animate ? 0.58 * (sin(time * (2 + i.truncatingRemainder(dividingBy: 4) * 0.18) + i * 0.85) + 1) * 0.5 : 0
                    let height = size.height * CGFloat(rest + motion)
                    let rect = CGRect(x: CGFloat(index) * step, y: size.height - height,
                                      width: max(1, step - 3), height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(albumTint.opacity(0.64)))
                }
            }
        }
        .opacity(animate ? 0.82 : 0.28)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: animate)
        .allowsHitTesting(false)
    }

    private func timeLabel(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < 31_536_000 else { return "–:––" }
        let value = Int(seconds)
        return String(format: "%d:%02d", value / 60, value % 60)
    }

    private var track: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(song?.title ?? t("Música", "Music")).font(.title3.bold()).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            if let artist = song?.artist, !artist.isEmpty { Text(artist).font(.subheadline).lineLimit(typeSize.isAccessibilitySize ? nil : 1) }
            Text(status).font(.caption).foregroundStyle(.secondary)
            if let duration = song?.duration, duration.isFinite, duration > 0, let position = song?.reportedPosition(at: now) {
                ProgressView(value: min(position, duration), total: duration).tint(albumTint)
                    .accessibilityLabel(t("Progreso", "Progress"))
                HStack { Text(timeLabel(position)); Spacer(); Text(timeLabel(duration)) }
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
    }

    private var playerTools: some View {
        HStack(spacing: 2) {
            button(.lists, name: t("Listas guardadas", "Saved playlists")) { Image(systemName: "music.note.list") }
            if bridge != nil {
                button(.bridge, name: enabled ? t("Desactivar puente", "Disable bridge") : t("Activar puente", "Enable bridge")) {
                    Image(systemName: enabled ? "link.circle.fill" : "link.circle")
                }
            }
            button(.close, name: t("Cerrar música", "Close music")) { Image(systemName: "xmark") }
        }.frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder private var mainTransport: some View {
        if availableActions.contains(.transport) {
            let name = playback == .playing ? t("Pausar", "Pause") : t("Reanudar", "Resume")
            button(.transport, name: name) {
                Image(systemName: playback == .playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 21, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(albumTint.opacity(0.30), in: Circle())
            }
        }
    }

    private func volumeAt(_ x: CGFloat, width: CGFloat) -> Double {
        let fraction = min(1, max(0, (x - 8) / max(1, width - 16)))
        return (Double(fraction) * 100).rounded() / 100
    }

    private func volumeTrack(_ displayed: Double) -> some View {
        GeometryReader { proxy in
            let span = max(0, proxy.size.width - 16)
            let fill = span * CGFloat(displayed)
            ZStack(alignment: .leading) {
                Capsule().fill(.secondary.opacity(0.25)).frame(width: span, height: 5).padding(.leading, 8)
                Capsule().fill(albumTint).frame(width: fill, height: 5).padding(.leading, 8)
                Circle().fill(Color.primary).frame(width: 16, height: 16).offset(x: fill)
            }
            .frame(maxHeight: .infinity)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($touchedVolume) { value, draft, _ in
                    if volumeStatus != .pending { draft = volumeAt(value.location.x, width: proxy.size.width) }
                }
                .onEnded { value in
                    guard volumeStatus != .pending else { return }
                    controllerVolume = nil
                    submitVolume(volumeAt(value.location.x, width: proxy.size.width))
                })
        }
        .frame(minWidth: 48, idealWidth: 140, maxWidth: .infinity, minHeight: 44)
    }

    @ViewBuilder private var volumeControls: some View {
        if let level = volumeLevel {
            let displayed = touchedVolume ?? controllerVolume ?? (volumeStatus == .pending ? volumeRequest?.level : nil) ?? level
            let name = t("Volumen de música", "Music volume")
            let percent = "\(Int((displayed * 100).rounded()))%"
            HStack(spacing: 6) {
                Image(systemName: "speaker.wave.2").accessibilityHidden(true)
                volumeTrack(displayed)
                Text(percent).font(.caption.monospacedDigit()).accessibilityHidden(true)
            }
            .padding(.horizontal, 4)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                controllerConnected && selected == .volume ? Color.accentColor : .clear, lineWidth: 2))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(percent)
            .accessibilityIdentifier("gamebox.music.volume")
            .accessibilityAdjustableAction { direction in
                guard volumeStatus != .pending else { return }
                switch direction {
                case .increment: submitVolume(min(1, level + 0.05))
                case .decrement: submitVolume(max(0, level - 0.05))
                @unknown default: break
                }
            }
            if controllerConnected && selected == .volume {
                Text(controllerVolume == nil ? t("A para ajustar volumen", "A to adjust volume") :
                    t("Mueve el mando y pulsa A para aplicar", "Move the controller and press A to apply"))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        if let volumeRequest, now.timeIntervalSince(volumeRequest.issuedAt) < 16 {
            if volumeStatus == .pending {
                Text(t("Aplicando volumen…", "Applying volume…")).font(.caption2).foregroundStyle(.secondary)
            } else if volumeStatus == .expired {
                Text(t("MediaBloom no confirmó el volumen", "MediaBloom didn’t confirm the volume"))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func playbackContents(landscape: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            playerTools
            if song != nil {
                // The decorative meter is independent of audio sampling.
                decorativeBars.frame(width: 92, height: 16)
            }
            track
            HStack(spacing: 8) {
                if volumeLevel != nil || volumeStatus == .pending || volumeStatus == .expired {
                    VStack(alignment: .leading, spacing: 2) { volumeControls }
                }
                if availableActions.contains(.transport) {
                    if volumeLevel == nil { Spacer(minLength: 0) }
                    mainTransport
                }
                if availableActions.contains(.next) {
                    button(.next, name: t("Siguiente", "Next")) {
                        Image(systemName: "forward.end.fill").font(.title3)
                    }
                }
            }
            if let song, song.isFresh(at: now), result != .pending {
                if !availableActions.contains(.transport) && !availableActions.contains(.next) {
                    Text(t("Solo metadatos · controles no disponibles", "Metadata only · controls unavailable"))
                        .font(.caption).foregroundStyle(.secondary)
                    if song.pauseDiagnostic == .audioDisabled {
                        Text(t("Activa BloomAudio en MediaBloom.", "Enable BloomAudio in MediaBloom."))
                            .font(.caption)
                    }
                } else if !availableActions.contains(.next) {
                    Text(t("Siguiente no disponible", "Next unavailable")).font(.caption2).foregroundStyle(.secondary)
                } else if !availableActions.contains(.transport) {
                    Text(t("Pausa no disponible", "Pause unavailable")).font(.caption2).foregroundStyle(.secondary)
                }
            }
            if let message = issue ?? commandText {
                Text(message).font(.caption2).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
            if playback.offersCompanion {
                let title = companion.openFailed ? t("Descargar MediaBloom", "Download MediaBloom") : t("Abrir MediaBloom", "Open MediaBloom")
                button(.companion, name: title) { Label(title, systemImage: companion.openFailed ? "arrow.down.circle" : "arrow.up.forward.app").font(.callout.bold()) }
                    .frame(maxWidth: .infinity)
            }
            if !sources.isEmpty {
                HStack(spacing: 4) {
                    ForEach(sources, id: \.self) { source in
                        button(.source(source), name: t("Abrir ", "Open ") + source.name) {
                            VStack(spacing: 2) {
                                Image(systemName: source == .youtube ? "play.circle.fill" : source == .spotify ? "waveform.circle.fill" : "music.note")
                                    .font(.system(size: 19, weight: .semibold))
                                    .foregroundStyle(source == .youtube ? Color.red : source == .spotify ? Color.green : Color.pink)
                                Text(source.name).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 11))
                        }.accessibilityHint(t("Abrir en el contenedor", "Open in container"))
                    }
                }
            }
        }
        .padding(12)
    }

    private var panelBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 24)
        return shape.fill(.regularMaterial)
            .overlay {
                GeometryReader { geometry in
                    ZStack {
                        Color.black.opacity(0.62)
                        if let cover, !editingLists {
                            Image(uiImage: cover)
                                .resizable()
                                .scaledToFill()
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .clipped()
                                .opacity(0.85)
                        }
                        LinearGradient(colors: [.black.opacity(0.44), .black.opacity(0.28), .black.opacity(0.86)],
                                       startPoint: .top, endPoint: .bottom)
                        RadialGradient(colors: [albumTint.opacity(0.22), .clear], center: .topLeading,
                                       startRadius: 0, endRadius: 180)
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
                .clipShape(shape)
                .allowsHitTesting(false)
            }
            .overlay(shape.strokeBorder(albumTint.opacity(0.60), lineWidth: 1))
            .shadow(color: albumTint.opacity(cover == nil ? 0.12 : 0.40), radius: 20, x: 0, y: 3)
            .shadow(color: .black.opacity(0.30), radius: 8, x: 0, y: 5)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.30), value: albumTint)
    }

    @ViewBuilder private func contents(landscape: Bool) -> some View {
        if editingLists {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    button(.lists, name: t("Volver", "Back")) { Image(systemName: "chevron.left") }
                    Text(t("Listas guardadas", "Saved playlists")).font(.headline)
                    Spacer()
                    button(.close, name: t("Cerrar música", "Close music")) { Image(systemName: "xmark") }
                }
                HStack {
                    ForEach(GameBoxMusicSource.allCases, id: \.self) { source in
                        button(.source(source), name: source.name) { Text(source.name).font(.caption) }
                            .accessibilityAddTraits(listSource == source ? .isSelected : [])
                            .foregroundStyle(listSource == source ? Color.accentColor : .primary)
                    }
                }
                Text(issue ?? (savedList?.absoluteString ?? t("Copia el enlace compartido de la lista.", "Copy the shared playlist link.")))
                    .lineLimit(2).font(.caption).foregroundStyle(.secondary)
                HStack {
                    let paste = t("Pegar enlace", "Paste link")
                    button(.paste, name: paste) { Label(paste, systemImage: "doc.on.clipboard").font(.caption) }
                    if savedList != nil {
                        let open = t("Abrir lista", "Open playlist")
                        button(.openList, name: open) { Label(open, systemImage: "arrow.up.forward").font(.caption.bold()) }
                    }
                }
                if savedList != nil {
                    Text(t("Elige el orden aleatorio en la fuente.", "Choose shuffle in the music service.")).font(.caption2)
                }
            }.padding(10)
        } else { playbackContents(landscape: landscape) }
    }

    var body: some View {
        GeometryReader { proxy in
            let landscape = proxy.size.width > proxy.size.height
            ZStack(alignment: .topTrailing) {
                Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture(perform: close).accessibilityHidden(true)
                ViewThatFits(in: .vertical) {
                    contents(landscape: landscape).fixedSize(horizontal: false, vertical: true)
                    ScrollViewReader { reader in
                        ScrollView { contents(landscape: landscape) }
                            .onChange(of: focus) { target in if let target { reader.scrollTo(target) } }
                    }
                }
                .frame(width: max(1, min(proxy.size.width - 20, landscape ? min(340, proxy.size.width * 0.43) : 340)))
                .background { panelBackground }
                .environment(\.colorScheme, .dark)
                .padding(10)
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { close() }
            }
        }
        .onChange(of: controllerInput, perform: navigate)
        .onChange(of: folders) { _ in resolveSources() }
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            bridge = groupRoot().map(GameBoxMusicBridge.init(root:))
            resolveSources()
            ready = true
            while !Task.isCancelled {
                refresh()
                do { try await Task.sleep(nanoseconds: 500_000_000) } catch { return }
            }
        }
    }
}

private enum GameBoxAlbumTint {
    private static let context = CIContext()

    static func color(_ image: UIImage?) -> Color {
        guard let image = image?.cgImage,
              let filter = CIFilter(name: "CIAreaAverage") else { return .purple }
        let input = CIImage(cgImage: image)
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgRect: input.extent), forKey: kCIInputExtentKey)
        guard let output = filter.outputImage else { return .purple }
        let space = CGColorSpace(name: CGColorSpace.sRGB)
        var rgba = [UInt8](repeating: 0, count: 4)
        rgba.withUnsafeMutableBytes { bytes in
            guard let address = bytes.baseAddress else { return }
            context.render(output, toBitmap: address, rowBytes: 4,
                bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: space)
        }
        let raw = UIColor(red: CGFloat(rgba[0]) / 255, green: CGFloat(rgba[1]) / 255,
                          blue: CGFloat(rgba[2]) / 255, alpha: 1)
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        guard raw.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil),
              saturation > 0.12, brightness > 0.05 else { return .purple }
        return Color(hue: Double(hue), saturation: Double(min(0.74, max(0.40, saturation))),
                     brightness: Double(min(0.99, max(0.80, brightness))))
    }
}
