// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

// Keep these raw string identifiers identical to the existing BloomBox profile.
// This module does not access BloomBox's UserDefaults or GameController driver.
public enum NikaidoLightEffect: String, CaseIterable, Codable, Identifiable {
    case fixed, breathe, rainbow, pulse, heartbeat, wave, comet, aurora
    case fire, police, sparkle, sunset
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .fixed: "Fijo"
        case .breathe: "Respira"
        case .rainbow: "Arcoíris"
        case .pulse: "Pulso"
        case .heartbeat: "Latido"
        case .wave: "Ola neón"
        case .comet: "Cometa"
        case .aurora: "Aurora"
        case .fire: "Fuego"
        case .police: "Sirena"
        case .sparkle: "Destellos"
        case .sunset: "Atardecer"
        }
    }
    public var isAnimated: Bool { self != .fixed }
}

public enum NikaidoTriggerEffect: String, CaseIterable, Codable, Identifiable {
    case off, resistance, weapon, vibration, soft, heavy, sniper, bow, recoil, rapid, ramp
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .off: "Apagado"
        case .resistance: "Resistencia"
        case .weapon: "Arma"
        case .vibration: "Vibración"
        case .soft: "Suave"
        case .heavy: "Pesado"
        case .sniper: "Francotirador"
        case .bow: "Arco"
        case .recoil: "Retroceso"
        case .rapid: "Ráfaga"
        case .ramp: "Progresivo"
        }
    }
}

public enum NikaidoStudioSection: String, CaseIterable, Identifiable {
    case home, lights, triggers, profiles
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .home: "Inicio"
        case .lights: "Luces"
        case .triggers: "Gatillos"
        case .profiles: "Perfiles"
        }
    }
    public var symbol: String {
        switch self {
        case .home: "gamecontroller.fill"
        case .lights: "lightspectrum.horizontal"
        case .triggers: "hand.point.up.left.fill"
        case .profiles: "square.stack.3d.up.fill"
        }
    }
}

public struct NikaidoStudioProfile: Codable, Equatable {
    public var red: Double = 0.25
    public var green: Double = 0.57
    public var blue: Double = 1.0
    public var secondaryRed: Double = 0.98
    public var secondaryGreen: Double = 0.29
    public var secondaryBlue: Double = 0.65
    public var lightStyle: NikaidoLightEffect = .rainbow
    public var lightBrightness: Double = 0.8
    public var lightSpeed: Double = 1.0
    public var leftTriggerStyle: NikaidoTriggerEffect = .resistance
    public var rightTriggerStyle: NikaidoTriggerEffect = .weapon
    public var leftStrength: Double = 0.45
    public var rightStrength: Double = 0.45
    public var leftStart: Double = 0.25
    public var rightStart: Double = 0.25

    public init() {}

    // Demo-local persistence. Do not write the installed BloomBox profile store.
    private static let demoKey = "NikaidoStudio3D:demoProfile:v1"
    public static func load() -> Self {
        guard let bytes = UserDefaults.standard.data(forKey: demoKey),
              bytes.count < 16_384,
              let profile = try? JSONDecoder().decode(Self.self, from: bytes)
        else { return .init() }
        return profile
    }
    public func save() {
        guard let bytes = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(bytes, forKey: Self.demoKey)
    }
}
