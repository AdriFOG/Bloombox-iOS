import SwiftUI
import Network
import UIKit

private struct BBBarOptions: Codable {
    var system: Bool
    var clock = true
    var military = true
    var date = false
    var battery = true
    var percent = true
    var connection = true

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
        VStack(spacing: 0) {
            if !options.system && launcher != "gamebox" {
                BBStatusLine(options: options, launcher: launcher)
                    .background(.regularMaterial)
                    .zIndex(1)
            }
            content
        }
        .statusBar(hidden: !options.system && launcher != "gamebox")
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

    var body: some View {
        Form {
            Section {
                if options.system {
                    Label(en ? "Native iOS status bar" : "Barra original de iOS", systemImage: "iphone")
                } else {
                    BBStatusLine(options: options, launcher: launcher)
                        .background(.thinMaterial, in: Capsule())
                        .listRowInsets(EdgeInsets(top: 12, leading: 4, bottom: 12, trailing: 4))
                }
                Toggle(en ? "Use iOS status bar" : "Usar barra de iOS", isOn: flag(\.system))
            } header: {
                Text((en ? "Preview · " : "Vista previa · ") + (launcher == "ios" ? "iOS Home" : launcher.capitalized))
            }
            if !options.system {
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
    @State private var level: Float = -1
    @State private var network: String?
    @Environment(\.scenePhase) private var phase
    private var minimal: Bool { launcher == "minimal" }
    private var en: Bool { BloomBoxL10n.isEnglish }
    private var monitorBattery: Bool { options.battery || options.percent }

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 7) {
                if options.clock {
                    Text(clock(context.date))
                        .font(.system(size: minimal ? 12 : 14, weight: .semibold, design: minimal ? .monospaced : .default))
                        .monospacedDigit()
                }
                if options.date {
                    Text(context.date, format: .dateTime.day().month(.abbreviated))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if options.connection, let network {
                    Image(systemName: network)
                        .accessibilityLabel(networkLabel(network))
                }
                if monitorBattery { battery }
            }
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 16)
            .frame(height: minimal ? 24 : 28)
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
