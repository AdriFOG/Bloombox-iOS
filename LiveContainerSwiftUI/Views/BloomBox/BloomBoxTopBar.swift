import SwiftUI
import Network
import UIKit

private struct BBBarOptions: Codable, Equatable {
    var system: Bool
    var clock = true
    var military = true
    var date = false
    var battery = true
    var percent = true
    var connection = true
    var size: Double?
    var lift: Double?
    var inset: Double?
    var caption: String?

    var textScale: CGFloat { CGFloat(min(1.18, max(0.82, size ?? 1))) }
    var verticalShift: CGFloat { CGFloat(min(3, max(-3, lift ?? 0))) }
    var extraInset: CGFloat { CGFloat(min(8, max(0, inset ?? 0))) }
    var shortCaption: String { String((caption ?? "").prefix(12)) }

    static func read(_ data: Data, launcher: String) -> Self {
        (try? JSONDecoder().decode(Self.self, from: data)) ??
            Self(system: launcher != "minimal" && launcher != "nova", date: launcher == "nova")
    }

    static func key(_ launcher: String) -> String { "BloomBox.TopBar.v1." + launcher }
}

struct BloomBoxTopBarHost: ViewModifier {
    let launcher: String
    @AppStorage private var data: Data

    init(launcher: String) {
        self.launcher = launcher
        _data = AppStorage(wrappedValue: Data(), BBBarOptions.key(launcher))
    }

    func body(content: Content) -> some View {
        let options = BBBarOptions.read(data, launcher: launcher)
        content.preference(key: BBBarRequest.self, value: options.system || launcher == "gamebox"
                           ? nil : BBBarConfig(launcher: launcher, options: options))
    }
}

private struct BBBarConfig: Equatable {
    let launcher: String
    let options: BBBarOptions
}

private struct BBBarRequest: PreferenceKey {
    static var defaultValue: BBBarConfig? { nil }
    static func reduce(value: inout BBBarConfig?, nextValue: () -> BBBarConfig?) {
        value = nextValue() ?? value
    }
}

// WindowGroup owns the hosting controller. Keep the visibility preference
// above the launcher's NavigationView, scoped to the main window only.
struct BloomBoxMainBar: ViewModifier {
    @State private var request: BBBarConfig?
    @State private var hide = false

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(BBBarRequest.self) { next in
                if next != request {
                    if next?.launcher != request?.launcher { hide = false }
                    request = next
                }
            }
            .overlay(alignment: .top) {
                if let request {
                    BBBarProbe(config: request, hide: $hide)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .ignoresSafeArea(.container, edges: .top)
                        .allowsHitTesting(false)
                }
            }
            .statusBar(hidden: request != nil && hide)
    }
}

private struct BBBarProbe: UIViewControllerRepresentable {
    let config: BBBarConfig
    @Binding var hide: Bool

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.configure(config) { hide = $0 }
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.stop()
    }

    final class Controller: UIViewController {
        private var config: BBBarConfig?
        private var setHidden: ((Bool) -> Void)?
        private var timer: Timer?
        private var line: UIHostingController<BBStatusLine>?
        private var renderedConfig: BBBarConfig?
        private var renderedWing: CGFloat?
        private var requested = false
        private var visible = false

        func configure(_ config: BBBarConfig, change: @escaping (Bool) -> Void) {
            setHidden = change
            self.config = config
            DispatchQueue.main.async { [weak self] in self?.sync() }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            visible = true
            view.isUserInteractionEnabled = false
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                DispatchQueue.main.async { self?.sync() }
            }
            sync()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            stop()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            DispatchQueue.main.async { [weak self] in self?.sync() }
        }

        func stop() {
            visible = false
            timer?.invalidate()
            timer = nil
            removeLine()
            if requested {
                requested = false
                let update = setHidden
                DispatchQueue.main.async { update?(false) }
            }
        }

        private func removeLine() {
            line?.willMove(toParent: nil)
            line?.view.removeFromSuperview()
            line?.removeFromParent()
            line = nil
            renderedConfig = nil
            renderedWing = nil
        }

        private func sync() {
            guard visible, let config, let window = view.window, let scene = window.windowScene,
                  let root = window.rootViewController, let manager = scene.statusBarManager else {
                removeLine()
                if requested { requested = false; setHidden?(false) }
                return
            }
            let top = window.safeAreaInsets.top
            let supported: Bool
            if #available(iOS 16.4, *) { supported = true } else { supported = false }
            let policy = BloomBoxBarPolicy(custom: supported,
                visible: scene.activationState == .foregroundActive && window.isKeyWindow &&
                    root.presentedViewController == nil && root.transitionCoordinator == nil &&
                    UIDevice.current.userInterfaceIdiom == .phone,
                portrait: scene.interfaceOrientation == .portrait,
                width: window.bounds.width, inset: top, hidden: manager.isStatusBarHidden)
            if requested != policy.wantsHidden {
                requested = policy.wantsHidden
                setHidden?(requested)
                root.setNeedsStatusBarAppearanceUpdate()
            }
            guard policy.draw else { removeLine(); return }
            let height: CGFloat = 28
            let frame = CGRect(x: 0, y: (top - height) / 2, width: window.bounds.width, height: height)
            let wing = (frame.width - 184) / 2
            if line == nil {
                let child = UIHostingController(rootView: BBStatusLine(options: config.options,
                    launcher: config.launcher, wing: wing))
                if #available(iOS 16.4, *) { child.safeAreaRegions = [] }
                child.view.backgroundColor = .clear
                child.view.isUserInteractionEnabled = false
                child.view.clipsToBounds = true
                child.view.frame = view.convert(frame, from: window)
                addChild(child)
                view.addSubview(child.view)
                child.didMove(toParent: self)
                line = child
                renderedConfig = config
                renderedWing = wing
            } else if renderedConfig != config || renderedWing != wing {
                line?.rootView = BBStatusLine(options: config.options, launcher: config.launcher, wing: wing)
                renderedConfig = config
                renderedWing = wing
            }
            let rect = view.convert(frame, from: window)
            if line?.view.frame != rect { line?.view.frame = rect }
        }
    }
}

