// SPDX-License-Identifier: AGPL-3.0-only
// White, faceted DualSense-inspired model. Procedural geometry, no copyrighted mesh.
import SceneKit
import SwiftUI
import QuartzCore

@MainActor
public final class NikaidoSceneController: ObservableObject {
    public let scene = SCNScene()
    public let camera = SCNNode()

    private let model = SCNNode()
    private var lightMaterial = SCNMaterial()
    private var glowNodes: [SCNNode] = []
    private var glowTimer: Timer?
    private var currentProfile = NikaidoStudioProfile()
    private var isFloating = false

    public init() {
        scene.background.contents = UIColor.clear
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 42
        camera.camera?.zNear = 0.05
        camera.camera?.zFar = 70
        camera.position = SCNVector3(0, 0.1, 10.5)
        scene.rootNode.addChildNode(camera)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 400
        ambient.light?.color = UIColor(red: 0.70, green: 0.81, blue: 1, alpha: 1)
        scene.rootNode.addChildNode(ambient)

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .omni
        key.light?.intensity = 1100
        key.position = SCNVector3(-3, 4, 7)
        scene.rootNode.addChildNode(key)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .omni
        fill.light?.intensity = 590
        fill.light?.color = UIColor(red: 0.40, green: 0.68, blue: 1, alpha: 1)
        fill.position = SCNVector3(4, -2, 5)
        scene.rootNode.addChildNode(fill)

        scene.rootNode.addChildNode(model)
        assembleModel()
        apply(currentProfile)
        setFloating(true)
        let timer = Timer(timeInterval: 0.10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.animateLight() }
        }
        RunLoop.main.add(timer, forMode: .common)
        glowTimer = timer
    }

    deinit {
        glowTimer?.invalidate()
    }

    private func material(_ color: UIColor, metallic: CGFloat = 0.04) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = color
        m.specular.contents = UIColor.white.withAlphaComponent(0.26)
        m.lightingModel = .blinn
        m.shininess = 0.18
        m.isDoubleSided = true
        // Nearest-neighbor texture sampling for the retro PS1 look.
        // The current procedural model uses solid colors; this will also
        // cover diffuse maps if we import the optimized GLB in a later build.
        for property in [m.diffuse, m.specular, m.emission, m.normal,
                         m.roughness, m.metalness, m.ambientOcclusion] {
            property.magnificationFilter = .nearest
            property.minificationFilter = .nearest
            property.mipFilter = .none
        }
        return m
    }

    private func add(_ geometry: SCNGeometry, color: UIColor,
                     at position: SCNVector3, name: String? = nil,
                     into parent: SCNNode? = nil) -> SCNNode {
        geometry.materials = [material(color)]
        let node = SCNNode(geometry: geometry)
        node.position = position
        node.name = name
        (parent ?? model).addChildNode(node)
        return node
    }

    private func box(_ w: CGFloat, _ h: CGFloat, _ d: CGFloat, radius: CGFloat,
                     color: UIColor, x: Float, y: Float, z: Float,
                     name: String? = nil) -> SCNNode {
        add(SCNBox(width: w, height: h, length: d, chamferRadius: radius),
            color: color, at: SCNVector3(x, y, z), name: name)
    }

    private func polygon(_ points: [CGPoint], extrusion: CGFloat, chamfer: CGFloat,
                         color: UIColor, z: Float, name: String? = nil) -> SCNNode {
        let path = UIBezierPath()
        guard let first = points.first else { return SCNNode() }
        path.move(to: first)
        for pt in points.dropFirst() { path.addLine(to: pt) }
        path.close()
        let shape = SCNShape(path: path, extrusionDepth: extrusion)
        shape.chamferRadius = chamfer
        return add(shape, color: color, at: SCNVector3(0, 0, z), name: name)
    }

    private func assembleModel() {
        let white = UIColor(red: 0.91, green: 0.93, blue: 0.98, alpha: 1)
        let pale = UIColor(red: 0.79, green: 0.84, blue: 0.93, alpha: 1)
        let dark = UIColor(red: 0.095, green: 0.115, blue: 0.18, alpha: 1)
        let graphite = UIColor(red: 0.15, green: 0.17, blue: 0.25, alpha: 1)
        let button = UIColor(red: 0.22, green: 0.25, blue: 0.34, alpha: 1)

        // The chunky 16-sided silhouette intentionally evokes early PS1 polygons.
        let shell: [CGPoint] = [
            CGPoint(x: -1.22, y: 1.28), CGPoint(x: -1.99, y: 1.36),
            CGPoint(x: -2.49, y: 1.10), CGPoint(x: -2.84, y: 0.54),
            CGPoint(x: -2.99, y: -0.67), CGPoint(x: -2.63, y: -1.57),
            CGPoint(x: -2.18, y: -1.79), CGPoint(x: -1.79, y: -1.51),
            CGPoint(x: -1.56, y: -0.57), CGPoint(x: -1.21, y: -0.36),
            CGPoint(x: 1.21, y: -0.36), CGPoint(x: 1.56, y: -0.57),
            CGPoint(x: 1.79, y: -1.51), CGPoint(x: 2.18, y: -1.79),
            CGPoint(x: 2.63, y: -1.57), CGPoint(x: 2.99, y: -0.67),
            CGPoint(x: 2.84, y: 0.54), CGPoint(x: 2.49, y: 1.10),
            CGPoint(x: 1.99, y: 1.36), CGPoint(x: 1.22, y: 1.28)
        ]
        polygon(shell, extrusion: 0.45, chamfer: 0.11, color: white, z: -0.20, name: "home")

        // Central matte panel with recognizable trapezoidal PlayStation silhouette.
        polygon([
            CGPoint(x: -1.08, y: 1.18), CGPoint(x: 1.08, y: 1.18),
            CGPoint(x: 1.28, y: 0.30), CGPoint(x: 0.82, y: -0.50),
            CGPoint(x: -0.82, y: -0.50), CGPoint(x: -1.28, y: 0.30)
        ], extrusion: 0.065, chamfer: 0.035, color: dark, z: 0.25)
        // Big centered touchpad and dedicated lightbar strips.
        let pad = box(1.45, 0.68, 0.07, radius: 0.06,
                      color: graphite, x: 0, y: 0.77, z: 0.37, name: "lights")
        pad.eulerAngles.z = 0
        lightMaterial = material(.cyan)
        lightMaterial.lightingModel = .constant
        lightMaterial.emission.contents = UIColor.cyan
        for (x, zRot) in [(-0.89 as Float, -0.18 as Float), (0.89, 0.18)] {
            let strip = box(0.10, 0.69, 0.10, radius: 0.035,
                            color: .cyan, x: x, y: 0.76, z: 0.40, name: "lights")
            strip.geometry?.materials = [lightMaterial]
            strip.eulerAngles.z = zRot
            glowNodes.append(strip)
        }

        // Two analogue sticks. 10-sided meshes are deliberately faceted.
        for x in [-0.71 as Float, 0.71] {
            let rim = SCNCylinder(radius: 0.34, height: 0.085)
            rim.radialSegmentCount = 10
            let ring = add(rim, color: pale,
                           at: SCNVector3(x, -0.70, 0.36))
            ring.eulerAngles.x = .pi / 2
            let stick = SCNSphere(radius: 0.255)
            stick.segmentCount = 10
            add(stick, color: graphite,
                at: SCNVector3(x, -0.70, 0.45))
        }

        // Directional cross on the left.
        for (dx, dy) in [(0 as Float, 0.23 as Float), (0, -0.23), (-0.23, 0), (0.23, 0)] {
            box(0.27, 0.27, 0.09, radius: 0.02, color: button,
                x: -1.89 + dx, y: 0.27 + dy, z: 0.30)
        }
        // Face button diamond on the right.
        for (dx, dy) in [(0 as Float, 0.32 as Float), (0, -0.32), (-0.32, 0), (0.32, 0)] {
            let geom = SCNSphere(radius: 0.145)
            geom.segmentCount = 8
            add(geom, color: button, at: SCNVector3(1.89 + dx, 0.27 + dy, 0.35))
        }
        // Speaker notch and console button.
        box(0.44, 0.06, 0.065, radius: 0.015, color: pale,
            x: 0, y: -0.07, z: 0.34)
        let system = SCNSphere(radius: 0.11)
        system.segmentCount = 8
        add(system, color: pale, at: SCNVector3(0, -0.33, 0.36))

        // Raised shoulders plus visible rear L2 / R2 wings for the focus camera.
        for side in [-1 as Float, 1] {
            let x = side * 2.10
            box(1.04, 0.27, 0.48, radius: 0.09, color: pale,
                x: x, y: 1.34, z: -0.30, name: "triggers")
            let trigger = box(0.76, 0.32, 0.57, radius: 0.05,
                              color: dark, x: x, y: 1.56, z: -0.49, name: "triggers")
            trigger.eulerAngles.x = -0.16
        }
    }

    public func apply(_ profile: NikaidoStudioProfile) {
        currentProfile = profile
        animateLight()
    }

    private func animateLight() {
        let p = currentProfile
        let t = Date().timeIntervalSinceReferenceDate * p.lightSpeed
        let wave = (1 + sin(t * 2.2)) / 2
        var rgb = SIMD3<Double>(p.red, p.green, p.blue)
        let secondary = SIMD3<Double>(p.secondaryRed, p.secondaryGreen, p.secondaryBlue)
        var brightness = p.lightBrightness
        func hsv(_ hue: Double) -> SIMD3<Double> {
            let c = UIColor(hue: CGFloat(hue - floor(hue)), saturation: 0.92, brightness: 1, alpha: 1)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            c.getRed(&r, green: &g, blue: &b, alpha: &a)
            return SIMD3(Double(r), Double(g), Double(b))
        }
        switch p.lightStyle {
        case .fixed: break
        case .breathe: brightness *= 0.15 + 0.85 * wave
        case .rainbow: rgb = hsv(t / 9)
        case .pulse: brightness *= 0.18 + 0.82 * pow(wave, 4)
        case .heartbeat:
            let beat = t.truncatingRemainder(dividingBy: 2)
            brightness *= 0.12 + 0.88 * max(exp(-pow((beat - 0.18) * 7, 2)),
                                               0.58 * exp(-pow((beat - 0.54) * 7, 2)))
        case .wave, .comet:
            let factor = p.lightStyle == .comet ? t.truncatingRemainder(dividingBy: 2.8) / 2.8 : wave
            rgb = rgb * (1 - factor) + secondary * factor
            if p.lightStyle == .comet { brightness *= 0.1 + 0.9 * exp(-factor * 5) }
        case .aurora:
            rgb = hsv(0.45 + sin(t / 4) * 0.09) * (1 - wave)
                  + hsv(0.79 + sin(t / 7) * 0.09) * wave
        case .fire:
            rgb = SIMD3(1, 0.08 + 0.49 * wave, 0.02 * wave)
            brightness *= 0.62 + 0.30 * (0.5 + 0.5 * sin(t * 8))
        case .police:
            rgb = sin(t * 3.2) >= 0 ? SIMD3(1, 0.02, 0.04) : SIMD3(0.01, 0.10, 1)
        case .sparkle:
            let v = pow(max(0, sin(t * 5)), 12)
            rgb = rgb * (1 - v) + SIMD3(repeating: v)
        case .sunset:
            rgb = SIMD3(1, 0.26, 0.04) * (1 - wave)
                  + SIMD3(0.54, 0.08, 0.65) * wave
        }
        let c = UIColor(red: CGFloat(min(1, max(0, rgb.x * brightness))),
                        green: CGFloat(min(1, max(0, rgb.y * brightness))),
                        blue: CGFloat(min(1, max(0, rgb.z * brightness))), alpha: 1)
        lightMaterial.diffuse.contents = c
        lightMaterial.emission.contents = c
    }

    public func focus(_ section: NikaidoStudioSection, reducedMotion: Bool) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = reducedMotion ? 0 : 0.65
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        switch section {
        case .home, .profiles, .vibration, .advanced:
            camera.position = SCNVector3(0, 0.10, 7.3)
            model.eulerAngles = SCNVector3(0, 0, 0)
        case .lights:
            // Bring the white controller forward; keep LED strips visible.
            camera.position = SCNVector3(0, 0.38, 6.9)
            model.eulerAngles = SCNVector3(-0.04, 0, 0)
        case .triggers:
            // Tilt towards the upper/rear L2/R2 with a smooth camera move.
            // UI highlights are only visual; the separate bridge owns effects.
            camera.position = SCNVector3(0, 1.33, 6.7)
            model.eulerAngles = SCNVector3(0.82, 0, 0)
        }
        SCNTransaction.commit()
        setFloating(!reducedMotion)
    }

    public func setFloating(_ enabled: Bool) {
        guard isFloating != enabled else { return }
        isFloating = enabled
        model.removeAction(forKey: "nikaido.idle")
        guard enabled else { return }
        let move = SCNAction.moveBy(x: 0, y: 0.065, z: 0, duration: 2.2)
        move.timingMode = .easeInEaseOut
        let back = SCNAction.moveBy(x: 0, y: -0.065, z: 0, duration: 2.2)
        back.timingMode = .easeInEaseOut
        model.runAction(.repeatForever(.sequence([move, back])), forKey: "nikaido.idle")
    }
}

