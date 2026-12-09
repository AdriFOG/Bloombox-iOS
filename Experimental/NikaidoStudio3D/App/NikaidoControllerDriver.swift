// SPDX-License-Identifier: AGPL-3.0-only
// Standalone-only hardware adapter. The BloomBox host / LiveProcess own
// controller effects when the shared UI is embedded in BloomBox.
import Foundation
import GameController
import UIKit
import Combine
import NikaidoKit

@MainActor
public final class NikaidoControllerDriver: ObservableObject {
    @Published public private(set) var connected = false
    @Published public private(set) var dualSense = false
    @Published public private(set) var supportsLight = false
    @Published public private(set) var battery = "—"
    @Published public private(set) var name = "Sin DualSense"
    @Published public private(set) var active = false
    @Published public private(set) var status = "Conecta tu DualSense desde Bluetooth"

    private var device: GCController?
    private var originalLight: GCColor?
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var profile = NikaidoStudioProfile()
    private var ticks = 0
    private var foreground = true
    private var started = false

    public init() {}

    public func start() {
        guard !started else { return }
        started = true
        foreground = UIApplication.shared.applicationState != .background
        let center = NotificationCenter.default
        for event in [
            Notification.Name.GCControllerDidConnect,
            .GCControllerDidDisconnect,
            UIApplication.didBecomeActiveNotification,
            UIApplication.didEnterBackgroundNotification
        ] {
            let token = center.addObserver(forName: event, object: nil, queue: .main) { [weak self] notification in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if notification.name == UIApplication.didEnterBackgroundNotification {
                        self.foreground = false
                        // Do not reset a controller that another foreground app
                        // (including BloomBox's LiveProcess) may take ownership of.
                        self.stopTimer()
                        return
                    }
                    if notification.name == UIApplication.didBecomeActiveNotification {
                        self.foreground = true
                        self.refresh()
                        self.restartTimer()
                        return
                    }
                    self.refresh()
                    self.restartTimer()
                }
            }
            observers.append(token)
        }
        refresh()
    }

    public func close() {
        stopTimer()
        let center = NotificationCenter.default
        for observer in observers { center.removeObserver(observer) }
        observers.removeAll()
        started = false
        active = false
        // No setModeOff here: a hosted guest could have taken the controller.
        device = nil
        originalLight = nil
    }

    public func setProfile(_ newProfile: NikaidoStudioProfile) {
        profile = newProfile
        guard active && foreground && device != nil else { return }
        writeLight()
        writeTriggers()
    }

    public func toggleActive() {
        if active {
            deactivate()
        } else {
            activate()
        }
    }

    public func activate() {
        refresh()
        guard foreground, dualSense, device != nil else {
            status = "Conecta un DualSense real para activar efectos"
            return
        }
        active = true
        ticks = 0
        if let light = device?.light { originalLight = light.color }
        writeTriggers()
        writeLight()
        restartTimer()
        status = "Efectos activos en el DualSense"
    }

    public func deactivate() {
        stopTimer()
        guard active else { return }
        active = false
        // Only explicit 'Desactivar' clears effects; never clear on a
        // scene/background change or when another app may own the device.
        if let dual = device?.extendedGamepad as? GCDualSenseGamepad {
            dual.leftTrigger.setModeOff()
            dual.rightTrigger.setModeOff()
        }
        if let originalLight { device?.light?.color = originalLight }
        originalLight = nil
        status = connected ? "Efectos desactivados" : "Sin DualSense conectado"
    }

    public func refresh() {
        let candidate = GCController.controllers().first(where: {
            $0.extendedGamepad is GCDualSenseGamepad
        })
        let hadDevice = device != nil
        if let candidate {
            let changed = device !== candidate
            device = candidate
            connected = true
            dualSense = true
            supportsLight = candidate.light != nil
            name = candidate.vendorName ?? "DualSense"
            if let level = candidate.battery?.batteryLevel, level.isFinite,
               level >= 0 && level <= 1 {
                battery = "\(Int((level * 100).rounded())) %"
            } else { battery = "—" }
            if changed && active && foreground {
                originalLight = candidate.light?.color
                writeTriggers()
                writeLight()
            }
            if active && foreground { status = "Efectos activos en el DualSense" }
            else if !active { status = "Conectado · Toca Activar" }
        } else if hadDevice || connected {
            // Do not send setModeOff to a stale wrapper on real disconnect.
            device = nil
            originalLight = nil
            connected = false
            dualSense = false
            supportsLight = false
            name = "Sin DualSense"
            battery = "—"
            status = "DualSense desconectado · Esperando reconexión"
            stopTimer()
            // Keep active=true so reconnection restores this same profile.
        } else {
            connected = false
            dualSense = false
            supportsLight = false
            name = "Sin DualSense"
            battery = "—"
            if !active { status = "Conecta tu DualSense desde Bluetooth" }
        }
    }

    private func restartTimer() {
        stopTimer()
        guard foreground, active, device != nil else { return }
        let timer = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard active, foreground else { return }
        ticks += 1
        // The GameController wrapper may change after Bluetooth re-pairing.
        // Never keep writing to a stale controller instance.
        if ticks % 8 == 0 {
            refresh()
            if device == nil { return }
        }
        guard device != nil else { return }
        if profile.lightStyle.isAnimated || ticks % 4 == 0 { writeLight() }
        if ticks % 5 == 0 { writeTriggers() }
    }

    private func bounded(_ value: Double, _ minValue: Double, _ maxValue: Double, fallback: Double) -> Double {
        value.isFinite ? min(max(value, minValue), maxValue) : fallback
    }

    private func writeTriggers() {
        guard active, foreground,
              let pad = device?.extendedGamepad as? GCDualSenseGamepad else { return }
        writeTrigger(pad.leftTrigger, effect: profile.leftTriggerStyle,
                     strength: profile.leftStrength, start: profile.leftStart)
        writeTrigger(pad.rightTrigger, effect: profile.rightTriggerStyle,
                     strength: profile.rightStrength, start: profile.rightStart)
    }

    private func writeTrigger(_ trigger: GCDualSenseAdaptiveTrigger,
                              effect: NikaidoTriggerEffect,
                              strength: Double, start: Double) {
        let force = Float(bounded(strength, 0, 1, fallback: 0))
        let begin = Float(bounded(start, 0.05, 0.65, fallback: 0.25))
        if force <= 0 || effect == .off {
            trigger.setModeOff()
            return
        }
        switch effect {
        case .off:
            trigger.setModeOff()
        case .resistance:
            trigger.setModeFeedbackWithStartPosition(begin, resistiveStrength: force)
        case .soft:
            trigger.setModeFeedbackWithStartPosition(begin, resistiveStrength: force * 0.35)
        case .heavy:
            trigger.setModeFeedbackWithStartPosition(begin, resistiveStrength: min(1, force * 1.25))
        case .weapon:
            trigger.setModeWeaponWithStartPosition(begin, endPosition: 0.84, resistiveStrength: force)
        case .sniper:
            trigger.setModeWeaponWithStartPosition(0.58, endPosition: 0.92, resistiveStrength: force)
        case .bow:
            trigger.setModeSlopeFeedback(startPosition: begin, endPosition: 0.96,
                                         startStrength: force * 0.2, endStrength: force)
        case .ramp:
            trigger.setModeSlopeFeedback(startPosition: begin, endPosition: 0.9,
                                         startStrength: 0, endStrength: force)
        case .vibration:
            trigger.setModeVibrationWithStartPosition(begin, amplitude: force, frequency: 0.22)
        case .recoil:
            trigger.setModeVibrationWithStartPosition(begin, amplitude: force, frequency: 0.62)
        case .rapid:
            trigger.setModeVibrationWithStartPosition(begin, amplitude: force, frequency: 0.88)
        }
    }

    private func writeLight() {
        guard active, foreground, let light = device?.light else { return }
        let time = Date().timeIntervalSinceReferenceDate
        let rgb = NikaidoLightCalculator.rgb(profile: profile, time: time)
        light.color = GCColor(red: Float(rgb.r), green: Float(rgb.g), blue: Float(rgb.b))
    }
}