struct BloomBoxTopBarSettings: View {
    let launcher: String
    @AppStorage private var data: Data
    private var en: Bool { BloomBoxL10n.isEnglish }

    init(launcher: String) {
        self.launcher = launcher
        _data = AppStorage(wrappedValue: Data(), BBBarOptions.key(launcher))
    }

    private var options: BBBarOptions { BBBarOptions.read(data, launcher: launcher) }

    private func flag(_ key: WritableKeyPath<BBBarOptions, Bool>) -> Binding<Bool> {
        Binding(get: { options[keyPath: key] }, set: { newValue in
            var changed = options
            changed[keyPath: key] = newValue
            if let encoded = try? JSONEncoder().encode(changed) { data = encoded }
        })
    }

    private func number(_ key: WritableKeyPath<BBBarOptions, Double?>, fallback: Double) -> Binding<Double> {
        Binding(get: { options[keyPath: key] ?? fallback }, set: { value in
            var changed = options
            changed[keyPath: key] = value
            if let encoded = try? JSONEncoder().encode(changed) { data = encoded }
        })
    }

    private var caption: Binding<String> {
        Binding(get: { options.shortCaption }, set: { text in
            var changed = options
            changed.caption = String(text.filter { !$0.isNewline }.prefix(12))
            if let encoded = try? JSONEncoder().encode(changed) { data = encoded }
        })
    }

