import SwiftUI

/// The giant on/off control and a countdown for whatever is keeping the shield up.
struct StatusHeroCard: View {
    let decision: ShieldDecision
    let mode: FocusMode
    let onToggle: (Bool) -> Void

    private var isOn: Bool { decision.isShielded }

    /// Parents can override emergency and limit locks with the passcode; adults cannot.
    private var isToggleLocked: Bool {
        decision.isStrict
            || (mode == .adultFocus && (decision.hasEmergencyLock || decision.hasDailyLimitLock))
    }

    var body: some View {
        VStack(spacing: 18) {
            Button {
                onToggle(!isOn)
            } label: {
                ZStack {
                    Circle()
                        .fill(isOn ? Theme.accent(for: mode) : Color(uiColor: .tertiarySystemFill))
                        .frame(width: 180, height: 180)
                        .shadow(color: Theme.accent(for: mode).opacity(isOn ? 0.45 : 0), radius: 24)
                    VStack(spacing: 8) {
                        Image(systemName: symbolName)
                            .font(.system(size: 56, weight: .semibold))
                        Text(isOn ? "Shield Active" : "Off")
                            .font(.headline)
                    }
                    .foregroundStyle(isOn ? Color.white : Color.secondary)
                }
            }
            .buttonStyle(.plain)
            .disabled(isToggleLocked)
            .animation(.easeInOut(duration: 0.25), value: isOn)
            .accessibilityLabel("Shield")
            .accessibilityValue(isOn ? "Active" : "Off")

            if let reason = decision.primaryReason {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(pillText(for: reason, now: context.date))
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Theme.accent(for: mode).opacity(0.15), in: Capsule())
                }
            }

            Text(caption)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 6)
        .cardStyle()
    }

    private var symbolName: String {
        if isToggleLocked { return "lock.shield.fill" }
        return isOn ? "checkmark.shield.fill" : "shield.slash"
    }

    private func pillText(for reason: ShieldReason, now: Date) -> String {
        switch reason {
        case .emergency(let endsAt):
            return "Emergency Lock — \(DurationText.short(endsAt.timeIntervalSince(now))) left"
        case .dailyLimit:
            return "Daily limit reached — until midnight"
        case .schedule(let schedule, let endsAt):
            let name = schedule.kind == .deepWork ? "Deep Work" : schedule.name
            return "\(name) Active — \(DurationText.short(endsAt.timeIntervalSince(now))) left"
        case .manual:
            return "Manual shield on"
        }
    }

    private var caption: String {
        if !decision.passes.isEmpty {
            let count = decision.passes.count
            return "\(count) temporary unlock\(count == 1 ? "" : "s") active."
        }
        if decision.isStrict { return "Strict mode: this cannot be paused until it ends." }
        if isToggleLocked { return "You committed to this one. It ends on its own." }
        return isOn ? "Tap to turn off." : "Tap to shield your restricted apps."
    }
}

#Preview {
    VStack {
        StatusHeroCard(
            decision: ShieldDecision(reasons: [
                .schedule(.deepWork, endsAt: Date().addingTimeInterval(6_300))
            ]),
            mode: .adultFocus
        ) { _ in }
        StatusHeroCard(decision: .off, mode: .parentalControl) { _ in }
    }
    .padding()
}
