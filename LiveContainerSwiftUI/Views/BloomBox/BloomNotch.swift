import Foundation
import SwiftUI
import UIKit

enum BloomNotchAction: String, CaseIterable, Identifiable {
    case home, recent, quick, media, window, full, close

    var id: String { rawValue }
    // Use an outline to match the other notch glyphs, including the preview.
    var notchSymbol: String { self == .home ? "house" : symbol }
    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .recent: return "square.on.square"
        case .quick: return "square.3.layers.3d"
        case .media: return "speaker.wave.2"
        case .window: return "arrow.down.right.and.arrow.up.left"
        case .full: return "arrow.up.left.and.arrow.down.right"
        case .close: return "xmark"
        }
    }

    var title: String {
        let labels: (String, String)
        switch self {
        case .home: labels = ("Inicio", "Home")
        case .recent: labels = ("Apps recientes", "Recent apps")
        case .quick: labels = ("Acciones rápidas", "Quick actions")
        case .media: labels = ("Volumen de MediaBloom", "MediaBloom volume")
        case .window: labels = ("Modo ventana", "Windowed mode")
        case .full: labels = ("Pantalla completa", "Full screen")
        case .close: labels = ("Cerrar aplicación", "Close app")
        }
        return BloomBoxL10n.isEnglish ? labels.1 : labels.0
    }
}

struct BloomNotchPreferences: Codable, Equatable {
    enum Style: String, CaseIterable, Codable { case classic, notch }
    static let key = "BloomBox.GuestNavigation.v1"
    static let changed = Notification.Name("BloomBox.GuestNavigationChanged")
    static let defaultSlots: [String] = ["home", "recent", "quick"]
    private static var store: UserDefaults { LCUtils.appGroupUserDefault ?? .standard }

    var style = Style.classic
    var slots = BloomNotchPreferences.defaultSlots
    var sensitivity: Double = 22
    var haptics = true

    var actions: [BloomNotchAction] {
        var result: [BloomNotchAction] = []
        for item in Array(slots.prefix(3)) + Self.defaultSlots {
            guard let action = BloomNotchAction(rawValue: item), !result.contains(action) else { continue }
            result.append(action)
            if result.count == 3 { break }
        }
        return result
    }

    var travel: CGFloat { CGFloat(sensitivity.isFinite ? min(45, max(10, sensitivity)) : 22) }

    static func load() -> Self {
        guard let data = store.data(forKey: key), data.count <= 2_048,
              let saved = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return saved
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.store.set(data, forKey: Self.key)
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    mutating func set(_ action: BloomNotchAction, at slot: Int) {
        var updated = actions
        guard updated.indices.contains(slot) else { return }
        if let old = updated.firstIndex(of: action) { updated.swapAt(old, slot) }
        else { updated[slot] = action }
        slots = updated.map(\.rawValue)
    }
}

/// Shared by all edges. System gestures start outside the separate safe-area target.
enum BloomNotchGesture {
    static func admits(inward: CGFloat, cross: CGFloat) -> Bool {
        inward.isFinite && cross.isFinite && inward > 0 && inward > abs(cross) * 1.25
    }

    static func progress(inward: CGFloat, threshold: CGFloat) -> CGFloat {
        guard inward.isFinite, threshold.isFinite, threshold > 0 else { return 0 }
        return min(1, max(0, inward / threshold))
    }
}

private extension MinimalMotion {
    static let notchResponse: Double = 0.33
    static let notchDamping: Double = 0.78
    static let notchPress: TimeInterval = 0.09
    static let notchRelease: TimeInterval = 0.20
}

struct BloomNotchSettingsView: View {
    @State private var choices = BloomNotchPreferences.load()
    @State private var expanded = false
    @State private var landscape = false
    @GestureState private var previewTravel: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func tr(_ es: String, _ en: String) -> String { BloomBoxL10n.isEnglish ? en : es }
    private var animation: Animation? {
        reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled ? nil :
            .spring(response: MinimalMotion.notchResponse, dampingFraction: MinimalMotion.notchDamping)
    }