    private var phonePreview: some View {
        GeometryReader { geometry in
            // The preview is scaled to the same center exclusion as the live bar.
            let displayWidth = min(430, geometry.size.width)
            let islandWidth = min(123, displayWidth * 0.36)
            let wing = max(1, (displayWidth - 184 * displayWidth / 393) / 2)
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 27).fill(Color(.secondarySystemBackground))
                RoundedRectangle(cornerRadius: 27).strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                Capsule().fill(Color.black).frame(width: islandWidth, height: 22)
                    .padding(.top, 11)
                    .accessibilityHidden(true)
                if options.system {
                    Label(en ? "Native iOS status bar" : "Barra original de iOS", systemImage: "iphone")
                        .font(.caption).foregroundStyle(.secondary).padding(.top, 40)
                } else {
                    BBStatusLine(options: options, launcher: launcher, wing: wing)
                        .frame(height: 28).padding(.top, 9)
                }
            }
            .frame(width: displayWidth, height: 77)
            .frame(maxWidth: .infinity)
        }
        .frame(height: 77)
        .accessibilityLabel(en ? "Status bar preview" : "Vista previa de la barra superior")
    }

    var body: some View {
        BloomSettingsForm {
            Section {
                phonePreview
                Toggle(en ? "Use iOS status bar" : "Usar barra de iOS", isOn: flag(\.system))
            } header: {
                Text((en ? "Preview · " : "Vista previa · ") + (launcher == "ios" ? "iOS Home" : launcher.capitalized))
            }
            if !options.system {
                Section {
                    Slider(value: number(\.size, fallback: 1), in: 0.82...1.18) {
                        Text(en ? "Size" : "Tamaño")
                    }
                    Slider(value: number(\.lift, fallback: 0), in: -3...3, step: 1) {
                        Text(en ? "Vertical position" : "Posición vertical")
                    }
                    Slider(value: number(\.inset, fallback: 0), in: 0...8, step: 1) {
                        Text(en ? "Side spacing" : "Margen lateral")
                    }
                    TextField(en ? "Emoji or short message" : "Emoji o mensaje corto", text: caption)
                } header: {
                    Text(en ? "Appearance" : "Apariencia")
                }
                Section {
                    Toggle(en ? "Clock" : "Reloj", isOn: flag(\.clock))
                    Toggle(en ? "24-hour time" : "Formato de 24 horas", isOn: flag(\.military))
                        .disabled(!options.clock)
                    Toggle(en ? "Date" : "Fecha", isOn: flag(\.date))
                }
                Section {
                    Toggle(en ? "Battery icon" : "Icono de batería", isOn: flag(\.battery))
                    Toggle(en ? "Battery percentage" : "Porcentaje de batería", isOn: flag(\.percent))
                    Toggle(en ? "Connection" : "Conexión", isOn: flag(\.connection))
                } footer: {
                    Text(en ? "Shows the active network type when available. Signal strength is not displayed."
                            : "Muestra el tipo de red activa cuando está disponible. No se muestra la intensidad de señal.")
                }
            }
            Button(en ? "Reset this launcher" : "Restablecer esta barra") { data = Data() }
        }
        .navigationTitle(en ? "Top bar" : "Barra superior")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct BBStatusLine: View {
    let options: BBBarOptions
    let launcher: String
    var wing: CGFloat? = nil
    @State private var level: Float = -1
    @State private var network: String?
    @Environment(\.scenePhase) private var phase
    private var minimal: Bool { launcher == "minimal" }
    private var en: Bool { BloomBoxL10n.isEnglish }
    private var monitorBattery: Bool { options.battery || options.percent }

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    if options.clock {
                        Text(clock(context.date))
                            .font(.system(size: (minimal ? 12 : 14) * options.textScale,
                                          weight: .semibold, design: minimal ? .monospaced : .default))
                            .monospacedDigit()
                    }
                    if options.date || !options.shortCaption.isEmpty {
                        HStack(spacing: 3) {
                            if options.date { Text(context.date, format: .dateTime.day().month(.abbreviated)) }
                            if !options.shortCaption.isEmpty { Text(verbatim: options.shortCaption) }
                        }
                        .font(.system(size: 9 * options.textScale))
                    }
                }
                .frame(width: wing.map { max(1, $0 - 16 - options.extraInset) }, alignment: .leading).clipped()
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    if options.connection, let network {
                        Image(systemName: network).accessibilityLabel(networkLabel(network))
                    }
                    if monitorBattery { battery }
                }
                .frame(width: wing.map { max(1, $0 - 16 - options.extraInset) }, alignment: .trailing).clipped()
            }
            .font(.system(size: 12 * options.textScale, weight: .medium))
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 16 + options.extraInset)
            .offset(y: options.verticalShift)
            .frame(height: 28)
            .clipped()
        }
        .task(id: options.connection && phase == .active) {
            guard options.connection && phase == .active else { network = nil; return }
            let monitor = NWPathMonitor()
            let updates = AsyncStream<String>(bufferingPolicy: .bufferingNewest(1)) { continuation in
                monitor.pathUpdateHandler = { path in
                    let symbol = path.status != .satisfied ? "wifi.slash" :
                        path.usesInterfaceType(.wifi) ? "wifi" :
                        path.usesInterfaceType(.cellular) ? "antenna.radiowaves.left.and.right" : "network"
                    continuation.yield(symbol)
                }
                continuation.onTermination = { @Sendable _ in monitor.cancel() }
                monitor.start(queue: DispatchQueue(label: "com.bloombox.topbar.network"))
            }
            defer { monitor.cancel() }
            for await symbol in updates {
                guard !Task.isCancelled else { break }
                network = symbol
            }
        }
        .task(id: monitorBattery && phase == .active) {
            guard monitorBattery && phase == .active else { return }
            UIDevice.current.isBatteryMonitoringEnabled = true
            level = UIDevice.current.batteryLevel
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in
            if monitorBattery { level = UIDevice.current.batteryLevel }
        }
    }

    private func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = options.military ? "HH:mm" : "h:mm a"
        return formatter.string(from: date)
    }

    private func networkLabel(_ symbol: String) -> String {
        switch symbol {
        case "wifi": return "Wi-Fi"
        case "wifi.slash": return en ? "Offline" : "Sin conexión"
        case "network": return en ? "Connected" : "Conectado"
        default: return en ? "Cellular" : "Datos móviles"
        }
    }

    @ViewBuilder private var battery: some View {
        if (0...1).contains(level) {
            let pct = Int((level * 100).rounded())
            HStack(spacing: 4) {
                if options.battery {
                    if minimal {
                        Circle().stroke(Color.secondary.opacity(0.3), lineWidth: 2)
                            .overlay(Circle().trim(from: 0, to: CGFloat(level))
                                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                .rotationEffect(.degrees(-90)))
                            .frame(width: 13, height: 13)
                    } else {
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 3).stroke(lineWidth: 1)
                            RoundedRectangle(cornerRadius: 1).frame(width: 17 * CGFloat(level), height: 7).padding(.leading, 2)
                        }.frame(width: 21, height: 11)
                    }
                }
                if options.percent { Text("\(pct)%").monospacedDigit() }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel((en ? "Battery " : "Batería ") + "\(pct)%")
        } else {
            Text("—").accessibilityLabel(en ? "Battery unavailable" : "Batería no disponible")
        }
    }
}