// Same color recipes as BloomBoxNikaidoController.swift / LiveProcess.
// This pure calculator can also drive the 3D light preview.
public enum NikaidoLightCalculator {
    public static func rgb(profile p: NikaidoStudioProfile, time: Double) -> (r: Double, g: Double, b: Double) {
        func clamp(_ v: Double, _ fallback: Double = 0) -> Double {
            v.isFinite ? min(max(v, 0), 1) : fallback
        }
        func hsv(_ h: Double) -> (Double, Double, Double) {
            let ui = UIColor(hue: CGFloat(h - floor(h)), saturation: 0.95, brightness: 1, alpha: 1)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            ui.getRed(&r, green: &g, blue: &b, alpha: &a)
            return (Double(r), Double(g), Double(b))
        }
        let t = time * (p.lightSpeed.isFinite ? min(max(p.lightSpeed, 0.25), 3) : 1)
        let wave = 0.5 + 0.5 * sin(t * 2.2)
        var r = clamp(p.red, 0.25), g = clamp(p.green, 0.57), b = clamp(p.blue, 1)
        var brightness = clamp(p.lightBrightness, 0.8)
        let sr = clamp(p.secondaryRed, 0.98), sg = clamp(p.secondaryGreen, 0.29), sb = clamp(p.secondaryBlue, 0.65)
        func blend(_ factor: Double) {
            r = r * (1 - factor) + sr * factor
            g = g * (1 - factor) + sg * factor
            b = b * (1 - factor) + sb * factor
        }
        switch p.lightStyle {
        case .fixed: break
        case .breathe:
            brightness *= 0.15 + 0.85 * wave
        case .rainbow:
            (r, g, b) = hsv(t / 9)
        case .pulse:
            brightness *= 0.18 + 0.82 * pow(wave, 4)
        case .heartbeat:
            let beat = t.truncatingRemainder(dividingBy: 2)
            brightness *= 0.12 + 0.88 * max(exp(-pow((beat - 0.18) * 7, 2)),
                                               0.58 * exp(-pow((beat - 0.54) * 7, 2)))
        case .wave:
            blend(wave)
        case .comet:
            let phase = t.truncatingRemainder(dividingBy: 2.8) / 2.8
            brightness *= 0.1 + 0.9 * exp(-phase * 5)
            blend(phase)
        case .aurora:
            let c1 = hsv(0.45 + sin(t / 4) * 0.09)
            let c2 = hsv(0.79 + sin(t / 7) * 0.09)
            r = c1.0 * (1 - wave) + c2.0 * wave
            g = c1.1 * (1 - wave) + c2.1 * wave
            b = c1.2 * (1 - wave) + c2.2 * wave
        case .fire:
            r = 1
            g = 0.08 + 0.49 * wave
            b = 0.02 * wave
            brightness *= 0.62 + 0.3 * (0.5 + 0.5 * sin(t * 8))
        case .police:
            (r, g, b) = sin(t * 3.2) >= 0 ? (1, 0.02, 0.04) : (0.01, 0.1, 1)
        case .sparkle:
            let v = pow(max(0, sin(t * 5)), 12)
            r = r * (1 - v) + v; g = g * (1 - v) + v; b = b * (1 - v) + v
        case .sunset:
            r = 1 * (1 - wave) + 0.54 * wave
            g = 0.26 * (1 - wave) + 0.08 * wave
            b = 0.04 * (1 - wave) + 0.65 * wave
        }
        return (clamp(r * brightness), clamp(g * brightness), clamp(b * brightness))
    }
}
