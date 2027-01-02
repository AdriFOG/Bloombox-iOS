import SwiftUI
import Metal
import UIKit
import Combine

func bloomMetalText(_ es: String, _ en: String) -> String {
    BloomBoxL10n.pick(es, en, useEnglish: BloomBoxL10n.isEnglish)
}

extension BloomMetal.Effect {
    var title: String {
        switch self {
        case .off: return bloomMetalText("Desactivado", "Off")
        case .nearest: return bloomMetalText("Píxel exacto · 2×", "Nearest · 2×")
        case .linear: return bloomMetalText("Bilineal · 2×", "Bilinear · 2×")
        case .sharp: return bloomMetalText("Nitidez · 2×", "Sharpen · 2×")
        case .spatial: return "MetalFX Spatial · 2×"
        case .temporal: return "MetalFX Temporal · 2×"
        case .interpolation: return "MetalFX Frame Interpolation"
        }
    }
}

@MainActor
private final class BloomMetalExperiment: ObservableObject {
    typealias Sample = BloomMetalRenderer.Sample
    @Published var sample: Sample?
    @Published var message = ""
    @Published var running = false
    @Published var blocked = false
    @Published var device = BloomMetal.Device()
    @Published var name = ""
    private var worker: Task<Sample, Error>?
    private let gate = BloomMetal.Guard.shared

    func inspect() {
        blocked = gate.blocked
        guard !blocked else { return }
        let gpu = MTLCreateSystemDefaultDevice()
        name = gpu?.name ?? bloomMetalText("Sin GPU Metal", "No Metal GPU")
        device = .probe(gpu)
    }

    func reset() {
        gate.rearm()
        message = gate.busy ? bloomMetalText("Hay otra prueba en curso.", "Another test is running.") : ""
        inspect()
    }

    func clear() {
        worker?.cancel()
        sample = nil
        message = ""
    }

    func start(_ effect: BloomMetal.Effect, portrait: Bool) {
        guard !running else { return }
        clear()
        let plan = BloomMetal.Plan.resolve(adapter: .ownScene, profile: .init(preview: effect),
                                           device: device, budget: .current, recovering: gate.blocked)
        guard case .render(let mode) = plan, let id = gate.begin() else {
            blocked = gate.blocked
            message = bloomMetalText("Prueba omitida. Revisa la GPU, la temperatura, el ahorro de energía y otras ventanas.",
                                     "Test skipped. Check GPU support, temperature, Low Power Mode and other windows.")
            return
        }
        running = true
        let job = Task.detached(priority: .userInitiated) { () throws -> Sample in
            try autoreleasepool {
                try Task.checkCancellation()
                let renderer = try BloomMetalRenderer(mode, portrait: portrait, cancelled: { Task.isCancelled })
                return try renderer.run()
            }
        }
        worker = job
        Task {
            let result = await job.result
            worker = nil
            running = false
            switch result {
            case .success(let image):
                gate.finish(id, success: true)
                if !job.isCancelled { sample = image }
            case .failure(let error):
                let interrupted = job.isCancelled || (error as? BloomMetalRenderer.Failure) == .budget
                gate.finish(id, success: interrupted)
                if !job.isCancelled {
                    message = interrupted
                        ? bloomMetalText("Prueba detenida por los límites de recursos.", "Resource limit reached.")
                        : bloomMetalText("El efecto falló. El laboratorio queda en pausa.", "Effect failed. The lab is paused.")
                }
            }
            blocked = gate.blocked
        }
    }
}

@MainActor
struct BloomMetalLab: View {
    @StateObject private var experiment = BloomMetalExperiment()
    @State private var selected: BloomMetal.Effect
    @State private var portrait = false
    @Environment(\.scenePhase) private var phase

