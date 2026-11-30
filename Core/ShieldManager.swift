import Foundation
import FamilyControls
import ManagedSettings
import os

/// Abstraction over ManagedSettings so previews and tests can run without entitlements.
protocol ShieldControlling {
    func applyShield(for selection: FamilyActivitySelection, excluding passes: [UnlockPass])
    func clearShield()
    func enableSystemHardening()
    func disableSystemHardening()
}

extension ShieldControlling {
    func applyShield(for selection: FamilyActivitySelection) {
        applyShield(for: selection, excluding: [])
    }
}

/// The only type that writes to `ManagedSettingsStore`. Member of all four targets.
final class ShieldManager: ShieldControlling {
    static let storeName = ManagedSettingsStore.Name("FocusShieldStore")
    /// The system accepts at most this many tokens per shield property.
    static let tokenLimit = 50

    private let store = ManagedSettingsStore(named: ShieldManager.storeName)
    private let logger = Logger(subsystem: "com.focusshield.app", category: "shield")

    func applyShield(for selection: FamilyActivitySelection, excluding passes: [UnlockPass]) {
        var applications = selection.applicationTokens
        var categories = selection.categoryTokens
        var webDomains = selection.webDomainTokens
        var exemptApplications = Set<ApplicationToken>()
        var exemptWebDomains = Set<WebDomainToken>()

        for pass in passes {
            switch pass.target {
            case .all:
                clearShield()
                return
            case .application(let token):
                applications.remove(token)
                exemptApplications.insert(token)
            case .category(let token):
                categories.remove(token)
            case .webDomain(let token):
                webDomains.remove(token)
                exemptWebDomains.insert(token)
            }
        }

        store.shield.applications = applications.isEmpty ? nil : capped(applications, "applications")
        store.shield.applicationCategories = categories.isEmpty
            ? nil
            : .specific(categories, except: exemptApplications)
        store.shield.webDomainCategories = categories.isEmpty
            ? nil
            : .specific(categories, except: exemptWebDomains)
        blockWebDomains(domains: Array(webDomains))
    }

    /// Removes every shield. System hardening is controlled separately.
    func clearShield() {
        store.shield.applications = nil
        store.shield.applicationCategories = nil
        store.shield.webDomains = nil
        store.shield.webDomainCategories = nil
    }

    func blockWebDomains(domains: [WebDomainToken]) {
        store.shield.webDomains = domains.isEmpty ? nil : capped(Set(domains), "web domains")
    }

    /// Blocks app deletion (for *every* app on the device) and manual clock changes,
    /// which would otherwise let someone skip past a schedule.
    func enableSystemHardening() {
        store.application.denyAppRemoval = true
        store.dateAndTime.requireAutomaticDateAndTime = true
    }

    func disableSystemHardening() {
        store.application.denyAppRemoval = nil
        store.dateAndTime.requireAutomaticDateAndTime = nil
    }

    private func capped<Element: Hashable>(_ tokens: Set<Element>, _ label: String) -> Set<Element> {
        guard tokens.count > Self.tokenLimit else { return tokens }
        logger.error("Only \(Self.tokenLimit) \(label, privacy: .public) can be shielded; \(tokens.count) selected.")
        return Set(tokens.prefix(Self.tokenLimit))
    }
}
