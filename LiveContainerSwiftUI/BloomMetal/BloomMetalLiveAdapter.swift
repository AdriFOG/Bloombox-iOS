import SwiftUI
import Combine
import MetalKit
import QuartzCore

/// The only presentation adapter. Its view owns the drawables it instruments.
/// The MTKView draw callback schedules work. It never counts as a presentation.
@MainActor
final class BloomMetalLiveAdapter: NSObject, ObservableObject, MTKViewDelegate {
    enum State: Equatable { case idle, preparing, live, unavailable, interrupted, locked }
    @Published private(set) var state = State.idle
    @Published private(set) var reading: BloomMetalFPS.Reading?
    private(set) var renderer: BloomMetalLiveGPU?
    private(set) var mode = BloomMetalPacer.Mode.native60
    private var meter = BloomMetalFPS()
    private var pacer = BloomMetalPacer(.native60)
    private var session: UUID?
    private var token: UUID?
    private var nextUpdate = 0.0
    private var timeout: Task<Void, Never>?
    private var inFlight = 0
    private weak var surface: MTKView?
    private let gate = BloomMetal.Guard.shared

    var active: Bool { state == .live || state == .preparing }

    func begin(_ selection: BloomMetalPacer.Mode) {
        guard !active else { return }
        guard let owner = gate.begin() else { state = .locked; return }
        token = owner
        state = .preparing
        mode = selection
        pacer = BloomMetalPacer(selection)
        let job = Task.detached(priority: .userInitiated) {
            try BloomMetalLiveGPU(mode: selection)
        }
        Task { [weak self] in
            let result = await job.result
            guard let self, token == owner else { return }
            switch result {
            case .success(let engine):
                guard BloomMetal.Budget.current.allows(.interpolation) else {
                    stop(.interrupted)
                    return
                }
                renderer = engine
                let started = CACurrentMediaTime()
                let id = meter.connect(at: started)
                session = id
                // Release the gate even if the view stops receiving draw callbacks.
                timeout = Task { [weak self] in
                    do { try await Task.sleep(nanoseconds: 30_000_000_000) }
                    catch { return }
                    guard let self, session == id else { return }
                    stop(.interrupted)
                }
                nextUpdate = started + 1.1
                state = .live
            case .failure:
                stop(.unavailable)
            }
        }
    }

    func stop(_ final: State = .idle) {
        timeout?.cancel()
        timeout = nil
        surface?.isPaused = true
        surface?.delegate = nil
        surface = nil
        session = nil
        meter.disconnect()
        inFlight = 0
        renderer = nil
        reading = nil
        if let token { gate.finish(token, success: true) }
        token = nil
        state = final
    }

    func attach(_ view: MTKView) {
        guard state == .live, let renderer else { return }
        view.isPaused = true
        view.device = renderer.device
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: 320, height: 192)
        view.preferredFramesPerSecond = mode.requested
        view.delegate = self
        surface = view
        view.isPaused = false
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard view === surface, let id = session, let renderer, view.window != nil else { return }
        let now = CACurrentMediaTime()
        if now >= nextUpdate {
            guard BloomMetal.Budget.current.allows(.interpolation) else {
                stop(.interrupted)
                return
            }
            let measured = meter.read(at: now)
            if measured != reading { reading = measured }
            nextUpdate = now + 0.5
        }
        guard inFlight < 2 else { return }
        // Work on a copy until we have a drawable. A missed midpoint may be
        // superseded by the next native frame, never credited to the HUD.
        var proposed = pacer
        let action = proposed.next(now)
        guard action != .idle else { return }
        let drawable = action == .prime ? nil : view.currentDrawable
        guard action == .prime || drawable != nil else { return }
        do {
            let work = try renderer.encode(action, at: now, destination: drawable?.texture)
            pacer = proposed
            if case .native(skippedMidpoint: true) = action { meter.skipped(at: now) }
            if work.rendered { meter.simulate(at: now) }
            let cmd = work.command
            var pending: BloomMetalFPS.Ticket?
            if let kind = work.kind, let drawable {
                guard let ticket = meter.submit(kind, at: CACurrentMediaTime(), simulated: work.simulationTime) else {
                    stop(.unavailable)
                    return
                }
                pending = ticket
                drawable.addPresentedHandler { [weak self] shown in
                    let timestamp = shown.presentedTime
                    let received = CACurrentMediaTime()
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.session == id else { return }
                        self.meter.presented(ticket, time: timestamp, received: received)
                    }
                }
                cmd.present(drawable)
            }
            let rendered = work.rendered
            let generated = work.generated
            let issued = pending
            inFlight += 1
            cmd.addCompletedHandler { [weak self] buffer in
                let completed = buffer.status == .completed && buffer.error == nil
                let time = buffer.gpuEndTime
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.session == id else { return }
                    self.inFlight -= 1
                    guard completed else {
                        if let issued {
                            self.meter.presented(issued, time: 0, received: CACurrentMediaTime())
                        }
                        self.stop(.unavailable)
                        return
                    }
                    if rendered {
                        self.meter.completed(id, at: time > 0 ? time : CACurrentMediaTime(), generated: generated)
                    }
                }
            }
            cmd.commit()
        } catch {
            stop(.unavailable)
        }
    }
}

struct BloomMetalLiveSurface: UIViewRepresentable {
    let adapter: BloomMetalLiveAdapter
    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: adapter.renderer?.device)
        adapter.attach(view)
        return view
    }
    func updateUIView(_ view: MTKView, context: Context) {}
    static func dismantleUIView(_ view: MTKView, coordinator: ()) {
        view.isPaused = true
        view.delegate = nil
    }
}
