import Foundation

// Host-only preferences. No grants, paths to executables, remote actions or guest writes.
enum BloomMetal {
    enum Effect: String, CaseIterable, Codable, Sendable {
        case off, nearest, linear, sharp, spatial, temporal, interpolation
    }

    enum Adapter: Equatable {
        case none, retroArchGuide, ownScene

        static func guest(bundleID: String, schemes: [String], visible: Bool) -> Self {
            guard visible, bundleID.lowercased() == "com.libretro.retroarchios11",
                  schemes.contains("retroarch") else { return .none }
            // This identifies a guide, never a texture owner or the active video driver.
            return .retroArchGuide
        }
    }

    struct Scope: Equatable {
        let profile, installation, bundle, version, container: String
        let installed: Date?

        var key: String? {
            let fields = [profile, installation, bundle, version, container]
            guard fields.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 512 }) else { return nil }
            let revision = installed.map { String($0.timeIntervalSinceReferenceDate.bitPattern) } ?? "-"
            guard let bytes = try? JSONEncoder().encode(fields + [revision]) else { return nil }
            return "BloomMetal.v1.profile." + bytes.base64EncodedString()
        }
    }

    enum RetroPreset: String, CaseIterable, Codable {
        case original, integer, smooth, slang
    }

    struct Profile: Codable, Equatable {
        var preview: Effect = .off
        var preset: RetroPreset = .original

        static func read(_ scope: Scope, in defaults: UserDefaults) -> Profile {
            guard let key = scope.key, let data = defaults.data(forKey: key), data.count <= 512,
                  let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
            return value
        }

        func save(_ scope: Scope, in defaults: UserDefaults) {
            guard let key = scope.key else { return }
            if self == Self() {
                defaults.removeObject(forKey: key)
            } else if let data = try? JSONEncoder().encode(self) {
                defaults.set(data, forKey: key)
            }
        }
    }

    struct Device: Sendable {
        var metal = false
        var spatial = false
        var temporal = false
        var interpolation = false

        func supports(_ effect: Effect) -> Bool {
            if effect == .off { return true }
            guard metal else { return false }
            switch effect {
            case .spatial: return spatial
            case .temporal: return temporal
            case .interpolation: return interpolation
            default: return true
            }
        }
    }

    struct Budget {
        let hot, lowPower, memoryPressure: Bool
        func allows(_ effect: Effect) -> Bool {
            guard !hot, !memoryPressure else { return false }
            return !lowPower || [.nearest, .linear].contains(effect)
        }
    }

    enum Plan: Equatable {
        case bypass, guide(RetroPreset), render(Effect)

        static func resolve(adapter: Adapter, profile: Profile, device: Device,
                            budget: Budget, recovering: Bool) -> Self {
            if adapter == .retroArchGuide && profile.preset != .original { return .guide(profile.preset) }
            guard adapter == .ownScene, !recovering, profile.preview != .off,
                  budget.allows(profile.preview), device.supports(profile.preview) else { return .bypass }
            return .render(profile.preview)
        }
    }

    // One owner across windows. A failed or interrupted experiment requires explicit rearming.
    // This marker can never prevent a normal app launch.
    @MainActor final class Guard {
        static let shared = Guard(defaults: .standard)
        private static let marker = "BloomMetal.v1.lab.pending"
        private let defaults: UserDefaults
        private var owner: UUID?
        init(defaults: UserDefaults) { self.defaults = defaults }
        var blocked: Bool { defaults.object(forKey: Self.marker) != nil }
        var busy: Bool { owner != nil }

        func begin() -> UUID? {
            guard !blocked, !busy else { return nil }
            let id = UUID()
            owner = id
            defaults.set(true, forKey: Self.marker)
            return id
        }

        func finish(_ id: UUID, success: Bool) {
            guard id == owner else { return }
            owner = nil
            if success { defaults.removeObject(forKey: Self.marker) }
        }

        func rearm() {
            if !busy { defaults.removeObject(forKey: Self.marker) }
        }
    }
}
