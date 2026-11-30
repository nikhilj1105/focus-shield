import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Draws the system shield. The system offers a fixed template (icon, two text lines,
/// two buttons) and redraws it only when asked, so there is no live animation: the
/// breathing countdown refreshes each time a button is pressed.
///
/// This extension only reads shared state. All writes happen in the action extension.
final class ShieldConfigurationExtension: ShieldConfigurationDataSource {
    private let engine = ShieldEngine.live()

    override func configuration(shielding application: Application) -> ShieldConfiguration {
        makeConfiguration(
            name: application.localizedDisplayName,
            candidates: [application.token.map(ShieldTarget.application)]
        )
    }

    override func configuration(
        shielding application: Application,
        in category: ActivityCategory
    ) -> ShieldConfiguration {
        makeConfiguration(
            name: application.localizedDisplayName ?? category.localizedDisplayName,
            candidates: [
                application.token.map(ShieldTarget.application),
                category.token.map(ShieldTarget.category)
            ]
        )
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        makeConfiguration(
            name: webDomain.domain,
            candidates: [webDomain.token.map(ShieldTarget.webDomain)]
        )
    }

    override func configuration(
        shielding webDomain: WebDomain,
        in category: ActivityCategory
    ) -> ShieldConfiguration {
        makeConfiguration(
            name: webDomain.domain ?? category.localizedDisplayName,
            candidates: [
                webDomain.token.map(ShieldTarget.webDomain),
                category.token.map(ShieldTarget.category)
            ]
        )
    }

    // MARK: - Layout

    private struct Palette {
        let background: UIColor
        let accent: UIColor
        let buttonText: UIColor

        static let adult = Palette(
            background: UIColor(red: 0.05, green: 0.06, blue: 0.12, alpha: 1),
            accent: UIColor(red: 0.47, green: 0.55, blue: 1.00, alpha: 1),
            buttonText: .white
        )
        static let parental = Palette(
            background: UIColor(red: 0.20, green: 0.12, blue: 0.01, alpha: 1),
            accent: UIColor(red: 0.98, green: 0.70, blue: 0.12, alpha: 1),
            buttonText: .black
        )
    }

    private func makeConfiguration(name: String?, candidates: [ShieldTarget?]) -> ShieldConfiguration {
        let now = Date()
        let preferences = engine.storage.preferences
        let decision = engine.decision(at: now)
        let state = ShieldScreenState.resolve(
            preferences: preferences,
            decision: decision,
            candidates: candidates.compactMap { $0 },
            session: engine.storage.breathingSession,
            request: engine.storage.unlockRequest,
            now: now
        )
        let isParental = preferences.mode == .parentalControl
        let palette = isParental ? Palette.parental : Palette.adult
        let appName = name ?? "this"

        switch state {
        case .locked:
            return shield(
                palette,
                icon: symbol("lock.fill", palette),
                title: lockedTitle(decision),
                subtitle: isParental
                    ? "\(lockedTitle(decision)). Device locked by Parent."
                    : "You asked FocusShield to hold the line until this ends.",
                primary: "Close App",
                secondary: nil
            )

        case .breatheIntro:
            return shield(
                palette,
                icon: ring(progress: 0, label: "15", palette),
                title: "Pause for a moment",
                subtitle: "Take a deep breath. Do you really need to open this right now?",
                primary: "Breathe (15s)",
                secondary: "Close App"
            )

        case .breathing(let remaining):
            let progress = 1 - CGFloat(remaining) / CGFloat(BreathingSession.duration)
            return shield(
                palette,
                icon: ring(progress: progress, label: "\(remaining)", palette),
                title: "Breathe in… and out",
                subtitle: "About \(remaining) seconds to go. Tap Continue when you are ready.",
                primary: "Continue",
                secondary: "Close App"
            )

        case .breathingComplete:
            return shield(
                palette,
                icon: ring(progress: 1, label: "✓", palette),
                title: "Well done",
                subtitle: "Still need \(appName)? You can have 5 minutes.",
                primary: "Unlock for 5 Minutes",
                secondary: "Close App"
            )

        case .challengeIntro(let level):
            return shield(
                palette,
                icon: symbol(level.symbolName, palette),
                title: "Pause for a moment",
                subtitle: "Do you really need to open this right now? Complete your \(level.title.lowercased()) in FocusShield to continue.",
                primary: "Start Challenge",
                secondary: "Close App"
            )

        case .awaitingChallenge:
            return shield(
                palette,
                icon: symbol("bell.badge.fill", palette),
                title: "Continue in FocusShield",
                subtitle: "Tap the notification, or open FocusShield from your Home Screen.",
                primary: "Send Notification Again",
                secondary: "Close App"
            )

        case .parentLocked:
            return shield(
                palette,
                icon: symbol(parentSymbol(decision), palette),
                title: lockedTitle(decision),
                subtitle: "\(lockedTitle(decision)). Device locked by Parent.",
                primary: "Enter Parent PIN",
                secondary: "Close App"
            )

        case .awaitingParent:
            return shield(
                palette,
                icon: symbol("bell.badge.fill", palette),
                title: "Hand the device to a parent",
                subtitle: "Tap the notification, or open FocusShield, to enter the parent PIN.",
                primary: "Send Notification Again",
                secondary: "Close App"
            )
        }
    }

    private func lockedTitle(_ decision: ShieldDecision) -> String {
        switch decision.primaryReason {
        case .emergency: return "Emergency Lock Active"
        case .dailyLimit: return "Daily Limit Reached"
        case .schedule(let schedule, _):
            return schedule.kind == .bedtime ? "Bedtime Mode Active" : "\(schedule.name) Active"
        case .manual, .none: return "Shield Active"
        }
    }

    private func parentSymbol(_ decision: ShieldDecision) -> String {
        if case .schedule(let schedule, _) = decision.primaryReason {
            return schedule.kind.symbolName
        }
        return "lock.shield.fill"
    }

    private func shield(
        _ palette: Palette,
        icon: UIImage?,
        title: String,
        subtitle: String,
        primary: String,
        secondary: String?
    ) -> ShieldConfiguration {
        ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: palette.background.withAlphaComponent(0.92),
            icon: icon,
            title: ShieldConfiguration.Label(text: title, color: .white),
            subtitle: ShieldConfiguration.Label(text: subtitle, color: UIColor.white.withAlphaComponent(0.8)),
            primaryButtonLabel: ShieldConfiguration.Label(text: primary, color: palette.buttonText),
            primaryButtonBackgroundColor: palette.accent,
            secondaryButtonLabel: secondary.map { ShieldConfiguration.Label(text: $0, color: palette.accent) }
        )
    }

    // MARK: - Artwork

    private func symbol(_ name: String, _ palette: Palette) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 72, weight: .regular))?
            .withTintColor(palette.accent, renderingMode: .alwaysOriginal)
    }

    /// The circular breathing timer.
    private func ring(progress: CGFloat, label: String, _ palette: Palette) -> UIImage {
        let size = CGSize(width: 120, height: 120)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius: CGFloat = 52

            let track = UIBezierPath(
                arcCenter: center, radius: radius,
                startAngle: 0, endAngle: 2 * .pi, clockwise: true
            )
            track.lineWidth = 8
            palette.accent.withAlphaComponent(0.25).setStroke()
            track.stroke()

            if progress > 0 {
                let arc = UIBezierPath(
                    arcCenter: center, radius: radius,
                    startAngle: -.pi / 2,
                    endAngle: -.pi / 2 + 2 * .pi * min(progress, 1),
                    clockwise: true
                )
                arc.lineWidth = 8
                arc.lineCapStyle = .round
                palette.accent.setStroke()
                arc.stroke()
            }

            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 36, weight: .semibold),
                .foregroundColor: UIColor.white
            ]
            let text = label as NSString
            let textSize = text.size(withAttributes: attributes)
            text.draw(
                at: CGPoint(x: center.x - textSize.width / 2, y: center.y - textSize.height / 2),
                withAttributes: attributes
            )
        }
    }
}