// The same SceneKit viewport can be hosted in the standalone app or BloomBox.
// A touch on the controller's visible lightbar or triggers switches sections.
public struct NikaidoModelView: UIViewRepresentable {
    public let renderer: NikaidoSceneController
    public let onSelect: (NikaidoStudioSection) -> Void

    public init(renderer: NikaidoSceneController,
                onSelect: @escaping (NikaidoStudioSection) -> Void) {
        self.renderer = renderer
        self.onSelect = onSelect
    }

    public func makeCoordinator() -> Coordinator { Coordinator(self) }

    public func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.scene = renderer.scene
        view.pointOfView = renderer.camera
        view.backgroundColor = .clear
        view.isOpaque = false
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false
        view.preferredFramesPerSecond = 30
        // Render ONLY this 3D surface at 1 pixel per logical point.
        // Retina devices otherwise render it at 2x/3x; the rest of
        // SwiftUI (text, tabs, sliders) stays perfectly sharp.
        view.contentScaleFactor = 1.0
        view.layer.contentsScale = 1.0
        // Avoid blurring when iOS scales the lower-resolution surface up.
        view.layer.magnificationFilter = .nearest
        view.layer.minificationFilter = .nearest
        // Permanent retro choice: no AA and no user-facing toggle.
        view.antialiasingMode = .none
        view.isPlaying = true
        view.addGestureRecognizer(UITapGestureRecognizer(
            target: context.coordinator, action: #selector(Coordinator.didTap(_:))
        ))
        return view
    }

    public func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.parent = self
        if uiView.scene !== renderer.scene { uiView.scene = renderer.scene }
    }

    public final class Coordinator: NSObject {
        var parent: NikaidoModelView
        init(_ parent: NikaidoModelView) { self.parent = parent }
        @objc func didTap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? SCNView else { return }
            for hit in view.hitTest(recognizer.location(in: view), options: nil) {
                var node: SCNNode? = hit.node
                while let current = node {
                    switch current.name {
                    case "lights":
                        parent.onSelect(.lights); return
                    case "triggers":
                        parent.onSelect(.triggers); return
                    default: break
                    }
                    node = current.parent
                }
            }
        }
    }
}
