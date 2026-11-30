import SwiftUI

struct QuickActionGrid: View {
    let emergencyMinutes: Int
    let bedtime: ShieldSchedule
    let selectionSummary: String
    let onEmergency: () -> Void
    let onEmergencyDuration: (Int) -> Void
    let onBedtime: () -> Void
    let onConfigureApps: () -> Void

    private var emergencyDurationText: String {
        DurationText.short(TimeInterval(emergencyMinutes * 60))
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                QuickActionTile(
                    title: "Emergency 1-Tap Lock",
                    subtitle: "Locks for \(emergencyDurationText). Hold to change.",
                    symbol: "bolt.shield.fill",
                    tint: .red,
                    action: onEmergency
                )
                .contextMenu {
                    ForEach(EmergencyLock.durationOptions, id: \.self) { minutes in
                        Button(DurationText.short(TimeInterval(minutes * 60))) {
                            onEmergencyDuration(minutes)
                        }
                    }
                }

                QuickActionTile(
                    title: "Bedtime Routine",
                    subtitle: bedtime.isEnabled ? "On · \(bedtime.timeRangeText)" : "Off · Tap to enable",
                    symbol: "moon.stars.fill",
                    tint: .indigo,
                    action: onBedtime
                )
                .accessibilityAddTraits(bedtime.isEnabled ? .isSelected : [])
            }
            .fixedSize(horizontal: false, vertical: true)

            QuickActionTile(
                title: "Configure Restricted Apps",
                subtitle: selectionSummary,
                symbol: "square.grid.2x2.fill",
                tint: .teal,
                action: onConfigureApps
            )
        }
    }
}

private struct QuickActionTile: View {
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .cardStyle()
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    QuickActionGrid(
        emergencyMinutes: 30,
        bedtime: .bedtime,
        selectionSummary: "3 apps, 1 category",
        onEmergency: {},
        onEmergencyDuration: { _ in },
        onBedtime: {},
        onConfigureApps: {}
    )
    .padding()
    .background(Color(uiColor: .systemGroupedBackground))
}
