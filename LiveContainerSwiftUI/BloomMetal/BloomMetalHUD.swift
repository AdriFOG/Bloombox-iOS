import SwiftUI
import Combine
import Metal

private struct BloomMetalCounters: View {
    let sample: BloomMetalFPS.Reading?
    var body: some View {
        HStack(spacing: 12) {
            value(bloomMetalText("Nativos", "Native"), sample?.native, .cyan)
            value(bloomMetalText("Generados", "Generated"), sample?.generated, .orange)
            value("Total", sample?.total, .mint)
        }
        .font(.caption.bold().monospacedDigit())
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("bloombox.metal.fps.hud")
    }

    private func value(_ title: String, _ count: Int?, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(title)
            Text(count.map { String($0) } ?? "—")
        }
        .foregroundStyle(color)
        .accessibilityElement(children: .combine)
    }
}

@MainActor
struct BloomMetalFPSView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @StateObject private var adapter = BloomMetalLiveAdapter()
    @State private var profile = ""
    @State private var enabled = false
    @State private var mode = BloomMetalPacer.Mode.native60
    @State private var supportsPair = false
    @State private var heat = ProcessInfo.processInfo.thermalState
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var memoryWarning = false
    private var unavailable: String { bloomMetalText("No disponible", "Unavailable") }

    private var permitted: Bool {
        BloomMetalPacer.allowed(enabled: enabled, active: phase == .active, reduceMotion: reduceMotion,
                                lowPower: lowPower, hot: heat != .nominal, memoryWarning: memoryWarning)
    }

    private var temperature: String {
        switch heat {
        case .nominal: return bloomMetalText("Normal", "Nominal")
        case .fair: return bloomMetalText("Moderado", "Fair")
        case .serious: return bloomMetalText("Grave", "Serious")
        case .critical: return bloomMetalText("Crítico", "Critical")
        @unknown default: return unavailable
        }
    }

    private func refresh() {
        heat = ProcessInfo.processInfo.thermalState
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        if !permitted && adapter.active { adapter.stop(.interrupted) }
        if permitted && !adapter.active {
            supportsPair = BloomMetal.Device.probe(MTLCreateSystemDefaultDevice()).interpolation
            if !supportsPair && mode.paired { mode = .native60 }
        }
    }

    private func toggle(_ on: Bool) {
        guard !profile.isEmpty, profile == BloomBoxProfileStore.active.id else { return }
        BloomMetalHUDPreference.set(on, for: profile, in: .standard)
        enabled = on
        if !on { adapter.stop() }
        refresh()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Toggle(bloomMetalText("HUD de FPS de este perfil", "FPS HUD for this profile"),
                       isOn: Binding(get: { enabled }, set: toggle))
                    .accessibilityIdentifier("bloombox.metal.fps.enable")
                Text(bloomMetalText("Solo mide esta escena propia. El interruptor se guarda, pero cada sesión requiere pulsar Iniciar.",
                                    "Only this test scene is measured. The switch is saved, but each session requires Start."))
                    .font(.footnote)
                if enabled {
                    controls
                    if adapter.state == .live {
                        BloomMetalLiveSurface(adapter: adapter)
                            .aspectRatio(320.0 / 192.0, contentMode: .fit)
                            .overlay(alignment: .topLeading) {
                                BloomMetalCounters(sample: confirmed).padding(6)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .accessibilityIdentifier("bloombox.metal.fps.scene")
                    }
                    status
                    if let sample = adapter.reading { measurements(sample) }
                }
                Divider()
                row(bloomMetalText("Estado térmico", "Thermal state"), temperature)
                row(bloomMetalText("Hz físicos del panel", "Physical panel Hz"), unavailable)
                row(bloomMetalText("Latencia táctil", "Touch latency"), unavailable)
                Text(bloomMetalText("FPS confirmados por Metal en una ventana de 1 s. Total incluye repeticiones presentadas explícitamente. Mantener una imagen en pantalla no suma FPS.",
                                    "Metal-confirmed FPS in a 1 s window. Total includes explicitly presented repeats. Holding a frame does not add FPS."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle(bloomMetalText("FPS del laboratorio", "Lab FPS"))
        .onAppear {
            let current = BloomBoxProfileStore.active.id
            profile = current
            enabled = BloomMetalHUDPreference.enabled(current, in: .standard)
            refresh()
        }
        .onDisappear { adapter.stop() }
        .onChange(of: phase) { value in
            if value == .active { refresh() } else { adapter.stop() }
        }
        .onChange(of: reduceMotion) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: BloomBoxProfileStore.didActivate)) { _ in
            adapter.stop()
            dismiss()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            memoryWarning = true
            adapter.stop(.interrupted)
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in refresh() }
    }

    // With no confirmed timestamp, zero is not evidence of a measured rate.
    private var confirmed: BloomMetalFPS.Reading? {
        guard let sample = adapter.reading, sample.total > 0 else { return nil }
        return sample
    }

    @ViewBuilder private var controls: some View {
        Picker(bloomMetalText("Objetivo", "Target"), selection: $mode) {
            Text(bloomMetalText("60 nativos", "60 native")).tag(BloomMetalPacer.Mode.native60)
            Text(bloomMetalText("30 + 30 repetidos", "30 + 30 repeated")).tag(BloomMetalPacer.Mode.repeat30)
            if supportsPair {
                Text("MetalFX 30 → 60").tag(BloomMetalPacer.Mode.pair30)
                Text("MetalFX 60 → 120").tag(BloomMetalPacer.Mode.pair60)
            }
        }
        .disabled(adapter.active)
        if permitted && !supportsPair { row("MetalFX Frame Interpolation", unavailable) }
        Button {
            if adapter.active { adapter.stop() }
            else if permitted && profile == BloomBoxProfileStore.active.id { adapter.begin(mode) }
        } label: {
            Text(adapter.active ? bloomMetalText("Detener", "Stop") : bloomMetalText("Iniciar · 30 s", "Start · 30 s"))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!permitted && !adapter.active)
        .accessibilityIdentifier("bloombox.metal.fps.start")
    }

    @ViewBuilder private var status: some View {
        if !permitted {
            Text(bloomMetalText("Prueba en pausa. Requiere primer plano, temperatura normal, sin ahorro de energía ni Reducir movimiento. Tras un aviso de memoria, vuelve a abrir esta pantalla.",
                                "Paused. Requires foreground, nominal temperature, Low Power Mode and Reduce Motion off. Reopen after a memory warning."))
        } else {
            switch adapter.state {
            case .idle: EmptyView()
            case .preparing: Text(bloomMetalText("Preparando la GPU…", "Preparing GPU…"))
            case .live:
                if confirmed == nil { Text(bloomMetalText("Sin presentaciones confirmadas todavía.", "No confirmed presentations yet.")) }
            case .locked: Text(bloomMetalText("Otra prueba está activa o pendiente de rearme en BloomMetal Lab.",
                                             "Another test is active or awaiting reset in BloomMetal Lab."))
            case .interrupted: Text(bloomMetalText("Prueba detenida.", "Test stopped."))
            case .unavailable: Text(unavailable + " · " + bloomMetalText("Prueba el modo nativo.", "Try native mode."))
            }
        }
    }

    private func ms(_ value: Double?) -> String {
        guard let value else { return unavailable }
        return String(format: "%.2f ms", value)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.footnote)
    }

    private func measurements(_ s: BloomMetalFPS.Reading) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            row(bloomMetalText("Simulación / s", "Simulation / s"), "\(s.simulated)")
            row(bloomMetalText("Renderizados / s", "Rendered / s"), "\(s.rendered)")
            row(bloomMetalText("Interpolados por GPU / s", "GPU interpolations / s"), "\(s.produced)")
            row(bloomMetalText("Repetidos / s", "Repeated / s"), "\(s.repeated)")
            row(bloomMetalText("Descartados / s", "Dropped / s"), "\(s.discarded)")
            row(bloomMetalText("Intermedios omitidos / s", "Skipped midpoints / s"), "\(s.skipped)")
            row(bloomMetalText("Sin confirmar / s", "Unconfirmed / s"), "\(s.unconfirmed)")
            row(bloomMetalText("Cadencia observada", "Observed cadence"),
                s.intervalMS.map { String(format: "%.1f / s", 1000 / $0) } ?? unavailable)
            row(bloomMetalText("Intervalo medio presentado", "Mean presentation interval"), ms(s.intervalMS))
            row(bloomMetalText("Simulación → pantalla · nativos", "Simulation → display · native"), ms(s.nativeLatencyMS))
        }
    }
}