    var body: some View {
        Form {
            Section {
                Picker(tr("Estilo", "Style"), selection: $choices.style) {
                    Text("BloomNotch").tag(BloomNotchPreferences.Style.notch)
                    Text(tr("Clásico", "Classic")).tag(BloomNotchPreferences.Style.classic)
                }
                .pickerStyle(.segmented)
                preview
                Button { expanded = false; landscape.toggle() } label: {
                    Label(tr("Girar vista previa", "Rotate preview"), systemImage: "rotate.right")
                }
            } footer: {
                Text(tr("La vista previa no controla apps ni el volumen. Prueba el gesto dentro de la muesca.",
                        "The preview does not control apps or volume. Try the swipe on the notch."))
            }
            if choices.style == .notch {
                Section(tr("Tres botones", "Three buttons")) {
                    ForEach(0..<3) { slot in
                        Picker(tr("Botón", "Button") + " \(slot + 1)", selection: Binding(
                            get: { choices.actions[slot] }, set: { choices.set($0, at: slot) }
                        )) {
                            ForEach(BloomNotchAction.allCases) { item in
                                Label(item.title, systemImage: item.symbol).tag(item)
                            }
                        }
                    }
                }
                Section {
                    Slider(value: Binding(get: { 55 - choices.travelValue }, set: { choices.sensitivity = 55 - $0 }),
                           in: 10...45, step: 1) {
                        Text(tr("Sensibilidad del gesto", "Gesture sensitivity"))
                    }
                    Text(tr("Sensibilidad del gesto", "Gesture sensitivity"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Toggle(tr("Vibración", "Haptics"), isOn: $choices.haptics)
                }
            }
            Button(tr("Restablecer configuración", "Reset to defaults"), role: .destructive) {
                choices = BloomNotchPreferences()
                expanded = false
            }
        }
        .navigationTitle(tr("Navegación en juegos", "Game navigation"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: choices) { preferences in preferences.save() }
        .onChange(of: choices.style) { _ in expanded = false }
    }

    private var preview: some View {
        let notch = choices.style == .notch
        let p = expanded ? 1 : previewTravel
        let icons = notch ? choices.actions : [.home, .window, .recent]
        return ZStack(alignment: landscape && notch ? .leading : .top) {
            RoundedRectangle(cornerRadius: 23).fill(LinearGradient(colors: [.indigo, .purple.opacity(0.6)],
                                                                    startPoint: .topLeading, endPoint: .bottomTrailing))
            ZStack {
                Capsule().fill(.black)
                    .frame(width: landscape && notch ? 13 + 35 * p : 64 + 80 * p,
                           height: landscape && notch ? 60 + 82 * p : 12 + 36 * p)
                if expanded {
                    Group {
                        if landscape && notch { VStack(spacing: 8) { previewIcons(icons) } }
                        else { HStack(spacing: 9) { previewIcons(icons) } }
                    }
                    .foregroundStyle(.white)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .padding(9)
            .onTapGesture { withAnimation(animation) { expanded.toggle() } }
            .gesture(DragGesture(minimumDistance: 8)
                .updating($previewTravel) { value, state, _ in
                    guard notch, !expanded else { return }
                    let inward = landscape ? value.translation.width : value.translation.height
                    let cross = landscape ? value.translation.height : value.translation.width
                    if BloomNotchGesture.admits(inward: inward, cross: cross) {
                        state = animation == nil ? 0 : BloomNotchGesture.progress(inward: inward, threshold: choices.travel)
                    }
                }.onEnded { value in
                    guard notch else { return }
                    let inward = landscape ? value.translation.width : value.translation.height
                    let cross = landscape ? value.translation.height : value.translation.width
                    withAnimation(animation) {
                        expanded = BloomNotchGesture.admits(inward: inward, cross: cross) && inward >= choices.travel
                    }
                    if expanded && choices.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                })
            .accessibilityLabel(tr("Vista previa de navegación", "Navigation preview"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { withAnimation(animation) { expanded.toggle() } }
        }
        .frame(height: 165)
    }

    private func previewIcons(_ icons: [BloomNotchAction]) -> some View {
        ForEach(icons) {
            Image(systemName: choices.style == .notch ? $0.notchSymbol : $0.symbol)
                .font(.system(size: 14, weight: .semibold))
        }
    }
}

private extension BloomNotchPreferences {
    var travelValue: Double { Double(travel) }
}

private struct BloomNotchRecent: Identifiable {
    let id: String
    let name: String
    let running: Bool
    let current: Bool
    let minimized: Bool
    var status: String {
        let en = BloomBoxL10n.isEnglish
        if !running { return en ? "Closed" : "Cerrada" }
        if current { return en ? "Current" : "Actual" }
        return minimized ? (en ? "Minimized" : "Minimizada") : (en ? "Open" : "Abierta")
    }
}

/// The same live companion bridge as GameBox, checked on demand. It never uses
/// device volume or invents a value for an unavailable companion.
private enum BloomNotchMedia {
    static func bridge() -> GameBoxMusicBridge? {
        guard let id = LCSharedUtils.appGroupID(), id != "Unknown", !id.isEmpty,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) else { return nil }
        return GameBoxMusicBridge(root: root)
    }

    static var level: Double? { bridge()?.snapshot?.controllableVolume(at: Date()) }
}

private struct BloomNotchVolume: View {
    @State private var level: Double?
    @State private var draft: Double = 0
    @State private var editing = false
    @State private var pending = false
    @State private var submitted: GameBoxMusicVolumeRequest?
    @State private var error: String?
    @Environment(\.scenePhase) private var phase
    private var title: String { BloomNotchAction.media.title }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if level != nil {
                Text(title).font(.subheadline)
                Slider(value: $draft, in: 0...1, onEditingChanged: apply)
                    .disabled(pending)
                    .accessibilityLabel(title)
                    .accessibilityValue("\(Int((draft * 100).rounded())) %")
            } else {
                Label(BloomBoxL10n.isEnglish ? "MediaBloom volume unavailable" : "Volumen de MediaBloom no disponible",
                      systemImage: "speaker.slash")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if pending { Text(BloomBoxL10n.isEnglish ? "Waiting for MediaBloom…" : "Esperando a MediaBloom…").font(.caption) }
            if let error { Text(error).font(.caption) }
        }
        .task(id: phase == .active) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                refresh()
                try? await Task.sleep(nanoseconds: 800_000_000)
            }
        }
    }

    private func refresh() {
        let now = Date()
        let bridge = BloomNotchMedia.bridge()
        let snapshot = bridge?.snapshot
        let request = bridge?.volumeRequest
        let status = request?.status(snapshot, at: now)
        pending = status == .pending
        switch submitted?.status(snapshot, at: now) {
        case .confirmed?:
            submitted = nil
        case .expired?, .unsupported?:
            error = BloomBoxL10n.isEnglish ? "MediaBloom didn’t confirm the volume." : "MediaBloom no confirmó el volumen."
            submitted = nil
        default: break
        }
        level = snapshot?.controllableVolume(at: now)
        if !editing, let value = pending ? (request?.level ?? level) : level { draft = value }
    }

    private func apply(_ editing: Bool) {
        self.editing = editing
        guard !editing else { return }
        let target = draft
        error = nil
        do {
            submitted = try BloomNotchMedia.bridge()?.setVolume(to: target, at: Date())
        } catch { self.error = BloomBoxL10n.isEnglish ? "Couldn’t change volume." : "No se pudo cambiar el volumen." }
        refresh()
    }
}

private struct BloomNotchOpacityPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.62 : 1)
    }
}

private struct BloomNotchPanel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let action: BloomNotchAction
    let available: (BloomNotchAction) -> Bool
    let recent: [BloomNotchRecent]
    let choose: (BloomNotchAction) -> Void
    let openRecent: (String) -> Void
    let dismiss: () -> Void

