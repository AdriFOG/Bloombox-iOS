import SwiftUI
import UIKit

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
        .accessibilityLabel(BloomBoxL10n.isEnglish ? "Music" : "Música")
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

    private enum Action: Hashable { case close, bridge, transport, companion, volume, lists, paste, openList, source(GameBoxMusicSource) }
    private func t(_ es: String, _ en: String) -> String { BloomBoxL10n.isEnglish ? en : es }
    private var playback: GameBoxMusicPlayback { song?.playback(at: now) ?? .absent }
    private var result: GameBoxMusicCommand.Status? { command?.status(song, at: now) }
    private var volumeLevel: Double? { song?.controllableVolume(at: now) }
    private var volumeStatus: GameBoxMusicCommand.Status? { volumeRequest?.status(song, at: now) }
    private var availableActions: [Action] {
        if editingLists {
            return GameBoxMusicSource.allCases.map(Action.source) + [.paste] + (savedList == nil ? [] : [.openList]) + [.lists, .close]
        }
        var items: [Action] = []
        if song?.action(at: now) != nil && result != .pending { items.append(.transport) }
        if volumeLevel != nil && volumeStatus != .pending { items.append(.volume) }
        if playback.offersCompanion { items.append(.companion) }
        items += sources.map(Action.source)
        if bridge != nil { items.append(.bridge) }
        return items + [.lists, .close]
    }
    private var selected: Action { focus.flatMap { availableActions.contains($0) ? $0 : nil } ?? availableActions[0] }

    private func resolveSources() {
        sources = GameBoxMusicSource.allCases.filter { source in
            (folders[source] != nil && UIApplication.shared.canOpenURL(GameBoxCompanionLink.home)) ||
                UIApplication.shared.canOpenURL(source.launchURL)
        }
    }
    private func refresh() {
        now = Date()
        enabled = bridge?.enabled == true
        let latest = bridge?.snapshot
        if song?.artwork != latest?.artwork { cover = latest?.artwork.flatMap { UIImage(data: $0) } }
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
        case .transport:
            guard let ticket = song?.ticket, let verb = song?.action(at: Date()) else { return }
            do { try bridge?.send(verb, ticket: ticket, at: Date()) } catch { issue = t("No se pudo enviar el comando.", "Couldn’t send the command.") }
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
            let guest = folders[source].flatMap { source.guestURL(folder: $0) }
            let url = UIApplication.shared.canOpenURL(GameBoxCompanionLink.home) ? guest ?? source.launchURL : source.launchURL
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
        case .unsupported: return t("Pausa no compatible", "Pause unsupported")
        case .confirmed: return t("Confirmado por el reproductor", "Confirmed by player")
        case nil:
            if !playback.offersCompanion && song?.action(at: now) == nil { return pauseExplanation }
            return nil
        }
    }
    private var pauseExplanation: String {
        switch song?.pauseDiagnostic {
        case .audioDisabled: return t("Pausa: activa BloomAudio y vuelve a abrir YouTube Music.", "Pause: enable BloomAudio and reopen YouTube Music.")
        case .noAVPlayer: return t("Pausa: no se detectó un reproductor compatible.", "Pause: no compatible player was detected.")
        case .rendererOnly: return t("Este reproductor solo expone el volumen.", "This audio renderer exposes volume only.")
        case .metadataMismatch: return t("La canción del reproductor es distinta.", "The player reports a different track.")
        case .playerNotReady: return t("Pausa: el reproductor aún no está listo.", "Pause: the player is not ready yet.")
        case .timelineMismatch: return t("Pausa: el reproductor no coincide con la canción.", "Pause: the player does not match the track.")
        case .ambiguous: return t("Pausa: hay más de un reproductor posible.", "Pause: more than one player matches.")
        case .playerWaiting: return t("Pausa: esperando al reproductor.", "Pause: waiting for the player.")
        default: return t("Pausa no compatible", "Pause unsupported")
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
    private var artwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(.thinMaterial)
            if let cover { Image(uiImage: cover).resizable().scaledToFill() }
            else { Image(systemName: "music.note").font(.title3) }
        }
        .frame(width: 54, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
    }
    private var track: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(song?.title ?? t("Música", "Music")).font(.headline).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            if let artist = song?.artist, !artist.isEmpty { Text(artist).font(.subheadline).lineLimit(typeSize.isAccessibilitySize ? nil : 1) }
            Text(status).font(.caption).foregroundStyle(.secondary)
            if let duration = song?.duration, duration.isFinite, duration > 0, let position = song?.reportedPosition(at: now) {
                ProgressView(value: position, total: duration).accessibilityLabel(t("Progreso", "Progress"))
            }
            if song != nil {
                HStack(spacing: 4) {
                    skip("backward.fill", t("Anterior", "Previous"))
                    button(.transport, name: playback == .playing ? t("Pausar", "Pause") : t("Reanudar", "Resume")) {
                        Image(systemName: playback == .playing ? "pause.fill" : "play.fill")
                    }
                    skip("forward.fill", t("Siguiente", "Next"))
                }
            }
        }
    }
    private func skip(_ symbol: String, _ name: String) -> some View {
        Image(systemName: symbol).frame(width: 44, height: 44).foregroundStyle(.tertiary)
            .accessibilityLabel(name + " · " + t("No compatible", "Unsupported"))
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
                Capsule().fill(Color.accentColor).frame(width: fill, height: 5).padding(.leading, 8)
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

    private var playbackContents: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                artwork
                track.frame(maxWidth: .infinity, alignment: .leading)
                button(.close, name: t("Cerrar música", "Close music")) { Image(systemName: "xmark") }
            }
            if let message = issue ?? commandText { Text(message).font(.caption).foregroundStyle(.secondary) }
            volumeControls
            if playback.offersCompanion {
                let title = companion.openFailed ? t("Descargar MediaBloom", "Download MediaBloom") : t("Abrir MediaBloom", "Open MediaBloom")
                button(.companion, name: title) { Label(title, systemImage: companion.openFailed ? "arrow.down.circle" : "arrow.up.forward.app").font(.callout.bold()) }
            }
            HStack(spacing: 2) {
                ForEach(sources, id: \.self) { source in
                    let name = t("Abrir ", "Open ") + source.name
                    button(.source(source), name: name) {
                        VStack(spacing: 2) {
                            Image(systemName: source == .youtube ? "play.circle.fill" : source == .spotify ? "waveform.circle.fill" : "music.note")
                            Text(source.name).font(.caption2)
                        }
                    }.accessibilityHint(t("Solo abrir la fuente", "Open source only"))
                }
                Spacer(minLength: 0)
                button(.lists, name: t("Listas guardadas", "Saved playlists")) { Image(systemName: "music.note.list") }
                let title = enabled ? t("Desactivar puente", "Disable bridge") : t("Activar puente", "Enable bridge")
                button(.bridge, name: title) {
                    if enabled { Image(systemName: "link.circle.fill") } else { Text(title).font(.caption.bold()) }
                }
            }
        }
        .padding(10)
    }
    @ViewBuilder private var contents: some View {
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
        } else { playbackContents }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topTrailing) {
                Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture(perform: close).accessibilityHidden(true)
                ViewThatFits(in: .vertical) {
                    contents.fixedSize(horizontal: false, vertical: true)
                    ScrollViewReader { reader in
                        ScrollView { contents }
                            .onChange(of: focus) { target in if let target { reader.scrollTo(target) } }
                    }
                }
                .frame(width: max(1, min(proxy.size.width - 20, proxy.size.width > proxy.size.height ? min(410, proxy.size.width * 0.49) : 390)))
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17))
                .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.secondary.opacity(0.3)))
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
