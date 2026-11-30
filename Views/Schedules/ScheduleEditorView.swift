import SwiftUI

struct ScheduleEditorView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @Environment(\.dismiss) private var dismiss

    @State private var draft: ShieldSchedule
    @State private var errorMessage: String?
    private let isNew: Bool

    /// A fixed day for the time pickers, away from any daylight-saving transition.
    private static let referenceDay = Date(timeIntervalSinceReferenceDate: 86_400)

    init(schedule: ShieldSchedule, isNew: Bool) {
        _draft = State(initialValue: schedule)
        self.isNew = isNew
    }

    private var isLocked: Bool { appState.isLocked(draft) }

    var body: some View {
        NavigationStack {
            Form {
                if isLocked {
                    Section {
                        Label("This strict schedule is running and cannot be changed.", systemImage: "lock.fill")
                    }
                }

                Group {
                    Section("Name") {
                        TextField("Name", text: $draft.name)
                    }

                    Section {
                        DatePicker("Starts", selection: time(\.start), displayedComponents: .hourAndMinute)
                        DatePicker("Ends", selection: time(\.end), displayedComponents: .hourAndMinute)
                    } header: {
                        Text("Time")
                    } footer: {
                        Text(timeFooter)
                    }

                    Section("Repeat") {
                        WeekdaySelector(selection: $draft.days)
                    }

                    Section {
                        Toggle("Enabled", isOn: $draft.isEnabled)
                        Toggle("Strict Mode", isOn: $draft.isStrict)
                            .disabled(!subscriptions.hasFullAccess && !draft.isStrict)
                    } footer: {
                        Text(subscriptions.hasFullAccess
                             ? "While a strict schedule is running it cannot be edited, paused or unlocked, even with the parent passcode."
                             : "Strict Mode requires FocusShield Pro.")
                    }

                    if !isNew {
                        Section {
                            Button("Delete Schedule", role: .destructive) {
                                appState.delete(draft)
                                dismiss()
                            }
                        }
                    }
                }
                .disabled(isLocked)

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(isNew ? "New Schedule" : "Edit Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(isLocked || draft.validationError != nil)
                }
            }
        }
    }

    private var timeFooter: String {
        if let problem = draft.validationError { return problem }
        let duration = DurationText.short(TimeInterval(draft.durationMinutes * 60))
        return draft.crossesMidnight ? "\(duration) · ends the next day" : duration
    }

    private func time(_ keyPath: WritableKeyPath<ShieldSchedule, TimeOfDay>) -> Binding<Date> {
        Binding(
            get: { draft[keyPath: keyPath].date(on: Self.referenceDay) ?? Self.referenceDay },
            set: { draft[keyPath: keyPath] = TimeOfDay(date: $0) }
        )
    }

    private func save() {
        do {
            try appState.save(draft)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct WeekdaySelector: View {
    @Binding var selection: Set<Weekday>

    /// Ordered from the user's first day of the week.
    private var days: [Weekday] {
        let first = Calendar.current.firstWeekday
        return Weekday.allCases.sorted {
            ($0.rawValue - first + 7) % 7 < ($1.rawValue - first + 7) % 7
        }
    }

    var body: some View {
        HStack {
            ForEach(days) { day in
                let isOn = selection.contains(day)
                Button {
                    if isOn {
                        selection.remove(day)
                    } else {
                        selection.insert(day)
                    }
                } label: {
                    Text(day.initial)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isOn ? Color.white : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            Circle().fill(isOn ? Color.accentColor : Color(uiColor: .secondarySystemFill))
                        }
                }
                // Borderless keeps each circle individually tappable inside a Form row.
                .buttonStyle(.borderless)
                .accessibilityLabel(day.shortName)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

#Preview {
    ScheduleEditorView(schedule: .bedtime, isNew: false)
        .appEnvironment(.preview())
}