    var body: some View {
        if reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled {
            panel.buttonStyle(BloomNotchOpacityPress())
        } else {
            panel.buttonStyle(MinimalElasticPress())
        }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            HStack {
                Text(action.title).font(.subheadline.weight(.semibold))
                Spacer(minLength: 2)
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(BloomBoxL10n.isEnglish ? "Close menu" : "Cerrar menú")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if action == .recent {
                        if recent.isEmpty {
                            Text(BloomBoxL10n.isEnglish ? "No open apps in this session." : "No hay apps abiertas en esta sesión.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        ForEach(recent) { app in
                            Button { openRecent(app.id) } label: {
                                HStack {
                                    Image(systemName: "square.on.square").accessibilityHidden(true)
                                    Text(app.name).lineLimit(1)
                                    Spacer(minLength: 6)
                                    Text(app.status).font(.caption).foregroundStyle(.secondary)
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .disabled(!app.running)
                            .opacity(app.running ? 1 : 0.36)
                        }
                    } else {
                        BloomNotchVolume()
                        if action == .quick {
                            ForEach([BloomNotchAction.window, .full, .close]) { tool in
                                Button { choose(tool) } label: {
                                    Label(tool.title, systemImage: tool.symbol)
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .disabled(!available(tool))
                                .opacity(available(tool) ? 1 : 0.36)
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.leading, 14).padding(.trailing, 5).padding(.bottom, 9)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

private final class BloomNotchButton: UIButton {
    let item: BloomNotchAction

    init(_ item: BloomNotchAction) {
        self.item = item
        super.init(frame: .zero)
        let style = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold, scale: .medium)
        let icon = UIImage(systemName: item.notchSymbol, withConfiguration: style)
        setImage(icon, for: .normal)
        setImage(icon, for: .highlighted)
        setImage(icon, for: .disabled)
        tintColor = .white
        contentHorizontalAlignment = .center
        contentVerticalAlignment = .center
        isExclusiveTouch = true
        isAccessibilityElement = true
        accessibilityLabel = item.title
    }

    required init?(coder: NSCoder) { return nil }

    override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1 : 0.35 }
    }

    // Only a fresh press on this button can start tracking. VoiceOver uses
    // UIButton's normal activation path, independent of the reveal strip.
    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard isEnabled, touch.phase == .began, touch.view === self else { return false }
        return super.beginTracking(touch, with: event)
    }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted, let imageView else { return }
            let pressed = isEnabled && isHighlighted
            if UIAccessibility.isReduceMotionEnabled || ProcessInfo.processInfo.isLowPowerModeEnabled {
                imageView.layer.removeAllAnimations()
                imageView.transform = .identity
                imageView.alpha = pressed ? 0.62 : 1
                return
            }
            // Animate only the glyph. The hit rectangle never shrinks.
            imageView.alpha = 1
            UIView.animate(withDuration: pressed ? MinimalMotion.notchPress : MinimalMotion.notchRelease,
                           delay: 0, usingSpringWithDamping: pressed ? 1 : CGFloat(MinimalMotion.notchDamping),
                           initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                imageView.transform = pressed ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity
            }
        }
    }
}

/// Samples the actual touch from the start, instead of rejecting a UIKit
/// pan at shouldBegin before it has a reliable direction or translation.
private final class BloomNotchTouchStrip: UIView {
    var onBegin: (() -> Void)?
    var onMove: ((CGPoint) -> Void)?
    var onEnd: ((CGPoint?) -> Void)?
    private var trackedTouch: UITouch?
    private var origin = CGPoint.zero

    func resetTracking() { trackedTouch = nil }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard trackedTouch == nil, let touch = touches.first else { return }
        trackedTouch = touch
        origin = touch.location(in: superview)
        onBegin?()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        onMove?(offset(for: touch))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        let offset = offset(for: touch)
        resetTracking()
        onEnd?(offset)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        resetTracking()
        onEnd?(nil)
    }

    private func offset(for touch: UITouch) -> CGPoint {
        let location = touch.location(in: superview)
        return CGPoint(x: location.x - origin.x, y: location.y - origin.y)
    }
}

@objc(BloomNotchHostView)
public final class BloomNotchHostView: UIView {
    private enum Edge { case top, left, right }
    private weak var owner: UIViewController?
    private let identifier: String
    private let onHome: () -> Void
    private let onResize: (Bool) -> Void
    private let onClose: () -> Void
    private var prefs = BloomNotchPreferences.load()
    private var active = false
    private var maximized = false
    private var edge = Edge.top
    private var safeRegion = CGRect.zero
    private var progress: CGFloat = 0
    private var compactOpen = false
    private var panelAction: BloomNotchAction?
    private var host: UIHostingController<BloomNotchPanel>?
    private var animator: UIViewPropertyAnimator?
    private var compactButtons: [BloomNotchButton] = []

    private let surface = UIView()
    private let trigger = UIButton(type: .custom)
    private let revealTargetView = BloomNotchTouchStrip()
    private let dismissTarget = UIControl()
    private var animateMotion: Bool {
        !UIAccessibility.isReduceMotionEnabled && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    @objc(isSelected)
    public static func isSelected() -> Bool { BloomNotchPreferences.load().style == .notch }

    @objc(installIn:identifier:onHome:onResize:onClose:)
    public static func install(in owner: UIViewController, identifier: String,
                        onHome: @escaping () -> Void,
                        onResize: @escaping (Bool) -> Void,
                        onClose: @escaping () -> Void) -> BloomNotchHostView {
        let overlay = BloomNotchHostView(owner: owner, identifier: identifier, onHome: onHome, onResize: onResize, onClose: onClose)
        overlay.translatesAutoresizingMaskIntoConstraints = false
        owner.view.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: owner.view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: owner.view.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: owner.view.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: owner.view.bottomAnchor)
        ])
        return overlay
    }

