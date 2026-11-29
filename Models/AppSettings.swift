import Foundation
import Observation

@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    private enum Keys {
        static let historyLimit = "pouch.historyLimit"
        static let ignorePasswordManagers = "pouch.ignorePasswordManagers"
        static let excludedBundleIDs = "pouch.excludedBundleIDs"
        static let hasPromptedAccessibility = "pouch.hasPromptedAccessibility"
    }

    private let defaults: UserDefaults

    var historyLimit: Int {
        didSet {
            let clamped = min(max(historyLimit, 10), 100)
            if clamped != historyLimit {
                historyLimit = clamped
                return
            }
            defaults.set(historyLimit, forKey: Keys.historyLimit)
            onHistoryLimitChanged?(historyLimit)
        }
    }

    var ignorePasswordManagers: Bool {
        didSet {
            defaults.set(ignorePasswordManagers, forKey: Keys.ignorePasswordManagers)
        }
    }

    var excludedBundleIDs: [String] {
        didSet {
            defaults.set(excludedBundleIDs, forKey: Keys.excludedBundleIDs)
            onExcludedBundleIDsChanged?(excludedBundleIDs)
        }
    }

    var hasPromptedAccessibility: Bool {
        get { defaults.bool(forKey: Keys.hasPromptedAccessibility) }
        set { defaults.set(newValue, forKey: Keys.hasPromptedAccessibility) }
    }

    var onHistoryLimitChanged: ((Int) -> Void)?
    var onExcludedBundleIDsChanged: (([String]) -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let storedLimit = defaults.object(forKey: Keys.historyLimit) as? Int ?? 25
        self.historyLimit = min(max(storedLimit, 10), 100)

        if defaults.object(forKey: Keys.ignorePasswordManagers) == nil {
            self.ignorePasswordManagers = true
        } else {
            self.ignorePasswordManagers = defaults.bool(forKey: Keys.ignorePasswordManagers)
        }

        self.excludedBundleIDs = defaults.stringArray(forKey: Keys.excludedBundleIDs) ?? []
    }

    func addExcludedBundleID(_ bundleID: String) {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !excludedBundleIDs.contains(trimmed) else { return }
        excludedBundleIDs.append(trimmed)
    }

    func removeExcludedBundleID(_ bundleID: String) {
        excludedBundleIDs.removeAll { $0 == bundleID }
    }
}
