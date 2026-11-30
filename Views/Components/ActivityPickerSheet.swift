import SwiftUI
import FamilyControls
import ManagedSettings

extension FamilyActivitySelection {
    var isEmptySelection: Bool {
        applicationTokens.isEmpty && categoryTokens.isEmpty && webDomainTokens.isEmpty
    }

    var exceedsShieldLimit: Bool {
        applicationTokens.count > ShieldManager.tokenLimit
            || webDomainTokens.count > ShieldManager.tokenLimit
    }

    var summary: String {
        if isEmptySelection { return "Nothing selected" }
        func part(_ count: Int, _ singular: String, _ plural: String) -> String? {
            count == 0 ? nil : "\(count) \(count == 1 ? singular : plural)"
        }
        return [
            part(applicationTokens.count, "app", "apps"),
            part(categoryTokens.count, "category", "categories"),
            part(webDomainTokens.count, "website", "websites")
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }
}

/// Wraps `FamilyActivityPicker` with an explicit Cancel / Done step.
struct ActivityPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: FamilyActivitySelection
    private let onDone: (FamilyActivitySelection) -> Void

    init(selection: FamilyActivitySelection, onDone: @escaping (FamilyActivitySelection) -> Void) {
        _draft = State(initialValue: selection)
        self.onDone = onDone
    }

    var body: some View {
        NavigationStack {
            picker
                .navigationTitle("Restricted Apps")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            onDone(draft)
                            dismiss()
                        }
                        .disabled(draft.exceedsShieldLimit)
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    Text(draft.exceedsShieldLimit
                         ? "iOS can shield at most \(ShieldManager.tokenLimit) apps and \(ShieldManager.tokenLimit) websites. Choose categories to cover more."
                         : draft.summary)
                        .font(.footnote)
                        .foregroundStyle(draft.exceedsShieldLimit ? Color.red : Color.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                }
        }
    }

    @ViewBuilder
    private var picker: some View {
        if AppState.runsWithMocks {
            MockActivityPicker()
        } else {
            FamilyActivityPicker(
                headerText: "Choose what FocusShield should restrict.",
                footerText: "Your choices stay private. FocusShield cannot read app names.",
                selection: $draft
            )
        }
    }
}

/// The system picker is empty without the entitlement, so previews show sample rows.
private struct MockActivityPicker: View {
    @State private var chosen: Set<String> = []
    private let samples = ["Social", "Games", "Entertainment", "News", "Shopping"]

    var body: some View {
        List {
            Section("Preview data. Run on a device to choose real apps.") {
                ForEach(samples, id: \.self) { sample in
                    Button {
                        if chosen.remove(sample) == nil { chosen.insert(sample) }
                    } label: {
                        HStack {
                            Text(sample).foregroundStyle(.primary)
                            Spacer()
                            if chosen.contains(sample) {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Shows the real names and icons of selected items. Only the system can render them.
struct SelectedItemsList: View {
    let selection: FamilyActivitySelection

    var body: some View {
        ForEach(Array(selection.categoryTokens), id: \.self) { token in
            Label(token)
        }
        ForEach(Array(selection.applicationTokens), id: \.self) { token in
            Label(token)
        }
        ForEach(Array(selection.webDomainTokens), id: \.self) { token in
            Label(token)
        }
    }
}

/// The name of whatever the user asked to unlock.
struct ShieldTargetLabel: View {
    let target: ShieldTarget

    var body: some View {
        switch target {
        case .all: Label("All restricted apps", systemImage: "square.grid.2x2")
        case .application(let token): Label(token)
        case .category(let token): Label(token)
        case .webDomain(let token): Label(token)
        }
    }
}

#Preview {
    ActivityPickerSheet(selection: FamilyActivitySelection()) { _ in }
}