    private init(owner: UIViewController, identifier: String, onHome: @escaping () -> Void,
                 onResize: @escaping (Bool) -> Void, onClose: @escaping () -> Void) {
        self.owner = owner
        self.identifier = identifier
        self.onHome = onHome
        self.onResize = onResize
        self.onClose = onClose
        super.init(frame: .zero)
        isHidden = true
        backgroundColor = .clear
        applySurfaceTint()
        NotificationCenter.default.addObserver(self, selector: #selector(transparencyChanged(_:)),
                                               name: UIAccessibility.reduceTransparencyStatusDidChangeNotification,
                                               object: nil)
        surface.layer.cornerCurve = .continuous
        surface.clipsToBounds = true
        dismissTarget.isAccessibilityElement = false
        dismissTarget.accessibilityElementsHidden = true
        dismissTarget.addTarget(self, action: #selector(tapOutside), for: .touchUpInside)
        addSubview(dismissTarget)
        addSubview(surface)
        // A host-owned strip gets the swipe even over a remote guest surface.
        // It is transparent, does not toggle on tap, and never enters the system edge.
        revealTargetView.isAccessibilityElement = false
        revealTargetView.accessibilityElementsHidden = true
        revealTargetView.onBegin = { [weak self] in
            self?.animator?.stopAnimation(true)
            self?.animator = nil
        }
        revealTargetView.onMove = { [weak self] offset in self?.trackReveal(offset) }
        revealTargetView.onEnd = { [weak self] offset in self?.finishReveal(offset) }
        addSubview(revealTargetView)
        trigger.accessibilityLabel = BloomBoxL10n.isEnglish ? "Show BloomNotch" : "Mostrar BloomNotch"
        trigger.accessibilityHint = BloomBoxL10n.isEnglish ? "Swipe inward or activate" : "Desliza hacia dentro o activa"
        trigger.addTarget(self, action: #selector(tapTrigger), for: .touchUpInside)
        addSubview(trigger)
        NotificationCenter.default.addObserver(self, selector: #selector(voiceOverChanged(_:)),
                                               name: UIAccessibility.voiceOverStatusDidChangeNotification,
                                               object: nil)
    }

    public required init?(coder: NSCoder) { return nil }

    private func applySurfaceTint() {
        surface.backgroundColor = UIColor.black.withAlphaComponent(UIAccessibility.isReduceTransparencyEnabled ? 1 : 0.90)
    }

    @objc private func transparencyChanged(_ notification: Notification) { applySurfaceTint() }
    @objc private func voiceOverChanged(_ notification: Notification) { setNeedsLayout() }

    @objc(updateMaximized:active:)
    public func update(maximized: Bool, active: Bool) {
        let newPreferences = BloomNotchPreferences.load()
        let changed = self.maximized != maximized || self.active != active || newPreferences != prefs
        self.maximized = maximized
        self.active = active
        prefs = newPreferences
        if changed { dismissImmediately() }
        isHidden = !active
        if active {
            superview?.bringSubviewToFront(self)
            setNeedsLayout()
        }
    }

    @objc public func dismissImmediately() {
        animator?.stopAnimation(true)
        animator = nil
        panelAction = nil
        compactOpen = false
        progress = 0
        revealTargetView.resetTracking()
        removePanel()
        for button in compactButtons { button.removeFromSuperview() }
        compactButtons.removeAll()
        if !bounds.isEmpty { layoutNotch() }
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { dismissImmediately() }
    }

    public override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let next = preferredEdge
        if next != edge || (compactOpen && fitsPanel(interior()) != fitsPanel(safeRegion)) {
            edge = next
            dismissImmediately()
        }
        layoutNotch()
    }

    private var preferredEdge: Edge {
        guard maximized, bounds.width > bounds.height else { return .top }
        guard let orientation = window?.windowScene?.interfaceOrientation else { return .left }
        return orientation == .landscapeRight ? .right : .left
    }

    private func interior() -> CGRect {
        let insets = safeAreaInsets
        let local = bounds.inset(by: UIEdgeInsets(top: max(8, insets.top + 3, maximized ? 8 : 50),
                                                  left: max(10, insets.left + 5),
                                                  bottom: max(14, insets.bottom + 5),
                                                  right: max(10, insets.right + 5)))
        guard let window else { return local }
        let systemSafe = convert(window.safeAreaLayoutGuide.layoutFrame, from: window)
        return local.intersection(systemSafe.insetBy(dx: 4, dy: 4))
    }

    private func revealTarget(in safe: CGRect) -> CGRect {
        if edge == .top { return place(width: 164, height: 52, in: safe) }
        return place(width: 52, height: 144, in: safe)
    }

    // Decorative only. Buttons and the pan's starting point stay in the safe area.
    private func islandBridge(for safe: CGRect) -> CGFloat {
        guard maximized, edge == .top, let window,
              window.traitCollection.userInterfaceIdiom == .phone,
              window.safeAreaInsets.top >= 57 else { return 0 }
        let nativeSafe = convert(window.safeAreaLayoutGuide.layoutFrame, from: window)
        let anchorY = nativeSafe.minY - 14
        guard anchorY >= bounds.minY, safe.minY - anchorY <= 28,
              abs(nativeSafe.midX - safe.midX) <= 4 else { return 0 }
        return max(0, safe.minY - anchorY)
    }

    private func place(width: CGFloat, height: CGFloat, in safe: CGRect) -> CGRect {
        let w = min(width, safe.width), h = min(height, safe.height)
        switch edge {
        case .top: return CGRect(x: safe.midX - w / 2, y: safe.minY, width: w, height: h)
        case .left: return CGRect(x: safe.minX, y: safe.midY - h / 2, width: w, height: h)
        case .right: return CGRect(x: safe.maxX - w, y: safe.midY - h / 2, width: w, height: h)
        }
    }

    private func fits(_ safe: CGRect, on edge: Edge) -> Bool {
        !safe.isNull && (edge == .top ? (safe.width >= 144 && safe.height >= 50) :
                                        (safe.width >= 50 && safe.height >= 144))
    }

    @objc public var hasSafeRoom: Bool { !bounds.isEmpty && fits(interior(), on: preferredEdge) }

    private func fitsPanel(_ safe: CGRect) -> Bool {
        // Room for the strip, header, first scrollable row and bottom padding.
        edge == .top ? safe.height >= 50 + 44 + 44 + 9 : safe.width >= 50 + 144
    }

    private func layoutNotch() {
        guard !bounds.isEmpty else { return }
        let safe = interior()
        safeRegion = safe
        let fits = fits(safe, on: edge)
        let panelOpen = panelAction != nil
        let isOpen = compactOpen || panelOpen
        // Keep the surface laid out at rest so cancelling can animate it back.
        surface.isHidden = !fits
        surface.alpha = isOpen ? 1 : min(1, progress * 4)
        trigger.isHidden = isOpen || !fits || !UIAccessibility.isVoiceOverRunning
        dismissTarget.isHidden = !isOpen || !fits
        dismissTarget.frame = fits ? safe : .zero
        revealTargetView.isHidden = isOpen || !fits || UIAccessibility.isVoiceOverRunning
        revealTargetView.frame = fits ? revealTarget(in: safe) : .zero
        trigger.frame = fits ? place(width: 44, height: 44, in: safe) : .zero

        let p = progress
        let attachment = fits ? islandBridge(for: safe) : 0
        let seedWidth: CGFloat = attachment > 0 ? 114 : 52
        let w: CGFloat = panelOpen ? (edge == .top ? 318 : 280) : (edge == .top ? seedWidth + (150 - seedWidth) * p : 6 + 44 * p)
        let h: CGFloat = panelOpen ? (edge == .top ? 254 : 290) : (edge == .top ? 6 + 44 * p : 52 + 98 * p)
        let body = fits ? place(width: w, height: h, in: safe) : .zero
        surface.frame = CGRect(x: body.minX, y: body.minY - attachment,
                               width: body.width, height: body.height + attachment)
        surface.layer.cornerRadius = min(panelOpen ? 24 : 14 + 10 * p,
                                         min(surface.bounds.width, surface.bounds.height) / 2)
        guard fits, !compactButtons.isEmpty else { return }
        // Reserve the original 150 × 50 row (or side column) even when expanded.
        // fits() guarantees at least 144 / 3 × 50 pt per target, below the bridge.
        let usable = CGRect(x: 0, y: attachment, width: body.width, height: body.height)
        let side: CGRectEdge = edge == .top ? .minYEdge : (edge == .left ? .minXEdge : .maxXEdge)
        let (strip, panel) = usable.divided(atDistance: 50, from: side)
        host?.view.frame = panel
        let bar = place(width: edge == .top ? 150 : 50, height: edge == .top ? 50 : 150, in: strip)
        for (i, button) in compactButtons.enumerated() {
            let frame: CGRect
            if edge == .top {
                let slot = bar.width / 3
                frame = CGRect(x: bar.minX + CGFloat(i) * slot, y: attachment, width: slot, height: bar.height)
            } else {
                let slot = bar.height / 3
                frame = CGRect(x: bar.minX, y: bar.minY + CGFloat(i) * slot, width: bar.width, height: slot)
            }
            // New buttons must not spring from a zero-size target at the corner.
            if button.bounds.isEmpty { UIView.performWithoutAnimation { button.frame = frame } }
            else { button.frame = frame }
        }
    }

    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard active, !isHidden, !surface.isHidden, safeRegion.contains(point) else { return false }
        if panelAction != nil || compactOpen { return true }
        return (!trigger.isHidden && trigger.frame.contains(point)) ||
            (!revealTargetView.isHidden && revealTargetView.frame.contains(point))
    }

