import Foundation
import Combine
import CarromEngine

/// Persists aiming settings and app preferences in `UserDefaults`.
///
/// The settings value itself lives in `CarromEngine` so the same clamping/decoding rules are
/// covered by the engine's unit tests.
final class SettingsStore: ObservableObject {

    /// Aiming preferences. Every mutation is sanitised on read and saved immediately.
    @Published var settings: AimSettings {
        didSet {
            guard settings != oldValue else { return }
            save()
        }
    }

    /// Whether subtle haptic feedback accompanies interactions.
    @Published var hapticsEnabled: Bool {
        didSet {
            guard hapticsEnabled != oldValue else { return }
            defaults.set(hapticsEnabled, forKey: Keys.haptics)
        }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let aimSettings = "carrom.aim.settings.v1"
        static let haptics = "carrom.haptics.enabled.v1"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Keys.aimSettings),
           let decoded = try? JSONDecoder().decode(AimSettings.self, from: data) {
            self.settings = decoded.sanitized()
        } else {
            self.settings = AimSettings()
        }
        self.hapticsEnabled = defaults.object(forKey: Keys.haptics) as? Bool ?? true
    }

    /// Restores every aiming preference to its default value.
    func resetAimingSettings() {
        settings = AimSettings()
    }

    /// Restores aiming preferences and app preferences to defaults.
    func resetAll() {
        settings = AimSettings()
        hapticsEnabled = true
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Keys.aimSettings)
    }
}
