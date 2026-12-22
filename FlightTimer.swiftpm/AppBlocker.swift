import SwiftUI
import FamilyControls
import ManagedSettings

/// Blocks chosen apps and websites during a flight using Apple's Screen Time frameworks.
///
/// Needs the Family Controls capability (entitlement `com.apple.developer.family-controls`).
/// Apps built with Xcode can add it; Swift Playgrounds can't, so there authorization fails and
/// the app falls back to counting every time you leave it mid-flight.
@MainActor
@Observable
final class AppBlocker {
    enum Status: Equatable {
        case notAsked, approved, denied
    }

    private(set) var status: Status
    private(set) var lastError: String?
    /// The apps, categories and websites to block. Saved between launches.
    var selection: FamilyActivitySelection {
        didSet { saveSelection() }
    }
    /// Remembered between launches, because the block itself outlives the app.
    private(set) var isShielding = UserDefaults.standard.bool(forKey: "appsShielded") {
        didSet { UserDefaults.standard.set(isShielding, forKey: "appsShielded") }
    }

    /// Created on first use only, so nothing touches ManagedSettings unless access was approved.
    @ObservationIgnored private lazy var store = ManagedSettingsStore()
    private static let selectionKey = "blockedAppsSelection"

    init() {
        switch AuthorizationCenter.shared.authorizationStatus {
        case .approved: status = .approved
        case .denied: status = .denied
        default: status = .notAsked
        }
        if let data = UserDefaults.standard.data(forKey: Self.selectionKey),
           let saved = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) {
            selection = saved
        } else {
            selection = FamilyActivitySelection()
        }
    }

    var hasSelection: Bool {
        !selection.applicationTokens.isEmpty || !selection.categoryTokens.isEmpty || !selection.webDomainTokens.isEmpty
    }

    /// Number of apps, categories and sites chosen.
    var selectionCount: Int {
        selection.applicationTokens.count + selection.categoryTokens.count + selection.webDomainTokens.count
    }

    /// Asks for Screen Time permission. Returns true if blocking can be used.
    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            status = .approved
            lastError = nil
            return true
        } catch {
            status = .denied
            lastError = error.localizedDescription
            return false
        }
    }

    /// Starts blocking the selected apps (if allowed and something is selected).
    func startBlocking() {
        guard status == .approved, hasSelection else { return }
        store.shield.applications = selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
        store.shield.applicationCategories = selection.categoryTokens.isEmpty
            ? nil : .specific(selection.categoryTokens, except: Set<ApplicationToken>())
        store.shield.webDomains = selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
        isShielding = true
    }

    /// Lifts every block.
    func stopBlocking() {
        // Without approval nothing was ever shielded; don't touch ManagedSettings at all.
        guard isShielding || status == .approved else { return }
        store.clearAllSettings()
        isShielding = false
    }

    private func saveSelection() {
        if let data = try? JSONEncoder().encode(selection) {
            UserDefaults.standard.set(data, forKey: Self.selectionKey)
        }
    }
}