    private func inward(_ point: CGPoint) -> CGFloat {
        switch edge {
        case .top: return point.y
        case .left: return point.x
        case .right: return -point.x
        }
    }

    private func trackReveal(_ offset: CGPoint) {
        guard active, !compactOpen, panelAction == nil, animateMotion else { return }
        let travel = inward(offset)
        let cross = edge == .top ? offset.x : offset.y
        progress = BloomNotchGesture.admits(inward: travel, cross: cross)
            ? BloomNotchGesture.progress(inward: travel, threshold: prefs.travel) : 0
        layoutNotch()
    }

    private func finishReveal(_ offset: CGPoint?) {
        guard active, !compactOpen, panelAction == nil else { return }
        if let offset {
            let travel = inward(offset)
            let cross = edge == .top ? offset.x : offset.y
            if travel >= prefs.travel && BloomNotchGesture.admits(inward: travel, cross: cross) {
                showCompact()
                return
            }
        }
        collapse(animated: true)
    }

    @objc private func tapTrigger() { showCompact() }
    @objc private func tapOutside() { collapse(animated: true) }

    private func animateLayout() {
        animator?.stopAnimation(true)
        animator = nil
        guard animateMotion else { layoutNotch(); return }
        // Finite spring, matching the compact BloomMotion press's response.
        let animation = UIViewPropertyAnimator(duration: MinimalMotion.notchResponse,
                                               dampingRatio: CGFloat(MinimalMotion.notchDamping)) { [weak self] in
            self?.layoutNotch()
        }
        animator = animation
        animation.startAnimation()
    }