    init(preview: BloomMetal.Effect = .off) {
        _selected = State(initialValue: preview)
    }

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    BloomMetalFPSView()
                } label: {
                    Label(bloomMetalText("Prueba dinámica de FPS", "Live FPS test"), systemImage: "speedometer")
                }
                .disabled(experiment.running || experiment.blocked)
                .accessibilityIdentifier("bloombox.metal.lab.fps")
            }
            Section {
                Text(bloomMetalText("Los filtros de esta sección generan una muestra estática. Para medir FPS usa la prueba dinámica. Ambas usan una escena propia sin acceder a tus apps.",
                                    "The filters below produce a still image. Use the live test to measure FPS. Both use built-in scenes without accessing your apps."))
                if experiment.blocked {
                    Text(bloomMetalText("Hay una prueba en curso o interrumpida. Las apps siguen con su salida original.",
                                        "A test is active or was interrupted. Apps keep their original output."))
                    Button(bloomMetalText("Rearmar laboratorio", "Rearm lab")) {
                        selected = .off
                        experiment.reset()
                    }
                } else {
                    Text(experiment.name).font(.headline)
                    ForEach([BloomMetal.Effect.spatial, .temporal, .interpolation], id: \.self) { mode in
                        let available = experiment.device.supports(mode)
                        Label(mode.title, systemImage: available ? "checkmark.circle" : "minus.circle")
                            .accessibilityValue(Text(available ? bloomMetalText("Disponible", "Available") :
                                                        bloomMetalText("No disponible", "Unavailable")))
                    }
                }
            } header: {
                Text(bloomMetalText("Capacidades de la API", "API capabilities"))
            } footer: {
                Text(bloomMetalText("La creación del efecto depende también del formato y de la memoria disponible.",
                                    "Effect creation also depends on pixel format and available memory."))
            }
            if !experiment.blocked {
                Section {
                    Picker(bloomMetalText("Prueba", "Test"), selection: $selected) {
                        ForEach(BloomMetal.Effect.allCases, id: \.self) { effect in
                            Text(effect.title).tag(effect)
                        }
                    }
                    Toggle(bloomMetalText("Escena vertical", "Portrait scene"), isOn: $portrait)
                    Button(bloomMetalText("Generar muestra", "Generate sample"), action: run)
                        .disabled(selected == .off || !experiment.device.supports(selected) || phase != .active)
                        .accessibilityIdentifier("bloombox.metal.run")
                    if !experiment.device.supports(selected) {
                        Text(bloomMetalText("Este dispositivo o SDK no admite la prueba elegida.",
                                            "The selected test is unavailable on this device or SDK."))
                    }
                }
                .disabled(experiment.running)
            }
            if experiment.running {
                Button(bloomMetalText("Detener prueba", "Stop test")) { experiment.clear() }
            }
            if !experiment.message.isEmpty { Text(experiment.message) }
            if let sample = experiment.sample {
                Section {
                    Text(selected.title).font(.headline)
                    preview(sample.rgba, sample.width, sample.height)
                    Text(bloomMetalText("Entradas reales: \(sample.real) · Generadas: \(sample.generated)",
                                        "Real inputs: \(sample.real) · Generated: \(sample.generated)"))
                        .font(.footnote.monospacedDigit())
                    Text(selected == .interpolation
                         ? bloomMetalText("Referencia calculada a medio paso", "Rendered midpoint reference")
                         : bloomMetalText("Referencia a resolución de entrada", "Input resolution reference"))
                    preview(sample.reference, sample.referenceWidth, sample.referenceHeight)
                    if let error = sample.midpointError {
                        let value = String(format: "%.2f", error)
                        Text(bloomMetalText("Error absoluto medio RGB respecto al punto medio: \(value) de 255. Revisa también el borde del poste.",
                                            "RGB mean absolute error against the midpoint: \(value) out of 255. Also inspect the post’s edge."))
                            .font(.footnote)
                    }
                }
            }
        }
        .navigationTitle("BloomMetal Lab")
        .onAppear { experiment.inspect() }
        .onChange(of: selected) { _ in experiment.clear() }
        .onChange(of: portrait) { _ in experiment.clear() }
        .onChange(of: phase) { if $0 != .active { experiment.clear() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            experiment.clear()
        }
        .onDisappear { experiment.clear() }
    }

    private func run() {
        experiment.start(selected, portrait: portrait)
    }

    @ViewBuilder private func preview(_ data: Data, _ width: Int, _ height: Int) -> some View {
        if let provider = CGDataProvider(data: data as CFData),
           let space = CGColorSpace(name: CGColorSpace.sRGB),
           let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: width * 4, space: space,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) {
            Image(decorative: image, scale: 1).resizable().interpolation(.none).scaledToFit()
            Text("\(width) × \(height)").font(.caption.monospacedDigit())
        }
    }
}
