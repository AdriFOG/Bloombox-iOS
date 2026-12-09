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
    case home, lights, triggers, vibration, profiles, advanced
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .home: "Inicio"
        case .lights: "Luces"
        case .triggers: "Gatillos"
        case .vibration: "Vibración"
        case .profiles: "Perfiles"
        case .advanced: "Avanzado"
        }
    }
    public var symbol: String {
        switch self {
        case .home: "gamecontroller.fill"
        case .lights: "lightspectrum.horizontal"
        case .triggers: "gamecontroller.fill"
        case .vibration: "waveform"
        case .profiles: "square.stack.3d.up.fill"
        case .advanced: "gearshape"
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
        return profile.sanitized()
    }

    public func sanitized() -> Self {
        var p = self
        func clamp(_ value: Double, _ lower: Double, _ upper: Double, _ fallback: Double) -> Double {
            value.isFinite ? min(max(value, lower), upper) : fallback
        }
        p.red = clamp(red, 0, 1, 0.25)
        p.green = clamp(green, 0, 1, 0.57)
        p.blue = clamp(blue, 0, 1, 1)
        p.secondaryRed = clamp(secondaryRed, 0, 1, 0.98)
        p.secondaryGreen = clamp(secondaryGreen, 0, 1, 0.29)
        p.secondaryBlue = clamp(secondaryBlue, 0, 1, 0.65)
        p.lightBrightness = clamp(lightBrightness, 0, 1, 0.8)
        p.lightSpeed = clamp(lightSpeed, 0.25, 3, 1)
        p.leftStrength = clamp(leftStrength, 0, 1, 0.45)
        p.rightStrength = clamp(rightStrength, 0, 1, 0.45)
        p.leftStart = clamp(leftStart, 0.05, 0.65, 0.25)
        p.rightStart = clamp(rightStart, 0.05, 0.65, 0.25)
        return p
    }

    // The production LiveProcess accepts this exact key naming scheme
    // after BloomBox has selected a game. This demo does NOT launch games.
    public func guestEffectSnapshot() -> [String: Any]? {
        guard let encoded = try? JSONEncoder().encode(sanitized()),
              encoded.count < 16_384,
              let dict = try? JSONSerialization.jsonObject(with: encoded) as? [String: Any] else {
            return nil
        }
        return dict
    }

    public func save() {
        guard let bytes = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(bytes, forKey: Self.demoKey)
    }
}


public struct NikaidoSavedProfile: Codable, Identifiable, Equatable {
    public let id: UUID
    public var name: String
    public var profile: NikaidoStudioProfile

    public init(name: String, profile: NikaidoStudioProfile) {
        id = UUID()
        self.name = String(name.prefix(40))
        self.profile = profile.sanitized()
    }

    private static let storageKey = "NikaidoStudio3D:savedProfiles:v1"

    public static func loadAll() -> [Self] {
        guard let bytes = UserDefaults.standard.data(forKey: storageKey),
              bytes.count < 256_000,
              let profiles = try? JSONDecoder().decode([Self].self, from: bytes)
        else { return [] }
        return profiles.prefix(20).map { saved in
            var copy = saved
            copy.profile = saved.profile.sanitized()
            return copy
        }
    }

    public static func saveAll(_ profiles: [Self]) {
        let safe = Array(profiles.prefix(20))
        guard let bytes = try? JSONEncoder().encode(safe), bytes.count < 256_000 else { return }
        UserDefaults.standard.set(bytes, forKey: storageKey)
    }
}