    private func showCompact() {
        guard active, !compactOpen else { return }
        progress = 1
        compactOpen = true
        for action in prefs.actions {
            let button = BloomNotchButton(action)
            button.isEnabled = isAvailable(action)
            button.addTarget(self, action: #selector(compactAction(_:)), for: .touchUpInside)
            surface.addSubview(button)
            compactButtons.append(button)
        }
        if prefs.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        animateLayout()
        UIAccessibility.post(notification: .layoutChanged, argument: compactButtons.first)
    }

    @objc private func compactAction(_ sender: BloomNotchButton) {
        // A dismissed or replaced button must never replay Home on a later opening.
        guard active, compactOpen, sender.isEnabled, sender.superview === surface else { return }
        choose(sender.item)
    }

    private func isAvailable(_ action: BloomNotchAction) -> Bool {
        switch action {
        case .recent, .quick: return fitsPanel(safeRegion)
        case .media: return fitsPanel(safeRegion) && BloomNotchMedia.level != nil
        case .window: return maximized
        case .full: return !maximized
        default: return true
        }
    }

    private func choose(_ action: BloomNotchAction) {
        guard active, compactOpen else { return }
        guard isAvailable(action) else {
            compactButtons.first { $0.item == action }?.isEnabled = false
            return
        }
        switch action {
        case .recent, .quick, .media: expand(action)
        case .home: dismissImmediately(); onHome()
        case .window, .full: dismissImmediately(); onResize(action == .full)
        case .close: dismissImmediately(); onClose()
        }
    }

    private func recentWindows() -> [BloomNotchRecent] {
        let manager = MultitaskDockManager.shared
        let windows = manager.windowHostingView.subviews
        let byView = Dictionary(manager.apps.compactMap { app in
            app.view.map { (ObjectIdentifier($0), app) }
        }, uniquingKeysWith: { first, _ in first })
        return windows.reversed().compactMap { view in
            guard let app = byView[ObjectIdentifier(view)],
                  let controller = view._viewDelegate() as? DecoratedAppSceneViewController else { return nil }
            return BloomNotchRecent(id: app.appUUID, name: app.appName,
                                    running: controller.appSceneVC?.isAppRunning == true,
                                    current: app.appUUID == identifier, minimized: view.isHidden)
        }
    }

    private func expand(_ action: BloomNotchAction) {
        guard let owner, panelAction != action else { return }
        removePanel()
        let content = BloomNotchPanel(action: action,
            available: { [weak self] in self?.isAvailable($0) == true },
            recent: action == .recent ? recentWindows() : [],
            choose: { [weak self] tool in
                guard self?.panelAction == .quick else { return }
                self?.choose(tool)
            },
            openRecent: { [weak self] id in
                guard let self, self.panelAction == .recent,
                      self.recentWindows().contains(where: { $0.id == id && $0.running }) else { return }
                self.dismissImmediately()
                _ = MultitaskDockManager.shared.bringMultitaskViewToFront(uuid: id)
            }, dismiss: { [weak self] in
                guard self?.panelAction == action else { return }
                self?.collapse(animated: true)
            }
        )
        let controller = UIHostingController(rootView: content)
        controller.view.backgroundColor = .clear
        controller.view.clipsToBounds = true
        owner.addChild(controller)
        surface.insertSubview(controller.view, at: 0)
        controller.didMove(toParent: owner)
        host = controller
        layoutNotch() // Start the panel at the inner edge of the existing buttons.
        panelAction = action
        animateLayout()
        UIAccessibility.post(notification: .layoutChanged, argument: controller.view)
    }

    private func removePanel() {
        guard let host else { return }
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
        self.host = nil
    }

    private func collapse(animated: Bool) {
        if !animated { dismissImmediately(); return }
        panelAction = nil
        compactOpen = false
        compactButtons.forEach { $0.removeFromSuperview() }
        compactButtons.removeAll()
        removePanel()
        progress = 0
        animateLayout()
        UIAccessibility.post(notification: .layoutChanged, argument: trigger)
    }

    public override func accessibilityPerformEscape() -> Bool {
        guard compactOpen || panelAction != nil else { return false }
        collapse(animated: true)
        return true
    }
}
