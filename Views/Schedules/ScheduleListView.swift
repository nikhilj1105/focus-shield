import SwiftUI

struct ScheduleListView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var subscriptions: SubscriptionManager

    @State private var editing: EditorItem?

    private struct EditorItem: Identifiable {
        let schedule: ShieldSchedule
        let isNew: Bool
        var id: UUID { schedule.id }
    }

    private var active: [ShieldSchedule] { appState.schedules.filter(\.isEnabled) }
    private var inactive: [ShieldSchedule] { appState.schedules.filter { !$0.isEnabled } }

    var body: some View {
        NavigationStack {
            List {
                if appState.decision.isStrict {
                    Section {
                        Label(
                            "A strict schedule is running. It and your protections are locked.",
                            systemImage: "lock.fill"
                        )
                        .font(.footnote)
                    }
                }

                section("Active", schedules: active, empty: "No schedules are switched on.")
                section("Inactive", schedules: inactive, empty: "Every schedule is switched on.")

                dailyLimitSection
                protectionSection
            }
            .navigationTitle("Schedules")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editing = EditorItem(schedule: newSchedule(), isNew: true)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add schedule")
                    .disabled(appState.schedules.count >= ShieldSchedule.maximumCount)
                }
            }
            .sheet(item: $editing) { item in
                ScheduleEditorView(schedule: item.schedule, isNew: item.isNew)
                    .appEnvironment(appState)
                    .tint(Theme.accent(for: appState.preferences.mode))
            }
        }
    }

    private func section(_ title: String, schedules: [ShieldSchedule], empty: String) -> some View {
        Section(title) {
            if schedules.isEmpty {
                Text(empty).foregroundStyle(.secondary)
            }
            ForEach(schedules) { schedule in
                row(schedule)
            }
        }
    }

    private func row(_ schedule: ShieldSchedule) -> some View {
        let isLocked = appState.isLocked(schedule)
        let isRunning = appState.decision.activeSchedules.contains { $0.id == schedule.id }

        return HStack(spacing: 12) {
            Button {
                editing = EditorItem(schedule: schedule, isNew: false)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: schedule.kind.symbolName)
                        .foregroundStyle(.tint)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(schedule.name).font(.body.weight(.medium))
                            if schedule.isStrict {
                                Image(systemName: "lock.fill")
                                    .font(.caption)
                                    .accessibilityLabel("Strict")
                            }
                        }
                        Text("\(schedule.timeRangeText) · \(schedule.daysText)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if isRunning {
                            Text("Running now")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tint)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Toggle(
                schedule.name,
                isOn: Binding(
                    get: { schedule.isEnabled },
                    set: { appState.setSchedule(schedule, enabled: $0) }
                )
            )
            .labelsHidden()
            .disabled(isLocked)
        }
        .swipeActions {
            if !isLocked {
                Button(role: .destructive) {
                    appState.delete(schedule)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    private var dailyLimitSection: some View {
        let limit = appState.preferences.dailyLimit

        return Section {
            Toggle(
                "Daily usage limit",
                isOn: Binding(
                    get: { limit.isEnabled },
                    set: { value in
                        var updated = limit
                        updated.isEnabled = value
                        appState.setDailyLimit(updated)
                    }
                )
            )
            if limit.isEnabled {
                Picker(
                    "Allowance",
                    selection: Binding(
                        get: { limit.minutes },
                        set: { value in
                            var updated = limit
                            updated.minutes = value
                            appState.setDailyLimit(updated)
                        }
                    )
                ) {
                    ForEach(DailyLimit.minuteOptions, id: \.self) { minutes in
                        Text(DurationText.short(TimeInterval(minutes * 60))).tag(minutes)
                    }
                }
            }
        } header: {
            Text("Usage threshold")
        } footer: {
            Text("Counts time across all restricted apps. Once used up, they stay locked until midnight.")
        }
        .disabled(appState.decision.isStrict)
    }

    private var protectionSection: some View {
        Section {
            Toggle(
                "Prevent App Removal",
                isOn: Binding(
                    get: { appState.preferences.preventAppRemoval },
                    set: { appState.setPreventAppRemoval($0) }
                )
            )
            .disabled(appState.decision.isStrict && appState.preferences.preventAppRemoval)
            if !subscriptions.hasFullAccess {
                Label("Requires FocusShield Pro", systemImage: "sparkles")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Protection")
        } footer: {
            Text("Stops every app on this device from being deleted, including FocusShield, and requires automatic date and time. It stays on until you turn it off here.")
        }
    }

    private func newSchedule() -> ShieldSchedule {
        ShieldSchedule(
            name: "New Schedule",
            start: TimeOfDay(hour: 13, minute: 0),
            end: TimeOfDay(hour: 15, minute: 0),
            days: Weekday.workWeek,
            isEnabled: subscriptions.hasFullAccess
        )
    }
}

#Preview {
    ScheduleListView()
        .appEnvironment(.preview())
}
